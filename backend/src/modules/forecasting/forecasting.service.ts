import { Prisma } from "../../../generated/prisma/client.ts";
import { OrderStatus } from "../../../generated/prisma/enums.ts";
import { env } from "../../config/env.ts";
import { prisma } from "../../lib/prisma.ts";
import { notifyForecastAlert } from "../notification/notification.service.ts";
import { getOwnedProductOr404 } from "../product/product.service.ts";
import {
  forecastDemand,
  interpretForecast,
  type ForecastPoint,
  type SaleRecord,
} from "./forecasting.aiClient.ts";
import type {
  RecommendInput,
  TrainForecastInput,
} from "./forecasting.validators.ts";

/**
 * Module 9 — Demand Forecasting (Node orchestration).
 *
 * Node owns the DB and tenant scoping; the ai-service does the ARIMA math. The
 * demand series is built from CONFIRMED-order OrderItem rows (see loadSaleRecords
 * for why that source over StockLedger). Training persists a single ForecastModel
 * per product (schema: product_id @unique) plus its ForecastResults; the model's
 * fitted parameters live inline in model_parameters JSON and we REFIT fresh each
 * time rather than persisting a pickled statsmodels object (see REFIT_ON_DEMAND).
 *
 * Staleness follows the CLAUDE.md domain rule — a model is stale after
 * FORECAST_RETRAIN_DAYS days OR FORECAST_RETRAIN_SALES new confirmed sales since
 * it was trained — checked LAZILY on read (no scheduler exists in this project;
 * same lazy pattern as Module 5's FAISS index staleness). getForecast returns a
 * cached forecast instantly and exposes is_stale + trained_at so the client can
 * decide "reuse now" vs "retrain first" in a single round-trip.
 */

// We refit on demand instead of persisting a serialized model file: fitting a
// short SME series is sub-millisecond, and pickling a statsmodels result across
// the Node<->Python boundary would add version-pinning fragility for no gain. The
// fitted (p,d,q) order + metrics are kept in model_parameters for auditability.
// model_file_path is non-null in the schema, so we store this self-documenting
// sentinel rather than a real path.
const REFIT_ON_DEMAND = "(refit-on-demand; parameters stored inline in model_parameters)";

function round2(n: number): number {
  return Math.round(n * 100) / 100;
}

/**
 * Build the product's demand history as raw {date, quantity} sale records.
 *
 * Source = OrderItem of CONFIRMED orders (dated by the order's created_at), NOT
 * StockLedger. Why: (1) OrderItem quantities are always POSITIVE demand, whereas
 * StockLedger stores SIGNED movements (a SALE is negative — newQty = oldQty +
 * quantity_changed) and mixes in RESTOCK/RETURN/ADJUSTMENT that aren't customer
 * demand; (2) it's the same confirmed-sales definition Modules 6 (analytics) and
 * 8 (velocity / co-purchase) already use, so "demand" means one thing platform-
 * wide; (3) it needs no sign-flipping or change_type filtering. The ai-service
 * then buckets these into a regular weekly series and zero-fills the quiet weeks.
 */
async function loadSaleRecords(
  retailerId: string,
  productId: string,
  lookbackDays: number,
): Promise<SaleRecord[]> {
  const since = new Date(Date.now() - lookbackDays * 24 * 60 * 60 * 1000);
  const items = await prisma.orderItem.findMany({
    where: {
      product_id: productId,
      order: {
        retailer_id: retailerId,
        order_status: OrderStatus.CONFIRMED,
        created_at: { gte: since },
      },
    },
    select: { quantity: true, order: { select: { created_at: true } } },
  });
  return items.map((i) => ({
    date: i.order.created_at.toISOString().slice(0, 10),
    quantity: i.quantity,
  }));
}

/** Count confirmed sale records (order lines) for a product strictly after `since`. */
function countSalesSince(
  retailerId: string,
  productId: string,
  since: Date,
): Promise<number> {
  return prisma.orderItem.count({
    where: {
      product_id: productId,
      order: {
        retailer_id: retailerId,
        order_status: OrderStatus.CONFIRMED,
        created_at: { gt: since },
      },
    },
  });
}

export interface Staleness {
  is_stale: boolean;
  reason: string | null;
  age_days: number;
  new_sales_since_training: number;
}

