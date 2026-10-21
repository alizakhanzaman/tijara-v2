import { Prisma } from "../../../generated/prisma/client.ts";
import { OrderStatus } from "../../../generated/prisma/enums.ts";
import { prisma } from "../../lib/prisma.ts";
import { isDiscountLive, revertExpiredDiscounts } from "../product/pricing.ts";
import { AppError } from "../../utils/AppError.ts";
import type {
  AnalyticsRange,
  ProductRollupQuery,
  SalesTrendQuery,
} from "./analytics.validators.ts";

function round2(n: number): number {
  return Math.round(n * 100) / 100;
}

/**
 * Build a created_at range filter from from/to. A date-only `to` (YYYY-MM-DD) is
 * bumped to end-of-day so "…&to=2026-07-28" includes that whole day; a date-only
 * `from` naturally starts at 00:00. Full ISO timestamps are used as-is.
 */
function dateFilter(range: AnalyticsRange): { gte?: Date; lte?: Date } {
  const filter: { gte?: Date; lte?: Date } = {};
  if (range.from) filter.gte = new Date(range.from);
  if (range.to) {
    const d = new Date(range.to);
    if (/^\d{4}-\d{2}-\d{2}$/.test(range.to)) d.setHours(23, 59, 59, 999);
    filter.lte = d;
  }
  return filter;
}

/**
 * The shared retailer-scoped, CONFIRMED-only Order filter. FR-59/60: analytics
 * count *confirmed* sales only (drafts, cancelled, and pending orders are
 * excluded). Every aggregate below builds on this, so a query param can never
 * widen the scope beyond the authenticated retailer.
 */
function confirmedOrderWhere(retailerId: string, range: AnalyticsRange) {
  const createdAt = dateFilter(range);
  return {
    retailer_id: retailerId,
    order_status: OrderStatus.CONFIRMED,
    ...(createdAt.gte || createdAt.lte ? { created_at: createdAt } : {}),
  };
}

/** FR-59 — headline KPIs over confirmed orders. Aggregated in the DB. */
export async function getKpis(retailerId: string, range: AnalyticsRange) {
  const where = confirmedOrderWhere(retailerId, range);

  const [orderAgg, itemAgg] = await Promise.all([
    prisma.order.aggregate({
      where,
      _sum: { total_amount: true },
      _avg: { total_amount: true },
      _count: true,
    }),
    // Units sold = quantity across the same confirmed orders (relation filter).
    prisma.orderItem.aggregate({
      where: { order: where },
      _sum: { quantity: true },
    }),
  ]);

  return {
    range: { from: range.from ?? null, to: range.to ?? null },
    total_revenue: round2(Number(orderAgg._sum.total_amount ?? 0)),
    order_count: orderAgg._count,
    average_order_value:
      orderAgg._avg.total_amount != null
        ? round2(Number(orderAgg._avg.total_amount))
        : 0,
    total_items_sold: Number(itemAgg._sum.quantity ?? 0),
  };
}

/**
 * FR-60 — time-bucketed sales series for a chart. Bucketing is done in the DB
 * (DATE_FORMAT / WEEKDAY) rather than pulling rows into Node. The bucket
 * expression is a fixed string chosen by the validated `granularity` enum (no
 * user input), and all filters are parameterized — injection-safe. retailer_id +
 * CONFIRMED are always in the WHERE, so this can't be widened cross-tenant.
 */
export async function getSalesTrend(retailerId: string, query: SalesTrendQuery) {
  const bucketExpr =
    query.granularity === "week"
      ? Prisma.raw(
          "DATE_FORMAT(DATE_SUB(created_at, INTERVAL WEEKDAY(created_at) DAY), '%Y-%m-%d')",
        )
      : Prisma.raw("DATE_FORMAT(created_at, '%Y-%m-%d')");

  const conds: Prisma.Sql[] = [
    Prisma.sql`retailer_id = ${retailerId}`,
    Prisma.sql`order_status = ${OrderStatus.CONFIRMED}`,
  ];
  const createdAt = dateFilter(query);
  if (createdAt.gte) conds.push(Prisma.sql`created_at >= ${createdAt.gte}`);
  if (createdAt.lte) conds.push(Prisma.sql`created_at <= ${createdAt.lte}`);

  const rows = await prisma.$queryRaw<
    { bucket: string; order_count: bigint; revenue: string | null }[]
  >(Prisma.sql`
    SELECT ${bucketExpr} AS bucket,
           COUNT(*) AS order_count,
           COALESCE(SUM(total_amount), 0) AS revenue
    FROM orders
    WHERE ${Prisma.join(conds, " AND ")}
    GROUP BY bucket
    ORDER BY bucket ASC
  `);

  return {
    granularity: query.granularity,
    range: { from: query.from ?? null, to: query.to ?? null },
    points: rows.map((r) => ({
      date: r.bucket,
      revenue: round2(Number(r.revenue ?? 0)),
      order_count: Number(r.order_count),
    })),
  };
}

