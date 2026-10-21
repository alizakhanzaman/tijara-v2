import { z } from "zod";

/**
 * Module 8 Part 3 — promotion suggestions for underperforming products.
 * Generation is rule-based (Node), so the only knob is the trailing window over
 * which sales velocity is measured; omit it to use PROMOTION_LOOKBACK_DAYS.
 */
export const generatePromotionsSchema = z.object({
  lookback_days: z.number().int().min(1).max(365).optional(),
});
export type GeneratePromotionsInput = z.infer<typeof generatePromotionsSchema>;

export const promotionIdParamSchema = z.object({
  id: z.string().uuid(),
});

// APPLY a promotion — the retailer-specified discount duration in days (no fixed
// default; the retailer always chooses). 1..365 days.
export const applyPromotionSchema = z.object({
  duration_days: z.number().int().min(1).max(365),
});
export type ApplyPromotionInput = z.infer<typeof applyPromotionSchema>;

// CREATE a manual promotion — the retailer picks a product, discount % and
// duration; it's created already APPLIED (goes live immediately), mirroring how a
// manual bundle is usable on creation. suggestion_type defaults to DISCOUNT.
export const createManualPromotionSchema = z.object({
  product_id: z.string().uuid(),
  discount_percent: z.number().int().min(1).max(99),
  duration_days: z.number().int().min(1).max(365),
  suggestion_type: z.enum(["DISCOUNT", "CLEARANCE"]).optional(),
});
export type CreateManualPromotionInput = z.infer<
  typeof createManualPromotionSchema
>;

// Optional list filter: ?status=PENDING|APPLIED|DISMISSED|EXPIRED.
export const listPromotionsQuerySchema = z.object({
  status: z
    .enum(["PENDING", "APPLIED", "DISMISSED", "EXPIRED"])
    .optional(),
});
export type ListPromotionsQuery = z.infer<typeof listPromotionsQuerySchema>;
