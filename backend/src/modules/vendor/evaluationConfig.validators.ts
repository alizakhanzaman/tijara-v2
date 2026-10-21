import { z } from "zod";

// Weights must each be in [0,1] and sum to 1.0 (±0.01), per the domain rule in
// CLAUDE.md ("Vendor scoring weights must sum to 1.0 (±0.01)"). This keeps the
// composite score a proper weighted average on a 0..100 scale.
export const putEvaluationConfigSchema = z
  .object({
    cost_weight: z.number().min(0, "cost_weight must be >= 0").max(1, "cost_weight must be <= 1"),
    quality_weight: z
      .number()
      .min(0, "quality_weight must be >= 0")
      .max(1, "quality_weight must be <= 1"),
    delivery_weight: z
      .number()
      .min(0, "delivery_weight must be >= 0")
      .max(1, "delivery_weight must be <= 1"),
  })
  .refine(
    (w) => Math.abs(w.cost_weight + w.quality_weight + w.delivery_weight - 1) <= 0.01,
    { message: "cost_weight + quality_weight + delivery_weight must sum to 1.0 (±0.01)" },
  );

export type PutEvaluationConfigInput = z.infer<typeof putEvaluationConfigSchema>;
