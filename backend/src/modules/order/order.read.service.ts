import { DraftStatus } from "../../../generated/prisma/enums.ts";
import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";

/**
 * Module 5 read API for the retailer app. Read-only views over the orders and
 * drafts the AI Agent (Phase D) produced. All queries are retailer-scoped; a
 * resource owned by another retailer returns 404 (never 403), same as elsewhere.
 */

interface DraftContentShape {
  items?: {
    product_id: string;
    product_name: string;
    quantity: number;
    unit_price: string;
    line_total: string;
  }[];
  total?: string;
}

/** Combined list: all orders (any status) + PENDING drafts, newest first each. */
export async function listOrdersAndDrafts(retailerId: string) {
  const [orders, drafts] = await Promise.all([
    prisma.order.findMany({
      where: { retailer_id: retailerId },
      orderBy: { created_at: "desc" },
      select: {
        order_id: true,
        order_status: true,
        total_amount: true,
        created_at: true,
        origin_channel: true,
        customer: { select: { platform_identifier: true, platform: true } },
        _count: { select: { order_items: true } },
      },
    }),
    prisma.draftOrder.findMany({
      // "pending drafts" — CONFIRMED drafts became Orders; CANCELLED/EXPIRED are noise.
      where: { retailer_id: retailerId, draft_status: DraftStatus.PENDING },
      orderBy: { created_at: "desc" },
      select: {
        draft_id: true,
        draft_status: true,
        draft_content: true,
        created_at: true,
        expires_at: true,
        customer: { select: { platform_identifier: true, platform: true } },
      },
    }),
  ]);

  return {
    orders: orders.map((o) => ({
      type: "order" as const,
      order_id: o.order_id,
      status: o.order_status,
      total_amount: o.total_amount.toString(),
      created_at: o.created_at,
      platform: o.origin_channel,
      // Manual orders (origin_channel DIRECT) have no customer — label them so
      // the row still reads sensibly in the list.
      platform_identifier: o.customer?.platform_identifier ?? "Walk-in / manual",
      item_count: o._count.order_items,
    })),
    drafts: drafts.map((d) => {
      const c = d.draft_content as DraftContentShape | null;
      return {
        type: "draft" as const,
        draft_id: d.draft_id,
        status: d.draft_status,
        total_amount: c?.total ?? "0",
        created_at: d.created_at,
        expires_at: d.expires_at,
        platform: d.customer.platform,
        platform_identifier: d.customer.platform_identifier,
        item_count: c?.items?.length ?? 0,
      };
    }),
  };
}

/** Full order detail incl. line items (with product names) and origin platform. */
export async function getOrderDetail(retailerId: string, orderId: string) {
  const order = await prisma.order.findFirst({
    where: { order_id: orderId, retailer_id: retailerId },
    select: {
      order_id: true,
      order_status: true,
      total_amount: true,
      created_at: true,
      origin_channel: true,
      customer: {
        select: { platform_identifier: true, platform: true, display_name: true },
      },
      order_items: {
        select: {
          order_item_id: true,
          quantity: true,
          unit_price: true,
          line_total: true,
          product: { select: { product_name: true } },
        },
      },
    },
  });
  if (!order) throw new AppError("Order not found", 404);

  const isManual = order.origin_channel === "DIRECT";
  return {
    type: "order" as const,
    order_id: order.order_id,
    status: order.order_status,
    total_amount: order.total_amount.toString(),
    created_at: order.created_at,
    platform: order.origin_channel,
    // Manual orders (Module 4 FE-6) have no customer row.
    platform_identifier:
      order.customer?.platform_identifier ?? (isManual ? "Walk-in / manual" : "—"),
    customer_name: order.customer?.display_name ?? (isManual ? "Walk-in / manual" : null),
    items: order.order_items.map((i) => ({
      product_name: i.product.product_name,
      quantity: i.quantity,
      unit_price: i.unit_price.toString(),
      line_total: i.line_total.toString(),
    })),
  };
}

/** Draft detail — line items come straight from the draft_content snapshot. */
export async function getDraftDetail(retailerId: string, draftId: string) {
  const draft = await prisma.draftOrder.findFirst({
    where: { draft_id: draftId, retailer_id: retailerId },
    select: {
      draft_id: true,
      draft_status: true,
      draft_content: true,
      created_at: true,
      expires_at: true,
      customer: {
        select: { platform_identifier: true, platform: true, display_name: true },
      },
    },
  });
  if (!draft) throw new AppError("Draft not found", 404);

  const c = draft.draft_content as DraftContentShape | null;
  return {
    type: "draft" as const,
    draft_id: draft.draft_id,
    status: draft.draft_status,
    total_amount: c?.total ?? "0",
    created_at: draft.created_at,
    expires_at: draft.expires_at,
    platform: draft.customer.platform,
    platform_identifier: draft.customer.platform_identifier,
    customer_name: draft.customer.display_name,
    items: (c?.items ?? []).map((i) => ({
      product_name: i.product_name,
      quantity: i.quantity,
      unit_price: i.unit_price,
      line_total: i.line_total,
    })),
  };
}
