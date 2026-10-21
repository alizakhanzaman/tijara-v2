import { Prisma } from "../../../generated/prisma/client.ts";
import {
  ContentType,
  PromotionStatus,
  RequestStatus,
} from "../../../generated/prisma/enums.ts";
import { prisma } from "../../lib/prisma.ts";
import { storage } from "../../lib/storage/index.ts";
import { AppError } from "../../utils/AppError.ts";
import { getOwnedBundleOr404 } from "../bundle/bundle.service.ts";
import { getOwnedProductOr404 } from "../product/product.service.ts";
import { effectivePrice, revertExpiredDiscounts } from "../product/pricing.ts";
import {
  generateBundleCaptions,
  generateBundleImages,
  generateCaptions,
  generateImages,
  generatePromotionCaptions,
} from "./marketing.aiClient.ts";
import { persistImages, removeImages } from "./marketing.storage.ts";
import type {
  CreateBundleMarketingRequestInput,
  CreateMarketingRequestInput,
  CreatePromotionMarketingRequestInput,
  EditContentInput,
} from "./marketing.validators.ts";

/**
 * Module 7 — AI Marketing Content Generator.
 *
 * SRS BR-1: a request and its content are tracked separately — a MarketingRequest
 * is always recorded (with a PENDING→PROCESSING→COMPLETED/FAILED outcome), and on
 * success one MarketingContent row is produced. Multiple variations (FR-65) live
 * in that row's `variations` JSON ({ captions, images }); caption_text/image_url
 * hold the primary (first) variant for convenient display.
 *
 * BR-2: content is always tied to a specific product, which must belong to the
 * requesting retailer (getOwnedProductOr404 → 404 for another tenant's product).
 * Everything is retailer-scoped; generation runs synchronously in the request so
 * the retailer gets content back immediately (fine for the SVG renderer; a real,
 * slow image model would move this to a background job — see CLAUDE.md).
 */

const wantsCaption = (t: ContentType) =>
  t === ContentType.CAPTION || t === ContentType.BOTH;
const wantsImage = (t: ContentType) =>
  t === ContentType.IMAGE || t === ContentType.BOTH;

interface VariationsShape {
  captions: string[];
  images: string[];
  // Module 7 style-library metadata (persisted per SRS output spec): the styles
  // selected for this request, the exact prompts used, and which image model.
  styles?: Record<string, unknown>[];
  prompts?: string[];
  image_model?: string;
  event_season?: string;
}

/** Map a retailer's free-text product category onto a StyleTemplate category. */
function mapStyleCategory(raw: string): string {
  const c = (raw || "").toLowerCase();
  if (/(cloth|apparel|garment|fashion|kurta|shirt|dress|wear|fabric)/.test(c)) return "clothing";
  if (/(food|grocery|snack|drink|beverage|bakery|edible|rice|oil|sugar|milk|tea|spice)/.test(c)) return "food";
  if (/(electronic|gadget|phone|mobile|laptop|charger|device|tech|appliance)/.test(c)) return "electronics";
  if (/(beauty|cosmetic|makeup|skincare|skin|hair|perfume|fragrance)/.test(c)) return "beauty";
  if (/(home|furniture|decor|kitchen|household|bedding|crockery)/.test(c)) return "home";
  return "general";
}

/**
 * Load the retailer's branding (Module 7) for marketing-image generation: the
 * accent colour + the logo bytes (base64) fetched from storage. Best-effort — an
 * unfetchable logo just isn't overlaid, and null fields make the ai-service fall
 * back to the default StyleTemplate palette (additive, never a hard failure).
 */
async function loadRetailerBranding(
  retailerId: string,
): Promise<{ brand_accent_color: string | null; brand_logo_base64: string | null }> {
  const r = await prisma.retailer.findUnique({
    where: { retailer_id: retailerId },
    select: { brand_accent_color: true, brand_logo_url: true },
  });
  let brand_logo_base64: string | null = null;
  if (r?.brand_logo_url) {
    try {
      brand_logo_base64 = (await storage.fetchBytes(r.brand_logo_url)).toString(
        "base64",
      );
    } catch (err) {
      console.error(
        `[MARKETING] could not fetch brand logo ${r.brand_logo_url}:`,
        err,
      );
    }
  }
  return {
    brand_accent_color: r?.brand_accent_color ?? null,
    brand_logo_base64,
  };
}

