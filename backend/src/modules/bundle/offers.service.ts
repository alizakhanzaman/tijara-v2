import { PromotionStatus } from "../../../generated/prisma/enums.ts";
import { prisma } from "../../lib/prisma.ts";
import { normalizeText } from "../knowledge/knowledge.matching.ts";
import { revertExpiredDiscounts } from "../product/pricing.ts";

/**
 * Module 8 × agent — surface the retailer's LIVE offers inside a conversational
 * reply (used when the agent answers a general QUESTION). Read-only, deterministic,
 * no Gemini.
 *
 * Two live-offer sources, both unambiguously customer-facing:
 *   • ACTIVE bundles (`is_active=true`: MANUAL or approved-AI) — a real name + price.
 *   • APPLIED promotions (`status=APPLIED`, non-expired) — a live discount on a real
 *     product (the promotion lifecycle made this a safe "live to customers" signal;
 *     expired ones are reverted first so the list is always genuinely live).
 *
 * Selection (the "1–2 relevant" judgment call): each candidate is scored
 *   (1) RELEVANCE first — an offer whose product the question mentions leads (most
 *       likely to land), then
 *   (2) ATTRACTIVENESS — the discount magnitude, unified across types so the best
 *       *deal* wins regardless of kind: a promotion's `%`, or a bundle's implied
 *       saving `% = (1 − bundle_price / Σ member list prices)`, then
 *   (3) RECENCY as the tie-break (newest first).
 * Nothing active → [] (no forced upsell).
 */
export async function getActiveOffersForReply(
  retailerId: string,
  messageText: string,
  max = 2,
): Promise<string[]> {
  // Reflect any just-expired applied discounts before reading them as "live".
  await revertExpiredDiscounts(retailerId);

  const [bundles, promotions] = await Promise.all([
    prisma.bundle.findMany({
      where: { retailer_id: retailerId, is_active: true },
      include: {
        bundle_items: {
          include: { product: { select: { product_name: true, price: true } } },
        },
      },
      orderBy: { created_at: "desc" },
      take: 12,
    }),
    prisma.promotionSuggestion.findMany({
      where: { retailer_id: retailerId, status: PromotionStatus.APPLIED },
      include: {
        product: {
          select: {
            product_name: true,
            price: true,
            discounted_price: true,
            discount_percent: true,
          },
        },
      },
      orderBy: { applied_at: "desc" },
      take: 12,
    }),
  ]);
  if (bundles.length === 0 && promotions.length === 0) return [];

  const tokens = new Set(
    normalizeText(messageText).split(" ").filter((w) => w.length >= 3),
  );
  const mentions = (name: string): boolean =>
    normalizeText(name)
      .split(" ")
      .filter((w) => w.length >= 3)
      .some((t) => tokens.has(t));

  interface Cand {
    relevant: boolean;
    pull: number; // discount/saving %
    recency: number;
    text: string;
  }
  const cands: Cand[] = [];

  for (const b of bundles) {
    const members = b.bundle_items.map((i) => i.product.product_name);
    const listSum = b.bundle_items.reduce(
      (a, i) => a + Number(i.product.price) * i.quantity,
      0,
    );
    const price = Number(b.bundle_price);
    const savingPct = listSum > 0 ? Math.max(0, Math.round((1 - price / listSum) * 100)) : 0;
    const shown = members.slice(0, 4).join(", ") + (members.length > 4 ? ", …" : "");
    cands.push({
      relevant: members.some(mentions),
      pull: savingPct,
      recency: b.created_at.getTime(),
      text: `🎁 ${b.bundle_name} — Rs. ${price}${shown ? ` (${shown})` : ""}`,
    });
  }
  for (const p of promotions) {
    const pct = p.product.discount_percent != null ? Number(p.product.discount_percent) : 0;
    const now = p.product.discounted_price != null ? Number(p.product.discounted_price) : Number(p.product.price);
    cands.push({
      relevant: mentions(p.product.product_name),
      pull: pct,
      recency: (p.applied_at ?? p.generated_at).getTime(),
      text: `🏷️ ${pct}% OFF ${p.product.product_name} — Rs. ${now} (was Rs. ${p.product.price})`,
    });
  }

  cands.sort(
    (a, b) =>
      Number(b.relevant) - Number(a.relevant) ||
      b.pull - a.pull ||
      b.recency - a.recency,
  );
  return cands.slice(0, Math.max(0, max)).map((c) => c.text);
}

