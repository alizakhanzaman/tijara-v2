import { Prisma } from "../../../generated/prisma/client.ts";
import {
  OrderStatus,
  PerformanceTag,
  PromotionStatus,
  PromotionType,
} from "../../../generated/prisma/enums.ts";
import { env } from "../../config/env.ts";
import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";
import { computeDiscountedPrice, revertExpiredDiscounts } from "../product/pricing.ts";
import type {
  ApplyPromotionInput,
  CreateManualPromotionInput,
  GeneratePromotionsInput,
  ListPromotionsQuery,
} from "./promotion.validators.ts";

/**
 * Module 8 Part 3 — Promotion suggestions for underperformers.
 *
 * This is rule-based (not ML), so it lives in Node. It measures each active
 * product's sales VELOCITY (units sold in a trailing window from CONFIRMED
 * orders) relative to the retailer's own catalog, tags every product
 * (TOP_SELLER / AVERAGE / UNDERPERFORMER — this is the first module to populate
 * ProductPerformance), and emits a PromotionSuggestion for each underperformer.
 *
 * "Underperforming" is defined two ways, both catalog-relative:
 *   • DEAD STOCK — zero confirmed sales in the window while stock is on hand →
 *     CLEARANCE (free up shelf space).
 *   • SLOW MOVER — sold, but below half the catalog's median velocity → DISCOUNT.
 *
 * Discount % (judgment call, see the summary): tied to how badly the product
 * lags and how much stock is stuck, so a deader/heavier line gets a deeper cut.
 * Stored as a whole-number PERCENT (e.g. 20.00 = 20% off), not a fraction.
 *
 * Rationale: TEMPLATED from the real figures (units, catalog median, stock, %),
 * not an LLM call — it's factual, deterministic, testable, and free of quota/
 * failure modes. A Gemini rewrite could be layered behind AI_STUB_MODE later
 * (same seam as Module 7 captions) for friendlier copy; the numbers-driven text
 * is the honest default (mirrors the Phase D "reply from live data, no extra AI
 * call" decision).
 */

function round2(n: number): number {
  return Math.round(n * 100) / 100;
}

