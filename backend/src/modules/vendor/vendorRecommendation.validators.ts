import { z } from "zod";

// POST /vendors/recommendations/generate — reason over the retailer's vendors for
// one product and persist an AI-justified recommendation.
export const generateRecommendationSchema = z.object({
  product_id: z.string().trim().min(1, "product_id is required"),
  // Optional retailer steer that flows into the Gemini justification prompt.
  additional_instructions: z.string().trim().max(500).optional(),
});

export type GenerateRecommendationInput = z.infer<
  typeof generateRecommendationSchema
>;

// POST /vendors/recommendations/:recommendationId/override — FE-7 retailer picks a
// different vendor than the AI suggested.
export const overrideRecommendationSchema = z.object({
  vendor_id: z.string().trim().min(1, "vendor_id is required"),
});

export type OverrideRecommendationInput = z.infer<
  typeof overrideRecommendationSchema
>;

export const recommendationIdParamSchema = z.object({
  recommendationId: z.string().trim().min(1, "recommendationId is required"),
});
