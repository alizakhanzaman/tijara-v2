import { BundleSource } from "../../../generated/prisma/enums.ts";
import { prisma } from "../../lib/prisma.ts";
import { effectivePrice } from "../product/pricing.ts";

/**
 * Module 8 FE-2 — read-only "often bought together" lookup, consumed by the agent
 * for real-time bundle upsell when a requested product is out of stock.
 *
 * There is no separate co-purchase table: the signal is the retailer's persisted
 * **AI_GENERATED** Bundle rows (Apriori output), both approved (is_active=true)
 * and pending (is_active=false) — that's the source the retailer chose [Q1(b)].
 * MANUAL bundles are intentionally excluded (retailer-curated, not derived from
 * order history). This function never writes and never triggers AI/content
 * generation — it only reads what Module 8 already computed.
 */

export interface CopurchasePartner {
  product_id: string;
  product_name: string;
  price: string; // Decimal serialized as string
  stock_quantity: number;
  lift: number | null; // Apriori lift from the strongest bundle it came from
  bundle_id: string;
  bundle_name: string;
}

/**
 * Given anchor products (e.g. the out-of-stock item + what's already in the
 * order), return in-stock products frequently bought alongside them, strongest
 * association (lift) first. Returns [] when there's no relevant pairing — the
 * caller must then fall back to the plain out-of-stock reply (no forced upsell).
 */
export async function findCopurchasePartners(
  retailerId: string,
  anchorProductIds: string[],
  opts: {
    excludeProductIds?: string[];
    inStockOnly?: boolean;
    minQuantity?: number;
    limit?: number;
  } = {},
): Promise<CopurchasePartner[]> {
  const anchors = new Set(anchorProductIds.filter(Boolean));
  if (anchors.size === 0) return [];
  const exclude = new Set([...(opts.excludeProductIds ?? []), ...anchors]);
  const inStockOnly = opts.inStockOnly ?? true;
  const minQty = opts.minQuantity ?? 1;
  const limit = opts.limit ?? 3;

  const bundles = await prisma.bundle.findMany({
    where: { retailer_id: retailerId, source: BundleSource.AI_GENERATED },
    select: {
      bundle_id: true,
      bundle_name: true,
      ai_metadata: true,
      bundle_items: { select: { product_id: true } },
    },
  });

  // Candidate partner -> the strongest (highest-lift) bundle that pairs it with
  // an anchor.
  const best = new Map<
    string,
    { lift: number; bundle_id: string; bundle_name: string }
  >();
  for (const b of bundles) {
    const memberIds = b.bundle_items.map((i) => i.product_id);
    if (!memberIds.some((id) => anchors.has(id))) continue; // must pair with an anchor
    const meta = b.ai_metadata as { lift?: number } | null;
    const lift = typeof meta?.lift === "number" ? meta.lift : 0;
    for (const pid of memberIds) {
      if (exclude.has(pid)) continue;
      const prev = best.get(pid);
      if (!prev || lift > prev.lift) {
        best.set(pid, { lift, bundle_id: b.bundle_id, bundle_name: b.bundle_name });
      }
    }
  }
  if (best.size === 0) return [];

  // Resolve candidates to live, owned, active products; filter to in-stock.
  const products = await prisma.product.findMany({
    where: {
      product_id: { in: [...best.keys()] },
      retailer_id: retailerId,
      is_active: true,
    },
    select: {
      product_id: true,
      product_name: true,
      price: true,
      discount_percent: true,
      discounted_price: true,
      discount_expires_at: true,
      stock_quantity: true,
    },
  });

  const partners: CopurchasePartner[] = [];
  for (const p of products) {
    if (inStockOnly && p.stock_quantity < minQty) continue;
    const meta = best.get(p.product_id)!;
    partners.push({
      product_id: p.product_id,
      product_name: p.product_name,
      // Effective (discount-aware) price, so the upsell quotes the live price.
      price: effectivePrice(p).toString(),
      stock_quantity: p.stock_quantity,
      lift: meta.lift > 0 ? meta.lift : null,
      bundle_id: meta.bundle_id,
      bundle_name: meta.bundle_name,
    });
  }

  partners.sort(
    (a, b) =>
      (b.lift ?? 0) - (a.lift ?? 0) ||
      a.product_name.localeCompare(b.product_name),
  );
  return partners.slice(0, limit);
}