/** Infer an event/season from the campaign text + instructions (fallback general). */
function inferEvent(campaign: string, instructions: string): string {
  const t = `${campaign} ${instructions}`.toLowerCase();
  if (/\beid\b|eid[- ]?ul/.test(t)) return "eid";
  if (/ramadan|ramzan|iftar|sehri|sahoor/.test(t)) return "ramadan";
  if (/independence|azadi|14 august|jashn/.test(t)) return "independence_day";
  if (/new year|newyear|31 dec|naya saal/.test(t)) return "new_year";
  if (/winter|christmas|snow|december sale/.test(t)) return "winter_sale";
  return "general";
}

/**
 * Create a marketing request for one of the retailer's own products and generate
 * its content. On any AI-service/storage failure the request is marked FAILED
 * (no content row), any partially-written image files are cleaned up, and the
 * error is surfaced (UC-56 E2). Returns the request with its generated content.
 */
export async function createRequestAndGenerate(
  retailerId: string,
  input: CreateMarketingRequestInput,
) {
  const product = await getOwnedProductOr404(retailerId, input.product_id);
  const contentType = input.content_type as ContentType;

  // Record the request first (SRS POST-1: the request is recorded regardless of
  // outcome). It starts PENDING and flips to PROCESSING around the AI calls.
  const request = await prisma.marketingRequest.create({
    data: {
      retailer_id: retailerId,
      product_id: product.product_id,
      campaign_type: input.campaign_type,
      additional_instructions: input.additional_instructions ?? null,
      status: RequestStatus.PENDING,
    },
  });

  let persistedUrls: string[] = [];
  try {
    await prisma.marketingRequest.update({
      where: { request_id: request.request_id },
      data: { status: RequestStatus.PROCESSING },
    });

    const variations: VariationsShape = { captions: [], images: [] };

    if (wantsCaption(contentType)) {
      const { captions } = await generateCaptions({
        product_name: product.product_name,
        description: product.description,
        category: product.category,
        campaign_type: input.campaign_type,
        additional_instructions: input.additional_instructions ?? "",
        num_variations: input.num_variations,
      });
      variations.captions = captions;
    }

    if (wantsImage(contentType)) {
      // Feed the retailer's REAL product photo to the compositor (UC-56 alt flow:
      // use the product's catalog image as the base). Best-effort — a missing or
      // unfetchable photo just yields the name-only fallback layout, never a fail.
      let productImageBase64: string | null = null;
      if (product.image_url) {
        try {
          const bytes = await storage.fetchBytes(product.image_url);
          productImageBase64 = bytes.toString("base64");
        } catch (err) {
          console.error(
            `[MARKETING] could not fetch product photo ${product.image_url}:`,
            err,
          );
        }
      }

      // Brand the ad with the retailer's shop identity (header + contact footer).
      const profile = await prisma.retailerProfile.findUnique({
        where: { retailer_id: retailerId },
        select: { business_name: true, phone_number: true },
      });

      // Style library (Module 7): fetch candidate styles for this product's
      // category (+ general) and let the ai-service weighted-random-select a
      // diverse few. Event drives selection too — taken from the request or
      // inferred from the campaign text.
      const styleCategory = mapStyleCategory(product.category);
      const event =
        input.event_season?.trim() ||
        inferEvent(input.campaign_type, input.additional_instructions ?? "");
      const candidates = await prisma.styleTemplate.findMany({
        where: {
          is_active: true,
          OR: [{ category: styleCategory }, { category: "general" }],
        },
      });
      // Retailer branding (accent colour + logo) auto-applied to the image.
      const branding = await loadRetailerBranding(retailerId);

      const result = await generateImages({
        product_name: product.product_name,
        description: product.description,
        category: styleCategory,
        campaign_type: input.campaign_type,
        event,
        // Customer-facing price on the badge = effective (discounted when live).
        price: effectivePrice(product).toString(),
        additional_instructions: input.additional_instructions ?? "",
        product_image_base64: productImageBase64,
        shop_name: profile?.business_name ?? "",
        contact: profile?.phone_number ?? "",
        brand_accent_color: branding.brand_accent_color,
        brand_logo_base64: branding.brand_logo_base64,
        style_candidates: candidates.map((s) => ({
          style_id: s.style_id,
          name: s.name,
          style: s.style,
          category: s.category,
          event_season: s.event_season,
          colors: s.colors as Record<string, unknown>,
          typography_notes: s.typography_notes,
          layout_notes: s.layout_notes,
          layout_key: s.layout_key,
        })),
        num_variations: input.num_variations,
      });

      persistedUrls = await persistImages(retailerId, result.images);
      variations.images = persistedUrls;
      // Persist the style metadata + prompts (SRS output spec) alongside the URLs.
      variations.styles = result.selected_styles;
      variations.prompts = result.images.map((im) => im.prompt);
      variations.image_model = result.model;
      variations.event_season = event;
    }

    // Guard against an "empty" success (e.g. AI returned nothing) — treat as a
    // failed generation rather than saving a hollow content row.
    if (variations.captions.length === 0 && variations.images.length === 0) {
      throw new AppError("Generation produced no content", 502);
    }

    const content = await prisma.marketingContent.create({
      data: {
        request_id: request.request_id,
        retailer_id: retailerId,
        product_id: product.product_id,
        content_type: contentType,
        caption_text: variations.captions[0] ?? null,
        image_url: variations.images[0] ?? null,
        variations: variations as unknown as Prisma.InputJsonValue,
      },
    });

    const completed = await prisma.marketingRequest.update({
      where: { request_id: request.request_id },
      data: { status: RequestStatus.COMPLETED },
      include: { content: { where: { is_deleted: false } } },
    });

    return { request: completed, content };
  } catch (err) {
    // Clean up any files written before the failure so storage isn't orphaned,
    // then record the failed outcome. Re-throw so the controller returns an error.
    if (persistedUrls.length > 0) {
      await removeImages(retailerId, persistedUrls);
    }
    await prisma.marketingRequest.update({
      where: { request_id: request.request_id },
      data: { status: RequestStatus.FAILED },
    });
    if (err instanceof AppError) throw err;
    throw new AppError(
      `Marketing generation failed: ${(err as Error).message}`,
      502,
    );
  }
}

