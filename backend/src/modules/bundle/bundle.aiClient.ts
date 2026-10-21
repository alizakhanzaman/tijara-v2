import { env } from "../../config/env.ts";
import { AppError } from "../../utils/AppError.ts";

/**
 * Module 8 — HTTP client for the ai-service Apriori endpoint. Mirrors
 * marketing.aiClient: any non-2xx / network failure becomes AppError(502) so the
 * service layer can surface a clean error. This client sends only anonymised
 * baskets (product-id sets); all DB/tenant scoping stays in Node.
 */

export interface SuggestBundlesInput {
  retailer_id: string;
  transactions: string[][];
  min_orders?: number;
  min_multi_item_orders?: number;
  min_support?: number;
  min_confidence?: number;
  min_lift?: number;
  max_suggestions?: number;
  max_bundle_size?: number;
}

export interface SuggestedBundle {
  product_ids: string[];
  size: number;
  support: number;
  confidence: number;
  lift: number;
  order_count: number;
}

export interface SuggestBundlesResult {
  sufficient_data: boolean;
  transaction_count: number;
  multi_item_transaction_count: number;
  params: Record<string, number>;
  reason?: string;
  bundles: SuggestedBundle[];
}

export async function suggestBundles(
  input: SuggestBundlesInput,
): Promise<SuggestBundlesResult> {
  let res: Response;
  try {
    res = await fetch(`${env.AI_SERVICE_URL}/suggest-bundles`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(input),
    });
  } catch (err) {
    throw new AppError(
      `AI service unreachable at ${env.AI_SERVICE_URL}/suggest-bundles: ${(err as Error).message}`,
      502,
    );
  }
  if (!res.ok) {
    const body = await res.text().catch(() => "");
    throw new AppError(
      `AI service /suggest-bundles returned ${res.status}: ${body.slice(0, 200)}`,
      502,
    );
  }
  return (await res.json()) as SuggestBundlesResult;
}
