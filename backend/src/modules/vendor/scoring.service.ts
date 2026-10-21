import { prisma } from "../../lib/prisma.ts";

// Applied when the retailer has no VendorEvaluationConfig (CLAUDE.md defaults).
const DEFAULT_WEIGHTS = { cost: 0.4, quality: 0.35, delivery: 0.25 } as const;

interface Weights {
  cost: number;
  quality: number;
  delivery: number;
}

interface Aggregate {
  vendor_id: string;
  avgPrice: number;
  avgQuality: number;
  avgDelivery: number;
}

type VendorProductRow = {
  unit_price: unknown;
  quality_rating: unknown;
  delivery_days: number;
};

/** Per-vendor averages across its linked products, or null if it has none. */
function aggregate(vendorId: string, rows: VendorProductRow[]): Aggregate | null {
  if (rows.length === 0) {
    return null;
  }
  let price = 0;
  let quality = 0;
  let delivery = 0;
  for (const r of rows) {
    price += Number(r.unit_price);
    quality += Number(r.quality_rating);
    delivery += r.delivery_days;
  }
  const n = rows.length;
  return {
    vendor_id: vendorId,
    avgPrice: price / n,
    avgQuality: quality / n,
    avgDelivery: delivery / n,
  };
}

/**
 * Min-max normalize a value to 0..1. When every peer is tied (max === min) there
 * is no worse alternative, so the criterion earns full marks (1).
 */
function normalize(
  value: number,
  min: number,
  max: number,
  higherIsBetter: boolean,
): number {
  if (max === min) {
    return 1;
  }
  const t = (value - min) / (max - min);
  return higherIsBetter ? t : 1 - t;
}

async function getWeights(retailerId: string): Promise<Weights> {
  const config = await prisma.vendorEvaluationConfig.findUnique({
    where: { retailer_id: retailerId },
  });
  if (!config) {
    return { ...DEFAULT_WEIGHTS };
  }
  return {
    cost: Number(config.cost_weight),
    quality: Number(config.quality_weight),
    delivery: Number(config.delivery_weight),
  };
}

function round2(n: number): number {
  return Math.round(n * 100) / 100;
}

type VendorWithProducts = {
  vendor_id: string;
  vendor_products: VendorProductRow[];
};

/**
 * Pure scoring: given the weights and the full active vendor pool, returns a map
 * of vendor_id -> composite_score (0..100). The score is a *relative* ranking
 * within the pool: cost and delivery are min-max normalized (lower is better),
 * quality min-max normalized (higher is better), combined with the weights. A
 * vendor with no linked products has nothing to score and gets 0.
 *
 * Both recalc entry points share this so a single-vendor recalc and a full-pool
 * recalc can never disagree on the same inputs.
 */
function computeScores(
  weights: Weights,
  vendors: VendorWithProducts[],
): Map<string, number> {
  const aggregates = vendors
    .map((v) => aggregate(v.vendor_id, v.vendor_products))
    .filter((a): a is Aggregate => a !== null);

  const scores = new Map<string, number>();

  // Vendors with no products score 0 regardless of the pool.
  for (const v of vendors) {
    scores.set(v.vendor_id, 0);
  }

  if (aggregates.length === 0) {
    return scores;
  }

  const prices = aggregates.map((a) => a.avgPrice);
  const qualities = aggregates.map((a) => a.avgQuality);
  const deliveries = aggregates.map((a) => a.avgDelivery);
  const minPrice = Math.min(...prices);
  const maxPrice = Math.max(...prices);
  const minQ = Math.min(...qualities);
  const maxQ = Math.max(...qualities);
  const minD = Math.min(...deliveries);
  const maxD = Math.max(...deliveries);

  for (const agg of aggregates) {
    const costNorm = normalize(agg.avgPrice, minPrice, maxPrice, false);
    const qualityNorm = normalize(agg.avgQuality, minQ, maxQ, true);
    const deliveryNorm = normalize(agg.avgDelivery, minD, maxD, false);
    scores.set(
      agg.vendor_id,
      round2(
        100 *
          (weights.cost * costNorm +
            weights.quality * qualityNorm +
            weights.delivery * deliveryNorm),
      ),
    );
  }

  return scores;
}

async function loadPool(retailerId: string) {
  return Promise.all([
    getWeights(retailerId),
    prisma.vendor.findMany({
      where: { retailer_id: retailerId, is_active: true },
      include: { vendor_products: true },
    }),
  ] as const);
}

/**
 * Recomputes one vendor's composite_score and persists ONLY that vendor. Peers
 * keep their last-computed score until they are themselves recalculated (cheap,
 * used for the per-vendor auto-recalc on a product edit).
 */
export async function recalculateVendorScore(
  retailerId: string,
  vendorId: string,
): Promise<number> {
  const [weights, vendors] = await loadPool(retailerId);
  const score = computeScores(weights, vendors).get(vendorId) ?? 0;

  await prisma.vendor.update({
    where: { vendor_id: vendorId },
    data: { composite_score: score },
  });

  return score;
}

export interface VendorScoreChange {
  vendor_id: string;
  old_score: number;
  new_score: number;
}

/**
 * Recomputes composite_score for EVERY active vendor of the retailer in one pass,
 * so the whole pool's relative rankings are consistent with each other. Returns a
 * per-vendor summary of old -> new scores. All writes happen in one transaction.
 */
export async function recalculateAllVendorScores(
  retailerId: string,
): Promise<VendorScoreChange[]> {
  const [weights, vendors] = await loadPool(retailerId);
  const scores = computeScores(weights, vendors);

  const changes: VendorScoreChange[] = [];
  const updates = [];
  for (const v of vendors) {
    const oldScore = Number((v as { composite_score: unknown }).composite_score);
    const newScore = scores.get(v.vendor_id) ?? 0;
    changes.push({
      vendor_id: v.vendor_id,
      old_score: oldScore,
      new_score: newScore,
    });
    updates.push(
      prisma.vendor.update({
        where: { vendor_id: v.vendor_id },
        data: { composite_score: newScore },
      }),
    );
  }

  await prisma.$transaction(updates);
  return changes;
}