function median(values: number[]): number {
  if (values.length === 0) return 0;
  const sorted = [...values].sort((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 === 0
    ? (sorted[mid - 1] + sorted[mid]) / 2
    : sorted[mid];
}

interface ProductRow {
  product_id: string;
  product_name: string;
  price: number;
  stock_quantity: number;
  low_stock_threshold: number;
}

interface Classification {
  tag: PerformanceTag;
  units: number;
  revenue: number;
  promotion?: {
    type: PromotionType;
    discount: number; // whole-number percent
    rationale: string;
  };
}

/** Discount for a dead-stock line: 30% base, +10% when heavily overstocked. */
function clearanceDiscount(p: ProductRow): number {
  const heavilyOverstocked =
    p.stock_quantity >= Math.max(p.low_stock_threshold, 1) * 3;
  return heavilyOverstocked ? 40 : 30;
}

/**
 * Discount for a slow mover: scales with how far below the catalog median it
 * sits — near-zero sales approach 25%, sales near half the median get ~15%.
 */
function slowMoverDiscount(units: number, medianUnits: number): number {
  const ratio = medianUnits > 0 ? Math.min(units / medianUnits, 0.5) : 0.5;
  const discount = 15 + ((0.5 - ratio) / 0.5) * 10; // 15..25
  return Math.round(discount);
}

function classify(
  p: ProductRow,
  units: number,
  revenue: number,
  medianUnits: number,
  windowDays: number,
): Classification {
  // Dead stock: no confirmed sales but inventory on hand.
  if (units === 0 && p.stock_quantity > 0) {
    const discount = clearanceDiscount(p);
    return {
      tag: PerformanceTag.UNDERPERFORMER,
      units,
      revenue,
      promotion: {
        type: PromotionType.CLEARANCE,
        discount,
        rationale:
          `No confirmed sales in the last ${windowDays} days despite ` +
          `${p.stock_quantity} unit(s) in stock. Suggest a ${discount}% clearance ` +
          `discount to free up shelf space and recover capital.`,
      },
    };
  }

  // Slow mover: sold, but well below the catalog's typical velocity.
  if (medianUnits > 0 && units < 0.5 * medianUnits) {
    const discount = slowMoverDiscount(units, medianUnits);
    return {
      tag: PerformanceTag.UNDERPERFORMER,
      units,
      revenue,
      promotion: {
        type: PromotionType.DISCOUNT,
        discount,
        rationale:
          `Sold only ${units} unit(s) in the last ${windowDays} days, well below ` +
          `the catalog median of ${round2(medianUnits)}. Suggest a ${discount}% ` +
          `discount to lift sales velocity.`,
      },
    };
  }

  // Clear outperformer.
  if (medianUnits > 0 && units >= 1.5 * medianUnits) {
    return { tag: PerformanceTag.TOP_SELLER, units, revenue };
  }

  return { tag: PerformanceTag.AVERAGE, units, revenue };
}

export async function generatePromotions(
  retailerId: string,
  input: GeneratePromotionsInput,
) {
  const windowDays = input.lookback_days ?? env.PROMOTION_LOOKBACK_DAYS;
  const since = new Date(Date.now() - windowDays * 24 * 60 * 60 * 1000);
  const periodEnd = new Date();

  const products = (await prisma.product.findMany({
    where: { retailer_id: retailerId, is_active: true },
    select: {
      product_id: true,
      product_name: true,
      price: true,
      stock_quantity: true,
      low_stock_threshold: true,
    },
  })) as unknown as (Omit<ProductRow, "price"> & { price: unknown })[];

  const rows: ProductRow[] = products.map((p) => ({
    ...p,
    price: Number(p.price),
  }));

  if (rows.length === 0) {
    return {
      sufficient_data: false as const,
      reason: "No active products to analyze.",
      window_days: windowDays,
      suggestions: [],
    };
  }

  // Confirmed sales per product in the window (units + revenue), aggregated in DB.
  const sales = await prisma.orderItem.groupBy({
    by: ["product_id"],
    where: {
      order: {
        retailer_id: retailerId,
        order_status: OrderStatus.CONFIRMED,
        created_at: { gte: since },
      },
    },
    _sum: { quantity: true, line_total: true },
  });
  const unitsById = new Map(
    sales.map((s) => [s.product_id, Number(s._sum.quantity ?? 0)]),
  );
  const revenueById = new Map(
    sales.map((s) => [s.product_id, Number(s._sum.line_total ?? 0)]),
  );

  const totalUnits = [...unitsById.values()].reduce((a, b) => a + b, 0);
  // Degenerate case: a shop with zero confirmed sales in the window. Flagging the
  // whole catalog as dead stock would be noise, so bail with an honest reason —
  // same "insufficient data" spirit as the bundle miner / forecasting floor.
  if (totalUnits === 0) {
    return {
      sufficient_data: false as const,
      reason: `No confirmed sales in the last ${windowDays} days to analyze.`,
      window_days: windowDays,
      suggestions: [],
    };
  }

  const medianUnits = median(rows.map((p) => unitsById.get(p.product_id) ?? 0));

  const classifications = rows.map((p) => ({
    product: p,
    ...classify(
      p,
      unitsById.get(p.product_id) ?? 0,
      revenueById.get(p.product_id) ?? 0,
      medianUnits,
      windowDays,
    ),
  }));

  // Persist a fresh ProductPerformance snapshot (delete the retailer's prior
  // snapshot first — this model is a current-window snapshot, not an append log).
  await prisma.productPerformance.deleteMany({ where: { retailer_id: retailerId } });
  await prisma.productPerformance.createMany({
    data: classifications.map((c) => ({
      retailer_id: retailerId,
      product_id: c.product.product_id,
      total_units_sold: c.units,
      total_revenue: round2(c.revenue),
      performance_tag: c.tag,
      period_start: since,
      period_end: periodEnd,
    })),
  });

  // Replace only the retailer's still-PENDING suggestions (keep APPLIED/DISMISSED/
  // EXPIRED as history), then insert the fresh PENDING batch for underperformers.
  await prisma.promotionSuggestion.deleteMany({
    where: { retailer_id: retailerId, status: PromotionStatus.PENDING },
  });
  // Don't re-suggest a product that already has a LIVE applied discount.
  const applied = await prisma.promotionSuggestion.findMany({
    where: { retailer_id: retailerId, status: PromotionStatus.APPLIED },
    select: { product_id: true },
  });
  const appliedProductIds = new Set(applied.map((a) => a.product_id));
  const toCreate = classifications.filter(
    (c) => c.promotion && !appliedProductIds.has(c.product.product_id),
  );
  if (toCreate.length > 0) {
    await prisma.promotionSuggestion.createMany({
      data: toCreate.map((c) => ({
        retailer_id: retailerId,
        product_id: c.product.product_id,
        suggestion_type: c.promotion!.type,
        suggested_discount: c.promotion!.discount,
        rationale: c.promotion!.rationale,
      })),
    });
  }

  const suggestions = await listSuggestions(retailerId, { status: PromotionStatus.PENDING });

  return {
    sufficient_data: true as const,
    window_days: windowDays,
    median_units: round2(medianUnits),
    analyzed: rows.length,
    summary: {
      top_sellers: classifications.filter((c) => c.tag === PerformanceTag.TOP_SELLER).length,
      average: classifications.filter((c) => c.tag === PerformanceTag.AVERAGE).length,
      underperformers: classifications.filter(
        (c) => c.tag === PerformanceTag.UNDERPERFORMER,
      ).length,
    },
    created: toCreate.length,
    suggestions: suggestions.suggestions,
  };
}

const promotionProductSelect = {
  product_id: true,
  product_name: true,
  sku: true,
  price: true,
  discount_percent: true,
  discounted_price: true,
  discount_expires_at: true,
} as const;

export async function listSuggestions(
  retailerId: string,
  query: ListPromotionsQuery,
) {
  // Reflect any just-expired discounts (APPLIED→EXPIRED) before listing.
  await revertExpiredDiscounts(retailerId);
  const suggestions = await prisma.promotionSuggestion.findMany({
    where: {
      retailer_id: retailerId,
      ...(query.status ? { status: query.status } : {}),
    },
    include: { product: { select: promotionProductSelect } },
    orderBy: { generated_at: "desc" },
  });
  return { suggestions };
}

/**
 * CREATE a manual promotion. Unlike the AI-generated suggestions (which start
 * PENDING), a manually-created promotion is created already APPLIED — it goes
 * LIVE immediately, mirroring how a manual bundle is usable on creation. This
 * also keeps it clear of `generatePromotions`, which only replaces PENDING rows.
 * Sets the product's discount fields and creates the suggestion in one
 * transaction (same effect as applyPromotion). Refuses a product that already
 * has a live discount (one live discount per product).
 */
export async function createManualPromotion(
  retailerId: string,
  input: CreateManualPromotionInput,
) {
  await revertExpiredDiscounts(retailerId);
  const product = await prisma.product.findFirst({
    where: {
      product_id: input.product_id,
      retailer_id: retailerId,
      is_active: true,
    },
  });
  if (!product) throw new AppError("Product not found", 404);
  if (
    product.discount_expires_at &&
    product.discount_expires_at.getTime() > Date.now()
  ) {
    throw new AppError("This product already has a live discount", 409);
  }

  const now = new Date();
  const expiresAt = new Date(
    now.getTime() + input.duration_days * 24 * 60 * 60 * 1000,
  );
  const type =
    input.suggestion_type === "CLEARANCE"
      ? PromotionType.CLEARANCE
      : PromotionType.DISCOUNT;
  const percent = input.discount_percent;
  const discountedPrice = computeDiscountedPrice(
    product.price as Prisma.Decimal,
    percent,
  );
  const rationale =
    `Manually created promotion — ${percent}% off for ` +
    `${input.duration_days} day(s).`;

  const [, created] = await prisma.$transaction([
    prisma.product.update({
      where: { product_id: product.product_id },
      data: {
        discount_percent: percent,
        discounted_price: discountedPrice,
        discount_expires_at: expiresAt,
      },
    }),
    prisma.promotionSuggestion.create({
      data: {
        retailer_id: retailerId,
        product_id: product.product_id,
        suggestion_type: type,
        suggested_discount: percent,
        rationale,
        status: PromotionStatus.APPLIED,
        applied_at: now,
        duration_days: input.duration_days,
        discount_expires_at: expiresAt,
      },
    }),
  ]);

  return getSuggestion(retailerId, created.suggestion_id);
}

/** Fetch a retailer-owned suggestion or 404 (never 403 — don't confirm existence). */
async function getOwnedSuggestionOr404(retailerId: string, suggestionId: string) {
  const s = await prisma.promotionSuggestion.findFirst({
    where: { suggestion_id: suggestionId, retailer_id: retailerId },
    include: { product: true },
  });
  if (!s) throw new AppError("Promotion suggestion not found", 404);
  return s;
}

/**
 * APPLY a promotion (retailer accepts the discount). Sets the discount LIVE on the
 * real product (discount_percent = the suggested %, discounted_price precomputed,
 * discount_expires_at = now + duration_days) and flips the suggestion → APPLIED.
 * The discounted price then shows up in every customer-facing read (listings, agent
 * replies, upsell) via the pricing helper. duration_days is retailer-specified (no
 * default). One transaction so product + suggestion stay consistent.
 */
export async function applyPromotion(
  retailerId: string,
  suggestionId: string,
  input: ApplyPromotionInput,
) {
  await revertExpiredDiscounts(retailerId);
  const s = await getOwnedSuggestionOr404(retailerId, suggestionId);
  if (s.status === PromotionStatus.APPLIED) {
    throw new AppError("This promotion is already applied", 409);
  }
  if (!s.product.is_active) {
    throw new AppError("The product for this promotion is no longer active", 409);
  }

  const now = new Date();
  const expiresAt = new Date(now.getTime() + input.duration_days * 24 * 60 * 60 * 1000);
  const percent = Number(s.suggested_discount);
  const discountedPrice = computeDiscountedPrice(
    s.product.price as Prisma.Decimal,
    percent,
  );

  await prisma.$transaction([
    prisma.product.update({
      where: { product_id: s.product_id },
      data: {
        discount_percent: s.suggested_discount,
        discounted_price: discountedPrice,
        discount_expires_at: expiresAt,
      },
    }),
    prisma.promotionSuggestion.update({
      where: { suggestion_id: suggestionId },
      data: {
        status: PromotionStatus.APPLIED,
        applied_at: now,
        duration_days: input.duration_days,
        discount_expires_at: expiresAt,
        ended_at: null,
      },
    }),
  ]);

  return getSuggestion(retailerId, suggestionId);
}

/**
 * END an applied discount early (manual). Clears the product's discount fields and
 * flips the suggestion → EXPIRED (with ended_at). No-op-safe: 409 if it isn't
 * currently applied. Restores the original price everywhere immediately.
 */
export async function endPromotion(retailerId: string, suggestionId: string) {
  const s = await getOwnedSuggestionOr404(retailerId, suggestionId);
  if (s.status !== PromotionStatus.APPLIED) {
    throw new AppError("This promotion is not currently applied", 409);
  }
  const now = new Date();
  await prisma.$transaction([
    prisma.product.update({
      where: { product_id: s.product_id },
      data: {
        discount_percent: null,
        discounted_price: null,
        discount_expires_at: null,
      },
    }),
    prisma.promotionSuggestion.update({
      where: { suggestion_id: suggestionId },
      data: { status: PromotionStatus.EXPIRED, ended_at: now, discount_expires_at: now },
    }),
  ]);
  return getSuggestion(retailerId, suggestionId);
}

/** DISMISS a suggestion (retailer declines). PENDING/EXPIRED → DISMISSED. An APPLIED
 *  one must be ended first (so a live discount is never silently dropped). */
export async function dismissPromotion(retailerId: string, suggestionId: string) {
  const s = await getOwnedSuggestionOr404(retailerId, suggestionId);
  if (s.status === PromotionStatus.APPLIED) {
    throw new AppError("End the applied discount before dismissing it", 409);
  }
  await prisma.promotionSuggestion.update({
    where: { suggestion_id: suggestionId },
    data: { status: PromotionStatus.DISMISSED },
  });
  return getSuggestion(retailerId, suggestionId);
}

/** Re-open a DISMISSED/EXPIRED suggestion back to PENDING (retailer changed their
 *  mind). Not allowed while APPLIED. */
export async function reopenPromotion(retailerId: string, suggestionId: string) {
  const s = await getOwnedSuggestionOr404(retailerId, suggestionId);
  if (s.status === PromotionStatus.APPLIED) {
    throw new AppError("Cannot reopen a promotion that is currently applied", 409);
  }
  await prisma.promotionSuggestion.update({
    where: { suggestion_id: suggestionId },
    data: { status: PromotionStatus.PENDING, applied_at: null, duration_days: null, ended_at: null, discount_expires_at: null },
  });
  return getSuggestion(retailerId, suggestionId);
}

/** One suggestion with its product (404 cross-tenant). Reverts expiry lazily. */
export async function getSuggestion(retailerId: string, suggestionId: string) {
  await revertExpiredDiscounts(retailerId);
  const suggestion = await prisma.promotionSuggestion.findFirst({
    where: { suggestion_id: suggestionId, retailer_id: retailerId },
    include: { product: { select: promotionProductSelect } },
  });
  if (!suggestion) throw new AppError("Promotion suggestion not found", 404);
  return suggestion;
}

/**
 * Part 2 — currently LIVE offers only: APPLIED promotions whose discount hasn't
 * expired. Reverts expired ones first so the list is always genuinely live.
 * Retailer-scoped.
 */
export async function listActivePromotions(retailerId: string) {
  await revertExpiredDiscounts(retailerId);
  const promotions = await prisma.promotionSuggestion.findMany({
    where: { retailer_id: retailerId, status: PromotionStatus.APPLIED },
    include: { product: { select: promotionProductSelect } },
    orderBy: { applied_at: "desc" },
  });
  return { promotions };
}