/**
 * Module 8 — generate promo content for a formalized BUNDLE (FE-1). Fully
 * on-demand: this is the ONLY place bundle marketing AI runs; nothing triggers it
 * automatically (bundle create/approve and "often bought together" suggestions
 * never call it). The bundle must be the retailer's own active/approved bundle
 * (getOwnedBundleOr404 → 404 otherwise), checked before any AI call.
 *
 * Caption = combo-aware Gemini text; image = a deterministic COLLAGE of the
 * members' real photos (never an AI fusion of multiple photos). Same request/
 * content lifecycle, storage, and FAILED-cleanup as the single-product path.
 */
export async function createBundleRequestAndGenerate(
  retailerId: string,
  input: CreateBundleMarketingRequestInput,
) {
  const bundle = await getOwnedBundleOr404(retailerId, input.bundle_id);
  const contentType = input.content_type as ContentType;

  // Load members with their photo (the ownership select omits image_url).
  const items = await prisma.bundleItem.findMany({
    where: { bundle_id: bundle.bundle_id },
    include: {
      product: {
        select: { product_name: true, price: true, image_url: true },
      },
    },
  });
  const productNames = items.map((i) => i.product?.product_name ?? "Item");
  const priceStr = bundle.bundle_price.toString();

  const request = await prisma.marketingRequest.create({
    data: {
      retailer_id: retailerId,
      bundle_id: bundle.bundle_id,
      campaign_type: input.campaign_type,
      additional_instructions: input.additional_instructions ?? null,
      status: RequestStatus.PENDING,
    },
  });

  let persistedUrls: string[] = [];
  try {
    await prisma.marketingRequest.update({
      where: { request_id: request.request_id },
      data: { status: RequestStatus.PROCESSING },
    });

    const variations: VariationsShape = { captions: [], images: [] };

    if (wantsCaption(contentType)) {
      const { captions } = await generateBundleCaptions({
        bundle_name: bundle.bundle_name,
        product_names: productNames,
        price: priceStr,
        campaign_type: input.campaign_type,
        additional_instructions: input.additional_instructions ?? "",
        num_variations: input.num_variations,
      });
      variations.captions = captions;
    }

    if (wantsImage(contentType)) {
      // Each member's real photo (best-effort — a missing one becomes a name tile).
      const products = await Promise.all(
        items.map(async (i) => {
          let image_base64: string | null = null;
          const url = i.product?.image_url;
          if (url) {
            try {
              image_base64 = (await storage.fetchBytes(url)).toString("base64");
            } catch (err) {
              console.error(`[MARKETING] bundle photo ${url}:`, err);
            }
          }
          return { name: i.product?.product_name ?? "Item", image_base64 };
        }),
      );

      const profile = await prisma.retailerProfile.findUnique({
        where: { retailer_id: retailerId },
        select: { business_name: true, phone_number: true },
      });
      const event = inferEvent(input.campaign_type, input.additional_instructions ?? "");
      // Bundles mix categories, so offer the whole active style library for variety.
      const candidates = await prisma.styleTemplate.findMany({
        where: { is_active: true },
      });
      // Retailer branding (accent colour + logo) auto-applied to the collage.
      const branding = await loadRetailerBranding(retailerId);

      const result = await generateBundleImages({
        bundle_name: bundle.bundle_name,
        products,
        price: priceStr,
        campaign_type: input.campaign_type,
        additional_instructions: input.additional_instructions ?? "",
        shop_name: profile?.business_name ?? "",
        contact: profile?.phone_number ?? "",
        brand_accent_color: branding.brand_accent_color,
        brand_logo_base64: branding.brand_logo_base64,
        style_candidates: candidates.map((s) => ({
          style_id: s.style_id,
          name: s.name,
          style: s.style,
          category: s.category,
          event_season: s.event_season,
          colors: s.colors as Record<string, unknown>,
          typography_notes: s.typography_notes,
          layout_notes: s.layout_notes,
          layout_key: s.layout_key,
        })),
        num_variations: input.num_variations,
      });

      persistedUrls = await persistImages(retailerId, result.images);
      variations.images = persistedUrls;
      variations.styles = result.selected_styles;
      variations.prompts = result.images.map((im) => im.prompt);
      variations.image_model = result.model;
      variations.event_season = event;
    }

    if (variations.captions.length === 0 && variations.images.length === 0) {
      throw new AppError("Generation produced no content", 502);
    }

    const content = await prisma.marketingContent.create({
      data: {
        request_id: request.request_id,
        retailer_id: retailerId,
        bundle_id: bundle.bundle_id,
        content_type: contentType,
        caption_text: variations.captions[0] ?? null,
        image_url: variations.images[0] ?? null,
        variations: variations as unknown as Prisma.InputJsonValue,
      },
    });

    const completed = await prisma.marketingRequest.update({
      where: { request_id: request.request_id },
      data: { status: RequestStatus.COMPLETED },
      include: { content: { where: { is_deleted: false } } },
    });

    return { request: completed, content };
  } catch (err) {
    if (persistedUrls.length > 0) {
      await removeImages(retailerId, persistedUrls);
    }
    await prisma.marketingRequest.update({
      where: { request_id: request.request_id },
      data: { status: RequestStatus.FAILED },
    });
    if (err instanceof AppError) throw err;
    throw new AppError(
      `Bundle marketing generation failed: ${(err as Error).message}`,
      502,
    );
  }
}