/**
 * FR-61 — vendor performance view. `composite_score` is read straight from
 * Vendor as scoring.service persisted it (NOT recomputed here). The
 * cost/quality/delivery figures are raw per-dimension averages over each
 * vendor's linked products (the scoring *inputs*), which is the breakdown the
 * analytics view needs. Inactive vendors are excluded (soft-delete list
 * convention, Modules 3/4). Sorted by composite_score desc.
 */
export async function getVendorPerformance(retailerId: string) {
  const vendors = await prisma.vendor.findMany({
    where: { retailer_id: retailerId, is_active: true },
    orderBy: { composite_score: "desc" },
    select: { vendor_id: true, vendor_name: true, composite_score: true },
  });
  if (vendors.length === 0) return { vendors: [] };

  // Averages are scoped to this retailer's vendor ids (already retailer-filtered
  // above), so no cross-tenant leakage.
  const breakdown = await prisma.vendorProduct.groupBy({
    by: ["vendor_id"],
    where: { vendor_id: { in: vendors.map((v) => v.vendor_id) } },
    _avg: { unit_price: true, quality_rating: true, delivery_days: true },
    _count: { vendor_product_id: true },
  });
  const byId = new Map(breakdown.map((b) => [b.vendor_id, b]));

  return {
    vendors: vendors.map((v) => {
      const b = byId.get(v.vendor_id);
      return {
        vendor_id: v.vendor_id,
        vendor_name: v.vendor_name,
        composite_score: Number(v.composite_score),
        cost_avg_price:
          b?._avg.unit_price != null ? round2(Number(b._avg.unit_price)) : null,
        quality_avg_rating:
          b?._avg.quality_rating != null
            ? round2(Number(b._avg.quality_rating))
            : null,
        delivery_avg_days:
          b?._avg.delivery_days != null
            ? round2(Number(b._avg.delivery_days))
            : null,
        product_count: b?._count.vendor_product_id ?? 0,
      };
    }),
  };
}

/** Order the values of one variant by the parent's declared attribute axes so the
 *  label reads "Blue / M" (falls back to raw value order if attrs are missing). */
function variantLabel(
  attributes: { name: string }[],
  values: Record<string, unknown> | null,
): string {
  if (!values) return "";
  const ordered =
    attributes.length > 0
      ? attributes
          .map((a) => values[a.name])
          .filter((v): v is unknown => v != null)
      : Object.values(values);
  return ordered.map((v) => String(v)).join(" / ");
}

function parseAttributes(json: unknown): { name: string }[] {
  if (!Array.isArray(json)) return [];
  return json
    .filter((a) => a && typeof (a as { name?: unknown }).name === "string")
    .map((a) => ({ name: (a as { name: string }).name }));
}

/**
 * Parent-level VARIANT ROLL-UP (Module 4 × 6) — an ADDITIVE aggregate view over a
 * base product's variants ("T-Shirt overall, across all sizes/colours"). Reuses
 * the exact CONFIRMED-sales definition as the KPIs/trend (drafts/cancelled/pending
 * excluded) and the same effective-pricing helpers for live discounts. Per-variant
 * analytics is unchanged — this only sums the children. Retailer-scoped; 404 for
 * another tenant's product, 400 if the product isn't a variant parent.
 */
