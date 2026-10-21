import { z } from "zod";

// Accept ISO datetimes or date-only (YYYY-MM-DD) strings. The service treats a
// date-only `to` as inclusive end-of-day (see dateFilter).
const dateString = z
  .string()
  .trim()
  .refine((s) => !Number.isNaN(Date.parse(s)), "must be a valid date");

export const analyticsRangeSchema = z.object({
  from: dateString.optional(),
  to: dateString.optional(),
});
export type AnalyticsRange = z.infer<typeof analyticsRangeSchema>;

export const salesTrendQuerySchema = analyticsRangeSchema.extend({
  // Default daily buckets; weekly rolls up to the Monday of each ISO week.
  granularity: z.enum(["day", "week"]).default("day"),
});
export type SalesTrendQuery = z.infer<typeof salesTrendQuerySchema>;

// Parent-level variant roll-up (Module 4 × 6). Same range/granularity options as
// the sales trend, applied across all of a base product's variants.
export const productRollupQuerySchema = salesTrendQuerySchema;
export type ProductRollupQuery = z.infer<typeof productRollupQuerySchema>;

export const productRollupParamSchema = z.object({
  productId: z.string().trim().min(1, "productId is required"),
});