/** Evaluate the 7-day / 20-sale retrain rule against a trained model. */
async function computeStaleness(
  retailerId: string,
  productId: string,
  trainedAt: Date,
): Promise<Staleness> {
  const ageDays = (Date.now() - trainedAt.getTime()) / (24 * 60 * 60 * 1000);
  const byAge = ageDays >= env.FORECAST_RETRAIN_DAYS;
  const newSales = await countSalesSince(retailerId, productId, trainedAt);
  const bySales = newSales >= env.FORECAST_RETRAIN_SALES;

  const reasons: string[] = [];
  if (byAge)
    reasons.push(
      `model is ${Math.floor(ageDays)} day(s) old (retrain after ${env.FORECAST_RETRAIN_DAYS})`,
    );
  if (bySales)
    reasons.push(
      `${newSales} new sale(s) since training (retrain after ${env.FORECAST_RETRAIN_SALES})`,
    );

  return {
    is_stale: byAge || bySales,
    reason: reasons.join("; ") || null,
    age_days: round2(ageDays),
    new_sales_since_training: newSales,
  };
}

interface ModelParams {
  granularity: string;
  horizon: number;
  [key: string]: unknown;
}

/**
 * Train (or retrain) the demand model for a product: pull its confirmed-sale
 * history, fit ARIMA via the ai-service, and persist ForecastModel +
 * ForecastResults. Returns cleanly (WITHOUT calling the ai-service) when there
 * aren't >= FORECAST_MIN_RECORDS sales — the insufficient path is fully offline,
 * mirroring Module 8's bundle-mining gate.
 */
export async function trainModel(
  retailerId: string,
  productId: string,
  input: TrainForecastInput = {},
) {
  const product = await getOwnedProductOr404(retailerId, productId);

  const granularity = input.granularity ?? env.FORECAST_GRANULARITY;
  const horizon = input.horizon ?? env.FORECAST_HORIZON;
  const lookbackDays = input.lookback_days ?? env.FORECAST_LOOKBACK_DAYS;

  const sales = await loadSaleRecords(retailerId, productId, lookbackDays);
  if (sales.length < env.FORECAST_MIN_RECORDS) {
    return {
      trained: false as const,
      sufficient_data: false as const,
      product_id: productId,
      data_points_used: sales.length,
      reason:
        `Need at least ${env.FORECAST_MIN_RECORDS} historical sales records to ` +
        `train a demand model (have ${sales.length}).`,
    };
  }

  const result = await forecastDemand({
    retailer_id: retailerId,
    product_id: productId,
    sales,
    granularity,
    horizon,
    min_records: env.FORECAST_MIN_RECORDS,
  });

  if (!result.sufficient_data) {
    return {
      trained: false as const,
      sufficient_data: false as const,
      product_id: productId,
      data_points_used: result.data_points_used,
      reason: result.reason ?? "Insufficient sales history to train a model.",
    };
  }

  const modelParameters: ModelParams = {
    model: result.model,
    granularity: result.granularity,
    horizon: result.horizon,
    series_length: result.series_length,
    total_forecast: result.total_forecast,
    lookback_days: lookbackDays,
    trained_from: "order_item.confirmed",
    // Persist the bucketed demand series so GET /forecasting/:productId can return
    // it too (for the mobile "predicted vs historical" chart) — GET reads the
    // cached model and never recomputes, so without this it has no history.
    history: result.history,
  };

  const trainedAt = new Date();
  const model = await prisma.$transaction(async (tx) => {
    // One model per product (product_id @unique) — upsert so retrain overwrites.
    const m = await tx.forecastModel.upsert({
      where: { product_id: productId },
      create: {
        retailer_id: retailerId,
        product_id: productId,
        model_parameters: modelParameters as unknown as Prisma.InputJsonValue,
        trained_at: trainedAt,
        data_points_used: result.data_points_used,
        is_stale: false,
        model_file_path: REFIT_ON_DEMAND,
      },
      update: {
        model_parameters: modelParameters as unknown as Prisma.InputJsonValue,
        trained_at: trainedAt,
        data_points_used: result.data_points_used,
        is_stale: false,
        model_file_path: REFIT_ON_DEMAND,
      },
    });
    // Results are a current snapshot, not an append log (same convention as
    // ProductPerformance) — replace the prior horizon on every retrain.
    await tx.forecastResult.deleteMany({ where: { model_id: m.model_id } });
    await tx.forecastResult.createMany({
      data: result.forecast.map((f) => ({
        model_id: m.model_id,
        retailer_id: retailerId,
        product_id: productId,
        forecast_period: f.period,
        predicted_demand: f.predicted_demand,
      })),
    });
    return m;
  });

  const forecast = await prisma.forecastResult.findMany({
    where: { model_id: model.model_id },
    orderBy: { forecast_period: "asc" },
  });

  // Module 9 FE-4 — assess stock-out risk off the just-fit forecast so a fresh
  // (re)train carries the same clearly-flagged field the read path exposes.
  const stockoutRisk = await buildStockoutRisk(
    retailerId,
    productId,
    product.stock_quantity,
    result.forecast,
    result.granularity,
  );

  // Proactive near-term stock-out alert on a fresh/refreshed model (best-effort,
  // de-duplicated against any unread FORECAST_ALERT for this product).
  await maybeNotifyForecastAlert(
    retailerId,
    { product_id: productId, product_name: product.product_name },
    stockoutRisk,
  );

  return {
    trained: true as const,
    sufficient_data: true as const,
    product_id: productId,
    model,
    forecast,
    data_points_used: result.data_points_used,
    granularity: result.granularity,
    horizon: result.horizon,
    model_info: result.model,
    history: result.history,
    stockout_risk: stockoutRisk,
  };
}

