import { prisma } from "../../lib/prisma.ts";
import { generateKeywords } from "../agent/agent.aiClient.ts";

/**
 * Mark a retailer's FAISS index stale so the next tier-2 match rebuilds it.
 * No-op when the retailer has no index row yet (the first match builds one).
 * Called on any catalog change (product create/update/delete, keyword refresh).
 */
export async function markIndexStale(retailerId: string): Promise<void> {
  await prisma.productVectorIndex.updateMany({
    where: { retailer_id: retailerId },
    data: { is_stale: true },
  });
}

/**
 * Generate a product's keyword/synonym mapping via the AI service (EN/Urdu/Roman
 * Urdu + misspellings) and upsert it into ProductKeywordMapping — the tier-1
 * matching source. Also marks the retailer's index stale so tier-2 reflects the
 * change. Throws on AI-service failure (the manual endpoint surfaces that);
 * the on-create hook uses generateKeywordsSafe instead.
 */
export async function generateAndStoreKeywords(
  retailerId: string,
  productId: string,
) {
  const product = await prisma.product.findFirst({
    where: { product_id: productId, retailer_id: retailerId },
    select: { product_name: true, description: true, category: true },
  });
  if (!product) return null;

  // FE-2: generate from name + category + description (all three signals).
  const { keywords, language } = await generateKeywords(
    product.product_name,
    product.description,
    product.category,
  );

  const mapping = await prisma.productKeywordMapping.upsert({
    where: { product_id: productId },
    update: { keywords, language },
    create: {
      product_id: productId,
      retailer_id: retailerId,
      keywords,
      language,
    },
  });

  await markIndexStale(retailerId);
  return mapping;
}

/**
 * Non-throwing wrapper for the automatic on-create hook: keyword generation runs
 * best-effort so a Gemini/AI-service failure never fails the product create — the
 * product just has no keyword mapping until it's regenerated (manual endpoint).
 */
export async function generateKeywordsSafe(
  retailerId: string,
  productId: string,
): Promise<void> {
  try {
    await generateAndStoreKeywords(retailerId, productId);
  } catch (err) {
    console.error(
      `[KEYWORDS] generation failed for product ${productId} (will need manual regenerate):`,
      err,
    );
  }
}

/**
 * FE-2 "maintain automatically, no manual input": generate keyword/synonym mappings
 * for every ACTIVE product of a retailer that is currently MISSING one. The on-create
 * hook (generateKeywordsSafe) can fail silently when the AI service is down or Gemini
 * quota is exhausted, leaving products unsearchable by synonym (e.g. "anday" → Eggs);
 * this heals those gaps. Best-effort per product — one failure never blocks the rest.
 * Returns how many mappings it created. Marks the index stale once at the end (via the
 * per-product generate) so tier-2's corpus picks up the new keywords too.
 */
export async function backfillMissingKeywords(
  retailerId: string,
): Promise<{ generated: number; missing: number }> {
  const products = await prisma.product.findMany({
    where: { retailer_id: retailerId, is_active: true },
    select: { product_id: true },
  });
  const mapped = await prisma.productKeywordMapping.findMany({
    where: { retailer_id: retailerId },
    select: { product_id: true },
  });
  const mappedIds = new Set(mapped.map((m) => m.product_id));
  const missing = products.filter((p) => !mappedIds.has(p.product_id));

  let generated = 0;
  for (const p of missing) {
    try {
      const r = await generateAndStoreKeywords(retailerId, p.product_id);
      if (r) generated += 1;
    } catch (err) {
      console.error(`[KEYWORDS] backfill failed for product ${p.product_id}:`, err);
    }
  }
  return { generated, missing: missing.length };
}

// Retailers whose keyword backfill has already been attempted this process — so the
// lazy self-heal (ensureKeywordsBackfilled) runs at most once per retailer per run,
// not on every message. Cleared on restart, which is fine (it re-heals if needed).
const backfilledRetailers = new Set<string>();

/**
 * Lazily ensure a retailer's keyword mappings are complete before product matching
 * (the agent calls this once per turn). Runs the backfill at most once per retailer
 * per process, and only when something is actually missing, so the steady-state cost
 * is a single indexed count query. Best-effort — never throws.
 */
export async function ensureKeywordsBackfilled(retailerId: string): Promise<void> {
  if (backfilledRetailers.has(retailerId)) return;
  try {
    const total = await prisma.product.count({
      where: { retailer_id: retailerId, is_active: true },
    });
    const mapped = await prisma.productKeywordMapping.count({
      where: { retailer_id: retailerId },
    });
    if (mapped < total) {
      await backfillMissingKeywords(retailerId);
    }
    backfilledRetailers.add(retailerId);
  } catch (err) {
    console.error(`[KEYWORDS] ensureKeywordsBackfilled failed for ${retailerId}:`, err);
    // Don't mark done on failure — allow a retry on the next turn.
  }
}