/**
 * Module 8 — generate marketing content for an APPLIED promotion (a live discount).
 * Same cross-feature pattern as bundles: on-demand only, ownership-checked before
 * any AI call, same PENDING→…→FAILED lifecycle, storage and cleanup. The content
 * references the REAL discount — percent + was/now price read server-side from the
 * live product (never client-supplied). Requires the promotion to be currently
 * APPLIED (409 otherwise — you can only market a discount that's actually live).
 *
 * Caption = discount-aware Gemini text ("40% OFF — was Rs. X, now Rs. Y"); image =
 * the SAME single-product style-driven composite as Module 7, using the product's
 * real photo, with the discounted price on the badge + the offer in the subheadline.
 */
export async function createPromotionRequestAndGenerate(
  retailerId: string,
  input: CreatePromotionMarketingRequestInput,
) {
  // Reflect any just-expired discount before the status check.
  await revertExpiredDiscounts(retailerId);
  const promotion = await prisma.promotionSuggestion.findFirst({
    where: { suggestion_id: input.promotion_id, retailer_id: retailerId },
    include: { product: true },
  });
  if (!promotion) throw new AppError("Promotion not found", 404);
  if (promotion.status !== PromotionStatus.APPLIED) {
    throw new AppError(
      "Marketing content can only be generated for an applied (live) promotion",
      409,
    );
  }
  const product = promotion.product;
  const contentType = input.content_type as ContentType;

  const percent = Number(promotion.suggested_discount);
  const originalPrice = product.price.toString();
  const discountedPrice = effectivePrice(product).toString();
  // Fold the discount into the creative direction so the IMAGE (which reuses the
  // single-product composite) reflects the offer even though its badge just shows
  // the price. The CAPTION gets the structured figures directly.
  const discountBrief =
    `This is a ${percent}% OFF promotion — original price Rs. ${originalPrice}, ` +
    `now Rs. ${discountedPrice}. Make the discount and savings the hero.`;
  const combinedInstructions = [input.additional_instructions?.trim(), discountBrief]
    .filter(Boolean)
    .join(" ");

  const request = await prisma.marketingRequest.create({
    data: {
      retailer_id: retailerId,
      promotion_id: promotion.suggestion_id,
      campaign_type: input.campaign_type,
      additional_instructions: input.additional_instructions ?? null,
      status: RequestStatus.PENDING,
    },
  });

  let persistedUrls: string[] = [];
  try {
    await prisma.marketingRequest.update({
      where: { request_id: request.request_id },
      data: { status: RequestStatus.PROCESSING },
    });

    const variations: VariationsShape = { captions: [], images: [] };

    if (wantsCaption(contentType)) {
      const { captions } = await generatePromotionCaptions({
        product_name: product.product_name,
        description: product.description,
        category: product.category,
        discount_percent: percent,
        original_price: originalPrice,
        discounted_price: discountedPrice,
        campaign_type: input.campaign_type,
        additional_instructions: input.additional_instructions ?? "",
        num_variations: input.num_variations,
      });
      variations.captions = captions;
    }

    if (wantsImage(contentType)) {
      let productImageBase64: string | null = null;
      if (product.image_url) {
        try {
          productImageBase64 = (await storage.fetchBytes(product.image_url)).toString("base64");
        } catch (err) {
          console.error(`[MARKETING] promo photo ${product.image_url}:`, err);
        }
      }
      const profile = await prisma.retailerProfile.findUnique({
        where: { retailer_id: retailerId },
        select: { business_name: true, phone_number: true },
      });
      const styleCategory = mapStyleCategory(product.category);
      const event = inferEvent(input.campaign_type, combinedInstructions);
      const candidates = await prisma.styleTemplate.findMany({
        where: { is_active: true, OR: [{ category: styleCategory }, { category: "general" }] },
      });
      const branding = await loadRetailerBranding(retailerId);

      const result = await generateImages({
        product_name: product.product_name,
        description: product.description,
        category: styleCategory,
        campaign_type: input.campaign_type,
        event,
        // The badge shows the DISCOUNTED price (the live customer price).
        price: discountedPrice,
        additional_instructions: combinedInstructions,
        product_image_base64: productImageBase64,
        shop_name: profile?.business_name ?? "",
        contact: profile?.phone_number ?? "",
        brand_accent_color: branding.brand_accent_color,
        brand_logo_base64: branding.brand_logo_base64,
        style_candidates: candidates.map((s) => ({
          style_id: s.style_id,
          name: s.name,
          style: s.style,
          category: s.category,
          event_season: s.event_season,
          colors: s.colors as Record<string, unknown>,
          typography_notes: s.typography_notes,
          layout_notes: s.layout_notes,
          layout_key: s.layout_key,
        })),
        num_variations: input.num_variations,
      });

      persistedUrls = await persistImages(retailerId, result.images);
      variations.images = persistedUrls;
      variations.styles = result.selected_styles;
      variations.prompts = result.images.map((im) => im.prompt);
      variations.image_model = result.model;
      variations.event_season = event;
    }

    if (variations.captions.length === 0 && variations.images.length === 0) {
      throw new AppError("Generation produced no content", 502);
    }

    const content = await prisma.marketingContent.create({
      data: {
        request_id: request.request_id,
        retailer_id: retailerId,
        promotion_id: promotion.suggestion_id,
        content_type: contentType,
        caption_text: variations.captions[0] ?? null,
        image_url: variations.images[0] ?? null,
        variations: variations as unknown as Prisma.InputJsonValue,
      },
    });

    const completed = await prisma.marketingRequest.update({
      where: { request_id: request.request_id },
      data: { status: RequestStatus.COMPLETED },
      include: { content: { where: { is_deleted: false } } },
    });

    return { request: completed, content };
  } catch (err) {
    if (persistedUrls.length > 0) {
      await removeImages(retailerId, persistedUrls);
    }
    await prisma.marketingRequest.update({
      where: { request_id: request.request_id },
      data: { status: RequestStatus.FAILED },
    });
    if (err instanceof AppError) throw err;
    throw new AppError(
      `Promotion marketing generation failed: ${(err as Error).message}`,
      502,
    );
  }
}