/**
 * Return the latest cached forecast for a product plus its freshness. Never
 * retrains (cheap, offline read) — it exposes is_stale + trained_at at the top
 * level so the client can decide reuse-vs-retrain without a second round-trip.
 * When a model has never been trained, trained=false / is_stale=true signals the
 * client to trigger a first train.
 */
export async function getForecast(retailerId: string, productId: string) {
  const product = await getOwnedProductOr404(retailerId, productId);

  const model = await prisma.forecastModel.findFirst({
    where: { product_id: productId, retailer_id: retailerId },
  });

  if (!model) {
    return {
      product_id: productId,
      trained: false as const,
      is_stale: true,
      trained_at: null,
      reason: "No forecast has been trained for this product yet.",
      forecast: [],
      // No forecast yet -> stock-out risk can't be assessed (never fabricated).
      stockout_risk: null,
      staleness: {
        is_stale: true,
        reason: "not_trained",
        age_days: null,
        new_sales_since_training: 0,
      },
    };
  }

  const staleness = await computeStaleness(retailerId, productId, model.trained_at);
  // Lazily persist the flag when it flips true (mirrors the FAISS is_stale seam).
  if (staleness.is_stale && !model.is_stale) {
    await prisma.forecastModel.update({
      where: { model_id: model.model_id },
      data: { is_stale: true },
    });
    model.is_stale = true;
  }

  const forecast = await prisma.forecastResult.findMany({
    where: { model_id: model.model_id },
    orderBy: { forecast_period: "asc" },
  });

  // Surface the bucketed history stashed at train time (for the chart), if present.
  const params = (model.model_parameters ?? {}) as unknown as {
    history?: { period: string; units: number }[];
    granularity?: string;
  };

  const forecastPoints: ForecastPoint[] = forecast.map((f) => ({
    period: f.forecast_period,
    predicted_demand: Number(f.predicted_demand),
  }));
  const stockoutRisk = await buildStockoutRisk(
    retailerId,
    productId,
    product.stock_quantity,
    forecastPoints,
    params.granularity ?? env.FORECAST_GRANULARITY,
  );

  // Proactive near-term stock-out alert (best-effort, de-duplicated) — fired here
  // on read, the same lazy point staleness is evaluated.
  await maybeNotifyForecastAlert(
    retailerId,
    { product_id: productId, product_name: product.product_name },
    stockoutRisk,
  );

  return {
    product_id: productId,
    trained: true as const,
    is_stale: staleness.is_stale,
    trained_at: model.trained_at,
    data_points_used: model.data_points_used,
    model,
    forecast,
    history: params.history ?? [],
    // Module 9 FE-4 — clearly-flagged stock-out risk, distinct from the
    // restocking recommendation.
    stockout_risk: stockoutRisk,
    staleness,
  };
}

export interface BestVendor {
  vendor_id: string;
  vendor_name: string;
  lead_time_days: number | null;
  composite_score: number;
}

