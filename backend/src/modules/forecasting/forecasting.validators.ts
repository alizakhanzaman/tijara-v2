import { z } from "zod";

/**
 * Module 9 — Demand Forecasting validators.
 *
 * All knobs are optional so the endpoints work with an empty body (the tuned
 * env defaults apply). The route param is :productId across all endpoints.
 */

export const productIdParamSchema = z.object({
  productId: z.string().uuid(),
});

// POST /forecasting/train/:productId — optional overrides for a one-off train.
export const trainForecastSchema = z.object({
  granularity: z.enum(["weekly", "daily"]).optional(),
  horizon: z.number().int().min(1).max(52).optional(),
  lookback_days: z.number().int().min(1).max(730).optional(),
});
export type TrainForecastInput = z.infer<typeof trainForecastSchema>;

// POST /forecasting/:productId/recommend — optional creative direction for the
// AI-written justification; the numbers are always computed deterministically.
export const recommendSchema = z.object({
  additional_instructions: z.string().trim().max(500).optional(),
});
export type RecommendInput = z.infer<typeof recommendSchema>;