/** List the retailer's requests (newest first) with their non-deleted content. */
export async function listRequests(retailerId: string) {
  const requests = await prisma.marketingRequest.findMany({
    where: { retailer_id: retailerId },
    orderBy: { requested_at: "desc" },
    include: {
      product: { select: { product_id: true, product_name: true } },
      bundle: { select: { bundle_id: true, bundle_name: true } },
      promotion: {
        select: {
          suggestion_id: true,
          suggested_discount: true,
          product: { select: { product_name: true } },
        },
      },
      content: {
        where: { is_deleted: false },
        orderBy: { created_at: "desc" },
      },
    },
  });
  return { requests };
}

/**
 * Fetch one piece of generated content owned by the retailer. 404 (never 403)
 * when it doesn't exist, belongs to another retailer, or was soft-deleted.
 */
export async function getContent(retailerId: string, contentId: string) {
  const content = await prisma.marketingContent.findFirst({
    where: { content_id: contentId, retailer_id: retailerId, is_deleted: false },
    include: {
      product: { select: { product_id: true, product_name: true } },
      bundle: { select: { bundle_id: true, bundle_name: true } },
      promotion: {
        select: {
          suggestion_id: true,
          suggested_discount: true,
          product: { select: { product_name: true } },
        },
      },
      request: {
        select: { request_id: true, campaign_type: true, status: true },
      },
    },
  });
  if (!content) throw new AppError("Marketing content not found", 404);
  return content;
}