/**
 * Pick the retailer's best-scored active vendor that supplies this product,
 * reusing Module 3's persisted composite_score (highest wins; tie-break on the
 * shorter delivery lead time). Null when no active vendor offers the product.
 * Exported so the restock logic and its test share one selection rule.
 */
export async function pickBestVendor(
  retailerId: string,
  productId: string,
): Promise<BestVendor | null> {
  const offers = await prisma.vendorProduct.findMany({
    where: {
      product_id: productId,
      vendor: { retailer_id: retailerId, is_active: true },
    },
    select: {
      delivery_days: true,
      vendor: {
        select: { vendor_id: true, vendor_name: true, composite_score: true },
      },
    },
  });
  if (offers.length === 0) return null;

  offers.sort((a, b) => {
    const byScore =
      Number(b.vendor.composite_score) - Number(a.vendor.composite_score);
    if (byScore !== 0) return byScore;
    return a.delivery_days - b.delivery_days;
  });
  const top = offers[0];
  return {
    vendor_id: top.vendor.vendor_id,
    vendor_name: top.vendor.vendor_name,
    lead_time_days: top.delivery_days,
    composite_score: Number(top.vendor.composite_score),
  };
}

export interface RestockPlan {
  suggested_quantity: number;
  suggested_timing: string;
  daily_rate: number;
  demand_during_lead: number;
  safety_stock: number;
  order_up_to: number;
}

/**
 * Deterministic reorder math (pure — exported for the test). We compute the
 * NUMBERS here and leave only the natural-language phrasing to the AI layer
 * (interpret-forecast), consistent with the project's "compute facts, let AI
 * phrase them" convention. Order-up-to covers the supplier lead time plus one
 * more forecast horizon, with a safety buffer, so a single order carries the
 * shop to its next review.
 */
export function computeRestock(
  forecast: ForecastPoint[],
  currentStock: number,
  granularity: string,
  leadTimeDays: number,
): RestockPlan {
  const bucketDays = granularity === "daily" ? 1 : 7;
  const horizonDays = Math.max(1, forecast.length * bucketDays);
  const totalForecast = forecast.reduce(
    (s, f) => s + Math.max(0, f.predicted_demand),
    0,
  );
  const dailyRate = totalForecast / horizonDays;
  const demandDuringLead = dailyRate * leadTimeDays;
  const safetyStock = env.FORECAST_SAFETY_STOCK_PCT * totalForecast;
  const orderUpTo = dailyRate * (leadTimeDays + horizonDays) + safetyStock;
  const suggestedQuantity = Math.max(0, Math.ceil(orderUpTo - currentStock));

  let timing: string;
  if (dailyRate <= 0) {
    timing = "No restock needed — demand is flat/zero over the forecast window";
  } else if (currentStock <= demandDuringLead + safetyStock) {
    timing =
      "Order now — stock will not cover demand through the supplier lead time";
  } else {
    const daysOfCover = currentStock / dailyRate;
    const daysUntilReorder = Math.max(0, Math.round(daysOfCover - leadTimeDays));
    timing =
      daysUntilReorder === 0
        ? "Order now"
        : `Order in about ${daysUntilReorder} day(s)`;
  }

  return {
    suggested_quantity: suggestedQuantity,
    suggested_timing: timing,
    daily_rate: round2(dailyRate),
    demand_during_lead: round2(demandDuringLead),
    safety_stock: round2(safetyStock),
    order_up_to: round2(orderUpTo),
  };
}

export interface StockoutRisk {
  // The clearly-flagged verdict the UI keys off of.
  at_risk: boolean;
  current_stock: number;
  lead_time_days: number;
  // Units expected to sell during the supplier lead time (from the forecast).
  predicted_demand_during_lead: number;
  // How many days the current stock covers at the forecast rate (null if demand
  // is flat/zero — you can't run out of a product nobody is buying).
  days_of_cover: number | null;
  // Units short during the lead time when at risk (0 otherwise).
  projected_shortfall: number;
  // The vendor whose lead time was used, if a supplier is known.
  vendor_id: string | null;
  vendor_name: string | null;
  message: string;
}

/**
 * Stock-out RISK assessment (Module 9 FE-4) — deliberately distinct from the
 * restocking recommendation. The recommendation answers "how much to order and
 * when" (using a safety buffer + order-up-to level); this answers the sharper,
 * binary question "will I actually run out BEFORE the next delivery can arrive?".
 * So it compares current stock against the plain predicted demand over the
 * vendor's lead time — no safety stock padding — and flags at_risk when stock
 * won't cover that window. Pure (exported for the test).
 */
