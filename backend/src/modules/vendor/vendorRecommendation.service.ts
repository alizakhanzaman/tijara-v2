import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";
import { getOwnedProductOr404 } from "../product/product.service.ts";
import { recommendVendorJustification } from "./vendor.aiClient.ts";
import { getOwnedVendorOr404 } from "./vendor.service.ts";
import type {
  GenerateRecommendationInput,
  OverrideRecommendationInput,
} from "./vendorRecommendation.validators.ts";

/**
 * Module 3 (FE-6 / FE-7) — AI-generated vendor recommendations with retailer
 * override.
 *
 * Reasoning basis (a deliberate judgment call): the candidate set is the active
 * vendors that actually STOCK the product (you can only source it from a vendor
 * who offers it), ranked by Module 3's peer-relative `composite_score` (highest
 * wins, tie-break on the shorter delivery lead time — the SAME rule Module 9's
 * pickBestVendor uses, so "best vendor" means one thing platform-wide). The
 * urgency signal is the product's own stock vs its low_stock_threshold rather than
 * a Module 9 ARIMA forecast: forecasting has a >=10-confirmed-sales gate and often
 * has no trained model for a given product, whereas stock-vs-threshold is always
 * available and is exactly the signal that answers "should I reorder now?". Node
 * decides the pick and computes every figure; only the natural-language
 * justification is delegated to the AI layer (Gemini, gated by AI_STUB_MODE) —
 * consistent with the project's "compute the facts, let AI phrase them" convention.
 */

const recommendationInclude = {
  product: {
    select: {
      product_id: true,
      product_name: true,
      sku: true,
      stock_quantity: true,
      low_stock_threshold: true,
    },
  },
  vendor: {
    select: { vendor_id: true, vendor_name: true, composite_score: true },
  },
  overridden_vendor: {
    select: { vendor_id: true, vendor_name: true, composite_score: true },
  },
} as const;

interface CandidateOffer {
  vendor_id: string;
  vendor_name: string;
  composite_score: number;
  unit_price: number;
  quality_rating: number;
  delivery_days: number;
}

/**
 * Generate and persist an AI-justified vendor recommendation for a product.
 * Replaces any prior recommendation for the same product (a current snapshot,
 * like RestockingRecommendation / ProductPerformance — regenerating supersedes,
 * so it also clears a previous override). Returns generated=false with a reason
 * when no active vendor stocks the product.
 */
export async function generateRecommendation(
  retailerId: string,
  input: GenerateRecommendationInput,
) {
  const product = await getOwnedProductOr404(retailerId, input.product_id);

  // Active vendors that stock this product, with their offer for it.
  const offers = await prisma.vendorProduct.findMany({
    where: {
      product_id: product.product_id,
      vendor: { retailer_id: retailerId, is_active: true },
    },
    select: {
      unit_price: true,
      quality_rating: true,
      delivery_days: true,
      vendor: {
        select: { vendor_id: true, vendor_name: true, composite_score: true },
      },
    },
  });

  if (offers.length === 0) {
    return {
      generated: false as const,
      product_id: product.product_id,
      reason:
        "No active vendor stocks this product. Link a vendor to it (POST " +
        "/vendors/:id/products) before generating a recommendation.",
    };
  }

  const candidates: CandidateOffer[] = offers.map((o) => ({
    vendor_id: o.vendor.vendor_id,
    vendor_name: o.vendor.vendor_name,
    composite_score: Number(o.vendor.composite_score),
    unit_price: Number(o.unit_price),
    quality_rating: Number(o.quality_rating),
    delivery_days: o.delivery_days,
  }));

  // Best composite_score wins; tie-break on the shorter delivery lead time.
  candidates.sort((a, b) => {
    const byScore = b.composite_score - a.composite_score;
    if (byScore !== 0) return byScore;
    return a.delivery_days - b.delivery_days;
  });
  const winner = candidates[0];

  const { justification, model } = await recommendVendorJustification({
    product_name: product.product_name,
    category: product.category,
    current_stock: product.stock_quantity,
    low_stock_threshold: product.low_stock_threshold,
    vendor: {
      vendor_name: winner.vendor_name,
      composite_score: winner.composite_score,
      unit_price: winner.unit_price,
      quality_rating: winner.quality_rating,
      delivery_days: winner.delivery_days,
    },
    candidate_count: candidates.length,
    additional_instructions: input.additional_instructions ?? "",
  });

  const recommendation = await prisma.$transaction(async (tx) => {
    await tx.vendorRecommendation.deleteMany({
      where: { retailer_id: retailerId, product_id: product.product_id },
    });
    return tx.vendorRecommendation.create({
      data: {
        retailer_id: retailerId,
        product_id: product.product_id,
        vendor_id: winner.vendor_id,
        justification,
      },
      include: recommendationInclude,
    });
  });

  return {
    generated: true as const,
    recommendation,
    candidate_count: candidates.length,
    // The full ranking, so the UI can show the runners-up behind the pick.
    ranked: candidates,
    justification_model: model,
  };
}

/** List the retailer's current vendor recommendations (newest first). */
export async function listRecommendations(retailerId: string) {
  const recommendations = await prisma.vendorRecommendation.findMany({
    where: { retailer_id: retailerId },
    include: recommendationInclude,
    orderBy: { generated_at: "desc" },
  });
  return { recommendations };
}

async function getOwnedRecommendationOr404(
  retailerId: string,
  recommendationId: string,
) {
  const rec = await prisma.vendorRecommendation.findFirst({
    where: { recommendation_id: recommendationId, retailer_id: retailerId },
  });
  if (!rec) {
    throw new AppError("Vendor recommendation not found", 404);
  }
  return rec;
}

export async function getRecommendation(
  retailerId: string,
  recommendationId: string,
) {
  await getOwnedRecommendationOr404(retailerId, recommendationId);
  return prisma.vendorRecommendation.findUnique({
    where: { recommendation_id: recommendationId },
    include: recommendationInclude,
  });
}

/**
 * FE-7 — the retailer overrides the AI's pick with a vendor of their choice.
 * Persisted via the schema's `is_overridden` + `overridden_vendor_id` fields (the
 * AI's original `vendor_id` is kept for the audit trail — what was suggested vs
 * what the retailer chose). The chosen vendor must be one of the retailer's active
 * vendors (404 otherwise, per the tenant rule). Judgment call: we deliberately do
 * NOT require the chosen vendor to already stock the product — an override is the
 * human's decision (they may intend to ask a preferred vendor to start carrying
 * it), so forcing a VendorProduct link would over-constrain FE-7.
 */
export async function overrideRecommendation(
  retailerId: string,
  recommendationId: string,
  input: OverrideRecommendationInput,
) {
  await getOwnedRecommendationOr404(retailerId, recommendationId);
  // 404 if the chosen vendor isn't one of the retailer's active vendors.
  await getOwnedVendorOr404(retailerId, input.vendor_id);

  return prisma.vendorRecommendation.update({
    where: { recommendation_id: recommendationId },
    data: { is_overridden: true, overridden_vendor_id: input.vendor_id },
    include: recommendationInclude,
  });
}