/**
 * Module 7 FE-3 — edit a generated caption before the retailer saves/uses it.
 * Replaces one caption variation (by index) with the retailer's own text and
 * keeps `caption_text` (the primary variant) in sync. Ownership-checked (404 for
 * another tenant / deleted content); only captions are editable — images, styles
 * and prompts are preserved so provenance stays intact. Idempotent-safe.
 */
export async function updateCaption(
  retailerId: string,
  contentId: string,
  input: EditContentInput,
) {
  const content = await prisma.marketingContent.findFirst({
    where: { content_id: contentId, retailer_id: retailerId, is_deleted: false },
    select: { content_id: true, caption_text: true, variations: true },
  });
  if (!content) throw new AppError("Marketing content not found", 404);

  const v = (content.variations as VariationsShape | null) ?? {
    captions: [],
    images: [],
  };
  const captions = Array.isArray(v.captions) ? [...v.captions] : [];
  // Fall back to the flat caption_text if variations carried no caption array
  // (e.g. a legacy row) so image-less-but-captioned content is still editable.
  if (captions.length === 0 && content.caption_text) {
    captions.push(content.caption_text);
  }
  if (captions.length === 0) {
    throw new AppError("This content has no caption to edit", 400);
  }
  if (input.variation_index >= captions.length) {
    throw new AppError(
      `Caption variation ${input.variation_index} does not exist ` +
        `(this content has ${captions.length}).`,
      400,
    );
  }

  captions[input.variation_index] = input.caption_text;
  const nextVariations: VariationsShape = { ...v, captions };

  const updated = await prisma.marketingContent.update({
    where: { content_id: content.content_id },
    data: {
      variations: nextVariations as unknown as Prisma.InputJsonValue,
      // caption_text mirrors the primary (first) variation.
      caption_text: captions[0],
    },
    include: {
      product: { select: { product_id: true, product_name: true } },
      bundle: { select: { bundle_id: true, bundle_name: true } },
      promotion: {
        select: {
          suggestion_id: true,
          suggested_discount: true,
          product: { select: { product_name: true } },
        },
      },
      request: {
        select: { request_id: true, campaign_type: true, status: true },
      },
    },
  });
  return updated;
}