export function assessStockoutRisk(
  forecast: ForecastPoint[],
  currentStock: number,
  granularity: string,
  leadTimeDays: number,
  vendor: { vendor_id: string; vendor_name: string } | null,
): StockoutRisk {
  const bucketDays = granularity === "daily" ? 1 : 7;
  const horizonDays = Math.max(1, forecast.length * bucketDays);
  const totalForecast = forecast.reduce(
    (s, f) => s + Math.max(0, f.predicted_demand),
    0,
  );
  const dailyRate = totalForecast / horizonDays;
  const demandDuringLead = dailyRate * leadTimeDays;
  const daysOfCover = dailyRate > 0 ? currentStock / dailyRate : null;
  const atRisk = dailyRate > 0 && currentStock < demandDuringLead;
  const projectedShortfall = atRisk
    ? Math.ceil(demandDuringLead - currentStock)
    : 0;

  let message: string;
  if (dailyRate <= 0) {
    message =
      "No stock-out risk — forecast demand is flat/zero over the horizon.";
  } else if (atRisk) {
    message =
      `Risk of stock-out before the next restock: ${currentStock} in stock vs ` +
      `~${round2(demandDuringLead)} unit(s) of predicted demand over the ` +
      `${leadTimeDays}-day supplier lead time` +
      (vendor ? ` (${vendor.vendor_name})` : "") +
      `. Reorder now to avoid running out.`;
  } else {
    const coverText =
      daysOfCover != null ? ` (~${Math.floor(daysOfCover)} day(s) of cover)` : "";
    message = `Stock is sufficient to cover the supplier lead time${coverText}.`;
  }

  return {
    at_risk: atRisk,
    current_stock: currentStock,
    lead_time_days: leadTimeDays,
    predicted_demand_during_lead: round2(demandDuringLead),
    days_of_cover: daysOfCover == null ? null : round2(daysOfCover),
    projected_shortfall: projectedShortfall,
    vendor_id: vendor?.vendor_id ?? null,
    vendor_name: vendor?.vendor_name ?? null,
    message,
  };
}

/**
 * Build the stock-out risk block for a product from its forecast points: pick the
 * best vendor for the lead time (falling back to the configured default when no
 * supplier is known), then assess. Returns null when there's no forecast to
 * reason over (never-trained / insufficient data).
 */
async function buildStockoutRisk(
  retailerId: string,
  productId: string,
  currentStock: number,
  forecastPoints: ForecastPoint[],
  granularity: string,
): Promise<StockoutRisk | null> {
  if (forecastPoints.length === 0) return null;
  const vendor = await pickBestVendor(retailerId, productId);
  const leadTime = vendor?.lead_time_days ?? env.FORECAST_DEFAULT_LEAD_DAYS;
  return assessStockoutRisk(
    forecastPoints,
    currentStock,
    granularity,
    leadTime,
    vendor
      ? { vendor_id: vendor.vendor_id, vendor_name: vendor.vendor_name }
      : null,
  );
}

/**
 * Module 9 — proactive forecast alert. Fired lazily from the forecast
 * read/refresh path (getForecast / trainModel), at the same point staleness is
 * checked — no scheduler exists. When the just-computed stock-out assessment
 * shows the product will sell out within the near-term window
 * (FORECAST_ALERT_WINDOW_DAYS), raise a de-duplicated FORECAST_ALERT reusing the
 * forecast-derived days-of-cover (from assessStockoutRisk, the same computation
 * that backs computeRestock) plus the latest AI restocking justification for
 * phrasing where one exists. Best-effort — a notification failure never affects
 * the forecast read. days_of_cover is null when demand is flat/zero (you can't
 * run out of a product nobody buys), so no alert fires then.
 */