/**
 * Touchpoint 2 — the best ACTIVE bundle (is_active=true: MANUAL or approved-AI)
 * that CONTAINS any of the given (just-drafted) products, offered as an alternative
 * to the single-product order. Read-only. Ranked by best VALUE: the deepest saving
 * `% = (1 − bundle_price / Σ member list prices)` first, newest as the tie-break.
 * Only bundles with ≥2 members AND a positive saving qualify (a 1-item "bundle" or
 * a non-saving one is never a compelling upsell). null when nothing qualifies.
 */
export interface BundleOfferMember {
  product_id: string;
  product_name: string;
  price: string;
  quantity: number;
  unit: string;
  pack_size: number;
  stock_quantity: number;
}
export interface BundleOffer {
  bundle_id: string;
  bundle_name: string;
  bundle_price: string;
  saving_percent: number;
  members: BundleOfferMember[];
  anchor_product_ids: string[]; // which supplied products are in this bundle
}

export async function findBundleOfferForProducts(
  retailerId: string,
  productIds: string[],
): Promise<BundleOffer | null> {
  const ids = new Set(productIds.filter(Boolean));
  if (ids.size === 0) return null;

  const bundles = await prisma.bundle.findMany({
    where: { retailer_id: retailerId, is_active: true },
    include: {
      bundle_items: {
        include: {
          product: {
            select: {
              product_id: true,
              product_name: true,
              price: true,
              unit: true,
              pack_size: true,
              stock_quantity: true,
              is_active: true,
            },
          },
        },
      },
    },
    orderBy: { created_at: "desc" },
    take: 20,
  });

  const scored = scoreBundles(bundles, ids);
  return scored[0]?.offer ?? null;
}

/** Build a BundleOffer for ONE specific active bundle (acceptance path — re-reads
 *  fresh member stock/price). null when the bundle is gone/inactive/empty. */
export async function getBundleOfferById(
  retailerId: string,
  bundleId: string,
): Promise<BundleOffer | null> {
  const b = await prisma.bundle.findFirst({
    where: { bundle_id: bundleId, retailer_id: retailerId, is_active: true },
    include: {
      bundle_items: {
        include: {
          product: {
            select: {
              product_id: true,
              product_name: true,
              price: true,
              unit: true,
              pack_size: true,
              stock_quantity: true,
              is_active: true,
            },
          },
        },
      },
    },
  });
  if (!b) return null;
  const scored = scoreBundles([b], new Set<string>(), { requireAnchor: false });
  return scored[0]?.offer ?? null;
}

/** Shared scorer: turn active bundles into ranked BundleOffers (best saving first).
 *  `requireAnchor` gates on containing one of `ids` (Touchpoint-2 lookup); off for
 *  the by-id acceptance fetch. Only ≥2-member, positive-saving bundles qualify. */
function scoreBundles(
  bundles: {
    bundle_id: string;
    bundle_name: string;
    bundle_price: { toString(): string };
    created_at: Date;
    bundle_items: {
      quantity: number;
      product: {
        product_id: string;
        product_name: string;
        price: { toString(): string };
        unit: string;
        pack_size: { toString(): string };
        stock_quantity: number;
        is_active: boolean;
      } | null;
    }[];
  }[],
  ids: Set<string>,
  opts: { requireAnchor?: boolean } = {},
): { offer: BundleOffer; saving: number; recency: number }[] {
  const requireAnchor = opts.requireAnchor ?? true;
  const out: { offer: BundleOffer; saving: number; recency: number }[] = [];
  for (const b of bundles) {
    const items = b.bundle_items.filter((i) => i.product?.is_active);
    if (items.length < 2) continue;
    const memberIds = items.map((i) => i.product!.product_id);
    const anchors = memberIds.filter((id) => ids.has(id));
    if (requireAnchor && anchors.length === 0) continue;

    const listSum = items.reduce((a, i) => a + Number(i.product!.price) * i.quantity, 0);
    const price = Number(b.bundle_price);
    const saving = listSum > 0 ? (1 - price / listSum) * 100 : 0;
    if (saving <= 0) continue;

    out.push({
      saving,
      recency: b.created_at.getTime(),
      offer: {
        bundle_id: b.bundle_id,
        bundle_name: b.bundle_name,
        bundle_price: price.toString(),
        saving_percent: Math.round(saving),
        anchor_product_ids: anchors,
        members: items.map((i) => ({
          product_id: i.product!.product_id,
          product_name: i.product!.product_name,
          price: i.product!.price.toString(),
          quantity: i.quantity,
          unit: i.product!.unit,
          pack_size: Number(i.product!.pack_size),
          stock_quantity: i.product!.stock_quantity,
        })),
      },
    });
  }
  out.sort((a, b) => b.saving - a.saving || b.recency - a.recency);
  return out;
}
