import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import * as forecastingService from "./forecasting.service.ts";
import {
  productIdParamSchema,
  recommendSchema,
  trainForecastSchema,
} from "./forecasting.validators.ts";

// Module 9 — Demand Forecasting. All routes behind auth + requireRetailer,
// scoped to the authenticated retailer's retailer_id.

// POST /forecasting/train/:productId — train/retrain a product's demand model.
export const trainModel = asyncHandler(async (req, res) => {
  const { productId } = productIdParamSchema.parse(req.params);
  const input = trainForecastSchema.parse(req.body ?? {});
  const result = await forecastingService.trainModel(
    getRetailerId(req),
    productId,
    input,
  );
  // 200 when there wasn't enough history to train (a clean, expected outcome);
  // 201 when a model was actually trained/persisted.
  res.status(result.trained ? 201 : 200).json(result);
});

// GET /forecasting/:productId — latest cached forecast + freshness flags.
export const getForecast = asyncHandler(async (req, res) => {
  const { productId } = productIdParamSchema.parse(req.params);
  const result = await forecastingService.getForecast(
    getRetailerId(req),
    productId,
  );
  res.status(200).json(result);
});

// POST /forecasting/:productId/recommend — generate + persist a restocking rec.
export const recommend = asyncHandler(async (req, res) => {
  const { productId } = productIdParamSchema.parse(req.params);
  const input = recommendSchema.parse(req.body ?? {});
  const result = await forecastingService.recommendRestock(
    getRetailerId(req),
    productId,
    input,
  );
  res.status(result.generated ? 201 : 200).json(result);
});

// GET /forecasting/recommendations — list current restocking recommendations.
export const listRecommendations = asyncHandler(async (req, res) => {
  const result = await forecastingService.listRecommendations(getRetailerId(req));
  res.status(200).json(result);
});