/**
 * Module 7 FE-4 — fetch one generated image variant's bytes for download. Returns
 * the raw bytes + a content-type + a suggested filename so the controller can
 * stream it as an attachment (a real file download, not copy-to-clipboard).
 * Ownership-checked (404 for another tenant / deleted content); a 502 if the
 * stored file can't be fetched from the storage backend.
 */
export async function getImageForDownload(
  retailerId: string,
  contentId: string,
  variantIndex: number,
): Promise<{ bytes: Buffer; contentType: string; filename: string }> {
  const content = await prisma.marketingContent.findFirst({
    where: { content_id: contentId, retailer_id: retailerId, is_deleted: false },
    select: { content_id: true, image_url: true, variations: true },
  });
  if (!content) throw new AppError("Marketing content not found", 404);

  const v = content.variations as VariationsShape | null;
  const images: string[] = [];
  if (v?.images?.length) images.push(...v.images);
  else if (content.image_url) images.push(content.image_url);

  if (images.length === 0) {
    throw new AppError("This content has no image to download", 404);
  }
  if (variantIndex >= images.length) {
    throw new AppError(
      `Image variant ${variantIndex} does not exist ` +
        `(this content has ${images.length}).`,
      400,
    );
  }

  const url = images[variantIndex];
  let bytes: Buffer;
  try {
    bytes = await storage.fetchBytes(url);
  } catch (err) {
    throw new AppError(
      `Could not fetch the image for download: ${(err as Error).message}`,
      502,
    );
  }

  const ext = (url.split("?")[0].split(".").pop() ?? "png").toLowerCase();
  const contentType =
    ext === "svg"
      ? "image/svg+xml"
      : ext === "jpg" || ext === "jpeg"
        ? "image/jpeg"
        : ext === "webp"
          ? "image/webp"
          : "image/png";
  const filename = `tijara-marketing-${contentId.slice(0, 8)}-${variantIndex + 1}.${ext}`;
  return { bytes, contentType, filename };
}

/**
 * Soft-delete a piece of content (FR-67) and remove its image files from storage
 * (FR-63: deletion removes associated images). The row is kept (is_deleted=true)
 * for audit, consistent with the platform's soft-delete convention; the files
 * are hard-removed to reclaim storage. Idempotent-safe: 404 if already deleted.
 */
export async function deleteContent(retailerId: string, contentId: string) {
  const content = await prisma.marketingContent.findFirst({
    where: { content_id: contentId, retailer_id: retailerId, is_deleted: false },
    select: { content_id: true, image_url: true, variations: true },
  });
  if (!content) throw new AppError("Marketing content not found", 404);

  // Collect every image URL this content produced (all variants), then remove.
  const v = content.variations as VariationsShape | null;
  const urls = new Set<string>();
  if (content.image_url) urls.add(content.image_url);
  for (const u of v?.images ?? []) urls.add(u);
  if (urls.size > 0) {
    await removeImages(retailerId, [...urls]);
  }

  await prisma.marketingContent.update({
    where: { content_id: content.content_id },
    data: { is_deleted: true },
  });
  return { content_id: content.content_id };
}
