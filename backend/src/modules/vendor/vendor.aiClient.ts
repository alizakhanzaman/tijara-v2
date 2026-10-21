import { env } from "../../config/env.ts";
import { AppError } from "../../utils/AppError.ts";

/**
 * Module 3 (FE-6) — HTTP client for the ai-service vendor-recommendation
 * justification endpoint. Mirrors forecasting.aiClient / bundle.aiClient: any
 * non-2xx / network failure becomes AppError(502). Node computes the vendor pick
 * and all the figures; the ai-service only phrases the justification (Gemini, or
 * a deterministic template under AI_STUB_MODE).
 */

export interface RecommendVendorInput {
  product_name: string;
  category?: string;
  current_stock: number;
  low_stock_threshold: number;
  vendor: {
    vendor_name: string;
    composite_score: number;
    unit_price: number | null;
    quality_rating: number | null;
    delivery_days: number | null;
  };
  candidate_count: number;
  additional_instructions?: string;
}

export interface RecommendVendorResult {
  justification: string;
  model: string;
}

export async function recommendVendorJustification(
  input: RecommendVendorInput,
): Promise<RecommendVendorResult> {
  let res: Response;
  try {
    res = await fetch(`${env.AI_SERVICE_URL}/recommend-vendor`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(input),
    });
  } catch (err) {
    throw new AppError(
      `AI service unreachable at ${env.AI_SERVICE_URL}/recommend-vendor: ${(err as Error).message}`,
      502,
    );
  }
  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new AppError(
      `AI service /recommend-vendor returned ${res.status}: ${text.slice(0, 200)}`,
      502,
    );
  }
  return (await res.json()) as RecommendVendorResult;
}