async function maybeNotifyForecastAlert(
  retailerId: string,
  product: { product_id: string; product_name: string },
  stockoutRisk: StockoutRisk | null,
): Promise<void> {
  const windowDays = env.FORECAST_ALERT_WINDOW_DAYS;
  if (windowDays <= 0 || !stockoutRisk) return;
  const days = stockoutRisk.days_of_cover;
  if (days == null || days > windowDays) return;

  // Reuse the AI-generated restocking justification for the message tail where one
  // already exists — best-effort enrichment; a deterministic "restock now" is the
  // fallback, and a lookup failure must never break the read.
  let justification: string | null = null;
  try {
    const rec = await prisma.restockingRecommendation.findFirst({
      where: { retailer_id: retailerId, product_id: product.product_id },
      orderBy: { generated_at: "desc" },
      select: { justification: true },
    });
    justification = rec?.justification ?? null;
  } catch {
    // ignore — justification is optional
  }

  await notifyForecastAlert(retailerId, {
    product_id: product.product_id,
    product_name: product.product_name,
    days_to_stockout: days,
    justification,
  });
}

const recommendationInclude = {
  product: {
    select: {
      product_id: true,
      product_name: true,
      sku: true,
      stock_quantity: true,
    },
  },
  vendor: {
    select: { vendor_id: true, vendor_name: true, composite_score: true },
  },
} as const;

/**
 * Generate and persist a RestockingRecommendation: ensure a fresh forecast
 * (train if missing/stale), pick the best vendor, compute the reorder plan, and
 * ask the AI layer to phrase the justification. Replaces any prior recommendation
 * for the product (current snapshot). Returns generated=false with a reason when
 * there's not enough history to train or no vendor supplies the product.
 */
export async function recommendRestock(
  retailerId: string,
  productId: string,
  input: RecommendInput = {},
) {
  const product = await getOwnedProductOr404(retailerId, productId);

  let forecastState = await getForecast(retailerId, productId);
  if (!forecastState.trained || forecastState.is_stale) {
    const trained = await trainModel(retailerId, productId, {});
    if (!trained.sufficient_data) {
      return {
        generated: false as const,
        product_id: productId,
        data_points_used: trained.data_points_used,
        reason: trained.reason,
      };
    }
    forecastState = await getForecast(retailerId, productId);
  }

  const forecastPoints: ForecastPoint[] = forecastState.forecast.map((f) => ({
    period: f.forecast_period,
    predicted_demand: Number(f.predicted_demand),
  }));
  const params = (forecastState.model?.model_parameters ??
    {}) as unknown as ModelParams;
  const granularity = params.granularity ?? env.FORECAST_GRANULARITY;

  const vendor = await pickBestVendor(retailerId, productId);
  if (!vendor) {
    return {
      generated: false as const,
      product_id: productId,
      reason:
        "No active vendor supplies this product. Add a vendor offer (with a " +
        "delivery lead time) before generating a restocking recommendation.",
    };
  }

  const leadTime = vendor.lead_time_days ?? env.FORECAST_DEFAULT_LEAD_DAYS;
  const currentStock = product.stock_quantity;
  const plan = computeRestock(
    forecastPoints,
    currentStock,
    granularity,
    leadTime,
  );

  const interpreted = await interpretForecast({
    product_name: product.product_name,
    category: product.category,
    granularity,
    horizon: forecastPoints.length,
    forecast: forecastPoints,
    current_stock: currentStock,
    suggested_quantity: plan.suggested_quantity,
    suggested_timing: plan.suggested_timing,
    lead_time_days: leadTime,
    vendor_name: vendor.vendor_name,
    additional_instructions: input.additional_instructions ?? "",
  });

  const recommendation = await prisma.$transaction(async (tx) => {
    await tx.restockingRecommendation.deleteMany({
      where: { retailer_id: retailerId, product_id: productId },
    });
    return tx.restockingRecommendation.create({
      data: {
        retailer_id: retailerId,
        product_id: productId,
        vendor_id: vendor.vendor_id,
        suggested_quantity: plan.suggested_quantity,
        suggested_timing: plan.suggested_timing,
        justification: interpreted.justification,
      },
      include: recommendationInclude,
    });
  });

  return {
    generated: true as const,
    product_id: productId,
    recommendation,
    plan,
    forecast: forecastPoints,
    vendor,
    interpretation_model: interpreted.model,
  };
}

/** List the retailer's current restocking recommendations (newest first). */
export async function listRecommendations(retailerId: string) {
  const recommendations = await prisma.restockingRecommendation.findMany({
    where: { retailer_id: retailerId },
    include: recommendationInclude,
    orderBy: { generated_at: "desc" },
  });
  return { recommendations };
}