export async function getProductRollup(
  retailerId: string,
  productId: string,
  query: ProductRollupQuery,
) {
  // Reflect any just-expired discounts so the promotions roll-up is current.
  await revertExpiredDiscounts(retailerId);

  const parent = await prisma.product.findFirst({
    where: { product_id: productId, retailer_id: retailerId, is_active: true },
    select: {
      product_id: true,
      product_name: true,
      is_variant_parent: true,
      variant_attributes: true,
    },
  });
  if (!parent) throw new AppError("Product not found", 404);
  if (!parent.is_variant_parent) {
    throw new AppError("This product has no variants to roll up", 400);
  }
  const attributes = parseAttributes(parent.variant_attributes);

  const children = await prisma.product.findMany({
    where: {
      parent_product_id: productId,
      retailer_id: retailerId,
      is_active: true,
    },
    select: {
      product_id: true,
      product_name: true,
      variant_values: true,
      stock_quantity: true,
      low_stock_threshold: true,
      price: true,
      discount_percent: true,
      discounted_price: true,
      discount_expires_at: true,
    },
    orderBy: { created_at: "asc" },
  });
  const ids = children.map((c) => c.product_id);

  const emptyRange = { from: query.from ?? null, to: query.to ?? null };
  const base = {
    product: {
      product_id: parent.product_id,
      product_name: parent.product_name,
      variant_count: children.length,
    },
    range: emptyRange,
  };

  // Per-variant confirmed sales (units + revenue) in one grouped query.
  const grouped =
    ids.length > 0
      ? await prisma.orderItem.groupBy({
          by: ["product_id"],
          where: {
            product_id: { in: ids },
            order: confirmedOrderWhere(retailerId, query),
          },
          _sum: { quantity: true, line_total: true },
        })
      : [];
  const salesById = new Map(grouped.map((g) => [g.product_id, g]));

  // Distinct confirmed orders that contain ANY of this product's variants, and the
  // "overall demand" curve (units + revenue over time across all variants).
  let orderCount = 0;
  let trendPoints: { date: string; units: number; revenue: number }[] = [];
  if (ids.length > 0) {
    const conds: Prisma.Sql[] = [
      Prisma.sql`oi.product_id IN (${Prisma.join(ids)})`,
      Prisma.sql`o.retailer_id = ${retailerId}`,
      Prisma.sql`o.order_status = ${OrderStatus.CONFIRMED}`,
    ];
    const cd = dateFilter(query);
    if (cd.gte) conds.push(Prisma.sql`o.created_at >= ${cd.gte}`);
    if (cd.lte) conds.push(Prisma.sql`o.created_at <= ${cd.lte}`);
    const whereSql = Prisma.join(conds, " AND ");

    const countRows = await prisma.$queryRaw<{ n: bigint }[]>(Prisma.sql`
      SELECT COUNT(DISTINCT oi.order_id) AS n
      FROM order_items oi JOIN orders o ON o.order_id = oi.order_id
      WHERE ${whereSql}
    `);
    orderCount = Number(countRows[0]?.n ?? 0);

    const bucketExpr =
      query.granularity === "week"
        ? Prisma.raw(
            "DATE_FORMAT(DATE_SUB(o.created_at, INTERVAL WEEKDAY(o.created_at) DAY), '%Y-%m-%d')",
          )
        : Prisma.raw("DATE_FORMAT(o.created_at, '%Y-%m-%d')");
    const trendRows = await prisma.$queryRaw<
      { bucket: string; units: string | null; revenue: string | null }[]
    >(Prisma.sql`
      SELECT ${bucketExpr} AS bucket,
             COALESCE(SUM(oi.quantity), 0) AS units,
             COALESCE(SUM(oi.line_total), 0) AS revenue
      FROM order_items oi JOIN orders o ON o.order_id = oi.order_id
      WHERE ${whereSql}
      GROUP BY bucket
      ORDER BY bucket ASC
    `);
    trendPoints = trendRows.map((r) => ({
      date: r.bucket,
      units: Number(r.units ?? 0),
      revenue: round2(Number(r.revenue ?? 0)),
    }));
  }

  const variants = children
    .map((c) => {
      const g = salesById.get(c.product_id);
      const live = isDiscountLive(c);
      return {
        product_id: c.product_id,
        product_name: c.product_name,
        label: variantLabel(attributes, c.variant_values as Record<string, unknown> | null),
        units_sold: Number(g?._sum.quantity ?? 0),
        revenue: round2(Number(g?._sum.line_total ?? 0)),
        current_stock: c.stock_quantity,
        low_stock: c.stock_quantity <= c.low_stock_threshold,
        price: round2(Number(c.price)),
        discount_percent:
          live && c.discount_percent != null ? Number(c.discount_percent) : null,
        discounted_price:
          live && c.discounted_price != null ? round2(Number(c.discounted_price)) : null,
      };
    })
    .sort((a, b) => b.units_sold - a.units_sold);

  return {
    ...base,
    totals: {
      units_sold: variants.reduce((s, v) => s + v.units_sold, 0),
      revenue: round2(variants.reduce((s, v) => s + v.revenue, 0)),
      order_count: orderCount,
      current_stock: children.reduce((s, c) => s + c.stock_quantity, 0),
      low_stock_variants: variants.filter((v) => v.low_stock).length,
      active_discounts: variants.filter((v) => v.discount_percent != null).length,
      variant_count: children.length,
    },
    variants,
    trend: { granularity: query.granularity, points: trendPoints },
    // Live discounts across the variants (the "promotions for the base product").
    promotions: variants
      .filter((v) => v.discount_percent != null)
      .map((v) => ({
        product_id: v.product_id,
        label: v.label,
        discount_percent: v.discount_percent,
        price: v.price,
        discounted_price: v.discounted_price,
      })),
  };
}
