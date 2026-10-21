import { MessagePlatform } from "../../../generated/prisma/enums.ts";
import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";
import {
  createConfirmedOrderTx,
  isInsufficientStockError,
  lineTotal,
  type OrderLineInput,
  sumTotal,
} from "../agent/order.service.ts";
import { getOwnedProductOr404 } from "../product/product.service.ts";
import type { CreateManualOrderInput } from "./order.validators.ts";

/**
 * Module 4 (FE-6) — manually create an Order for a walk-in / phone sale the
 * retailer logs directly, with no customer conversation behind it.
 *
 * Goes through the SAME atomic + ledgered path as Module 5 Phase D's order
 * finalization (createConfirmedOrderTx): validate stock, create the CONFIRMED
 * Order + OrderItems, and deduct each line via applyStockChangeTx (so the stock
 * ledger and low-stock notifications stay consistent) — all in one transaction.
 * origin_channel = DIRECT and customer/session/draft are null (a manual order
 * isn't tied to a messaging channel, agent session, or draft).
 *
 * Prices are snapshotted from the catalog at creation time (the retailer picks
 * products + quantities; the server owns the price so the total can't be spoofed).
 * Duplicate lines for the same product are merged. Stock is pre-validated here for
 * a clean 400; the transaction re-checks as the authoritative race guard.
 */
export async function createManualOrder(
  retailerId: string,
  input: CreateManualOrderInput,
) {
  // Merge duplicate product lines (sum their quantities).
  const merged = new Map<string, number>();
  for (const it of input.items) {
    merged.set(it.product_id, (merged.get(it.product_id) ?? 0) + it.quantity);
  }

  const lines: OrderLineInput[] = [];
  for (const [productId, quantity] of merged) {
    // getOwnedProductOr404 is is_active-filtered + tenant-scoped (404 otherwise).
    const product = await getOwnedProductOr404(retailerId, productId);
    if (product.stock_quantity < quantity) {
      throw new AppError(
        `Not enough stock for "${product.product_name}" — only ` +
          `${product.stock_quantity} in stock (requested ${quantity}).`,
        400,
      );
    }
    const unit = product.price.toString();
    lines.push({
      product_id: product.product_id,
      quantity,
      unit_price: unit,
      line_total: lineTotal(unit, quantity),
    });
  }

  const total = sumTotal(lines);

  let orderId: string;
  try {
    orderId = await prisma.$transaction((tx) =>
      createConfirmedOrderTx(tx, retailerId, {
        originChannel: MessagePlatform.DIRECT,
        total,
        items: lines,
        customerId: null,
        sessionId: null,
        draftId: null,
      }),
    );
  } catch (err) {
    // Lost a stock race between the pre-check and the transaction.
    if (isInsufficientStockError(err)) {
      throw new AppError(
        "Stock changed while creating the order — please review quantities and try again.",
        409,
      );
    }
    throw err;
  }

  return {
    order_id: orderId,
    total_amount: total,
    item_count: lines.length,
    origin_channel: MessagePlatform.DIRECT,
  };
}
