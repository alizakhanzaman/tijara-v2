import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import * as recommendationService from "./vendorRecommendation.service.ts";
import {
  generateRecommendationSchema,
  overrideRecommendationSchema,
  recommendationIdParamSchema,
} from "./vendorRecommendation.validators.ts";

// Module 3 (FE-6) — generate + persist an AI-justified vendor recommendation.
export const generate = asyncHandler(async (req, res) => {
  const input = generateRecommendationSchema.parse(req.body);
  const result = await recommendationService.generateRecommendation(
    getRetailerId(req),
    input,
  );
  // 201 when a recommendation was persisted; 200 when there was no vendor to pick
  // (a clean, expected outcome, mirroring forecasting's generated:false path).
  res.status(result.generated ? 201 : 200).json(result);
});

export const list = asyncHandler(async (req, res) => {
  const result = await recommendationService.listRecommendations(
    getRetailerId(req),
  );
  res.status(200).json(result);
});

export const getOne = asyncHandler(async (req, res) => {
  const { recommendationId } = recommendationIdParamSchema.parse(req.params);
  const recommendation = await recommendationService.getRecommendation(
    getRetailerId(req),
    recommendationId,
  );
  res.status(200).json({ recommendation });
});

// Module 3 (FE-7) — retailer overrides the AI's pick with a chosen vendor.
export const override = asyncHandler(async (req, res) => {
  const { recommendationId } = recommendationIdParamSchema.parse(req.params);
  const input = overrideRecommendationSchema.parse(req.body);
  const recommendation = await recommendationService.overrideRecommendation(
    getRetailerId(req),
    recommendationId,
    input,
  );
  res.status(200).json({ recommendation });
});
