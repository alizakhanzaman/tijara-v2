import { Prisma } from "../../../generated/prisma/client.ts";
import {
  NotificationType,
  ReferenceType,
  type StockChangeType,
} from "../../../generated/prisma/enums.ts";
import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";
import { getOwnedProductOr404 } from "./product.service.ts";
import type { AdjustStockInput } from "./product.validators.ts";

const LOW_STOCK_CHANNEL = "IN_APP";

export interface StockChangeInput {
  change_type: StockChangeType;
  /** Signed delta: positive adds stock, negative removes. */
  quantity_changed: number;
  reference_type?: ReferenceType;
  reference_id?: string | null;
}

/**
 * The core stock mutation, run INSIDE a caller-supplied transaction so it can be
 * composed atomically with other writes. Updates stock_quantity, writes the
 * StockLedger audit row, and fires an edge-triggered LOW_STOCK notification.
 * Shared by adjustStock (Module 4 manual adjust) and order finalization
 * (Module 5 Phase D) so both deduct through the identical ledgered path.
 * `product` must be the current row already read inside the same tx.
 *
 * Low-stock de-dup is edge-triggered: a notification fires only when stock moves
 * from above-threshold to at-or-below-threshold (no spam once already low; a new
 * crossing after a restock re-fires).
 */
export async function applyStockChangeTx(
  tx: Prisma.TransactionClient,
  retailerId: string,
  product: {
    product_id: string;
    product_name: string;
    stock_quantity: number;
    low_stock_threshold: number;
  },
  input: StockChangeInput,
) {
  const oldQty = product.stock_quantity;
  const newQty = oldQty + input.quantity_changed;
  if (newQty < 0) {
    throw new AppError(
      `Adjustment would make stock negative (only ${oldQty} in stock)`,
      400,
    );
  }

  const threshold = product.low_stock_threshold;
  const crossedIntoLow = oldQty > threshold && newQty <= threshold;
  const referenceType = input.reference_type ?? ReferenceType.MANUAL;

  const updated = await tx.product.update({
    where: { product_id: product.product_id },
    data: { stock_quantity: newQty },
  });

  const ledgerEntry = await tx.stockLedger.create({
    data: {
      product_id: product.product_id,
      retailer_id: retailerId,
      change_type: input.change_type,
      quantity_changed: input.quantity_changed,
      reference_type: referenceType,
      reference_id: input.reference_id ?? null,
    },
  });

  let lowStockNotification = null;
  if (crossedIntoLow) {
    lowStockNotification = await tx.notification.create({
      data: {
        retailer_id: retailerId,
        product_id: product.product_id,
        notification_type: NotificationType.LOW_STOCK,
        message:
          `Low stock: "${product.product_name}" is at ${newQty} unit(s), ` +
          `at or below its threshold of ${threshold}.`,
        delivery_channel: LOW_STOCK_CHANNEL,
      },
    });
  }

  return {
    product: updated,
    ledger_entry: ledgerEntry,
    low_stock_notification: lowStockNotification,
  };
}

/**
 * Applies a manual stock adjustment atomically (Module 4). Thin wrapper that
 * fetches the owned product and runs applyStockChangeTx in its own transaction.
 */
export async function adjustStock(
  retailerId: string,
  productId: string,
  input: AdjustStockInput,
) {
  const product = await getOwnedProductOr404(retailerId, productId);
  // A variant parent has no stock of its own — stock lives on each variant child.
  if (product.is_variant_parent) {
    throw new AppError(
      "This is a variant parent — adjust stock on the specific variant instead",
      400,
    );
  }
  return prisma.$transaction((tx) =>
    applyStockChangeTx(tx, retailerId, product, input),
  );
}

export async function getStockHistory(retailerId: string, productId: string) {
  await getOwnedProductOr404(retailerId, productId);
  return prisma.stockLedger.findMany({
    where: { product_id: productId, retailer_id: retailerId },
    orderBy: { recorded_at: "desc" },
  });
}
