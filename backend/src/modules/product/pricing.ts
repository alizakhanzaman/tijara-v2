import { Prisma } from "../../../generated/prisma/client.ts";
import { prisma } from "../../lib/prisma.ts";
import { PromotionStatus } from "../../../generated/prisma/enums.ts";

/**
 * Module 8 — applied-promotion pricing. ONE place decides what a product's
 * customer-facing price is, so a live discount shows up everywhere (`price` reads
 * for display, agent order replies, the co-purchase upsell, listings). A discount
 * is "live" while `discount_expires_at` is in the future; once it passes the price
 * reverts to `price` (lazy auto-revert on read — no scheduler, mirroring the FAISS
 * `is_stale` / draft-expiry lazy patterns).
 */

// The discount-bearing fields a product read must select for pricing to work.
export interface DiscountFields {
  price: Prisma.Decimal;
  discount_percent: Prisma.Decimal | null;
  discounted_price: Prisma.Decimal | null;
  discount_expires_at: Date | null;
}

/** Is a product's applied discount currently live (set AND not yet expired)? */
export function isDiscountLive(p: DiscountFields, now: Date = new Date()): boolean {
  return (
    p.discounted_price != null &&
    p.discount_expires_at != null &&
    p.discount_expires_at > now
  );
}

/** The price a customer actually pays right now: the discounted price if the
 *  discount is live, otherwise the normal price. */
export function effectivePrice(p: DiscountFields, now: Date = new Date()): Prisma.Decimal {
  return isDiscountLive(p, now) ? p.discounted_price! : p.price;
}

export interface PricingView {
  price: string; // effective (what the customer pays)
  original_price: string; // list price
  discount_active: boolean;
  discount_percent: number | null;
  discount_expires_at: string | null;
}

/** A compact, JSON-friendly pricing summary for API/agent use. */
export function pricingView(p: DiscountFields, now: Date = new Date()): PricingView {
  const live = isDiscountLive(p, now);
  return {
    price: effectivePrice(p, now).toString(),
    original_price: p.price.toString(),
    discount_active: live,
    discount_percent: live && p.discount_percent != null ? Number(p.discount_percent) : null,
    discount_expires_at: live && p.discount_expires_at ? p.discount_expires_at.toISOString() : null,
  };
}

/** Compute a discounted price from a list price + whole-number percent, 2dp. */
export function computeDiscountedPrice(
  price: Prisma.Decimal,
  percent: number,
): Prisma.Decimal {
  const factor = new Prisma.Decimal(1).minus(new Prisma.Decimal(percent).div(100));
  const discounted = price.mul(factor);
  // Never below zero; round to 2 decimals (money).
  return (discounted.lessThan(0) ? new Prisma.Decimal(0) : discounted).toDecimalPlaces(2);
}

/**
 * Lazy auto-revert: clear expired discounts for a retailer's products AND flip the
 * owning promotion suggestions APPLIED→EXPIRED. Two cheap keyed updateManys (both on
 * `discount_expires_at <= now`), run at the top of any read that must reflect current
 * pricing (product list/detail, GET /promotions/active, promotion listing). Safe to
 * call redundantly — a no-op once nothing is expired.
 */
export async function revertExpiredDiscounts(retailerId: string): Promise<void> {
  const now = new Date();
  await prisma.product.updateMany({
    where: {
      retailer_id: retailerId,
      discount_expires_at: { not: null, lte: now },
    },
    data: {
      discount_percent: null,
      discounted_price: null,
      discount_expires_at: null,
    },
  });
  await prisma.promotionSuggestion.updateMany({
    where: {
      retailer_id: retailerId,
      status: PromotionStatus.APPLIED,
      discount_expires_at: { not: null, lte: now },
    },
    data: { status: PromotionStatus.EXPIRED, ended_at: now },
  });
}
