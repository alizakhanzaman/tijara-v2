import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import * as promotionService from "./promotion.service.ts";
import {
  applyPromotionSchema,
  createManualPromotionSchema,
  generatePromotionsSchema,
  listPromotionsQuerySchema,
  promotionIdParamSchema,
} from "./promotion.validators.ts";

// Module 8 — promotion suggestions + real applied-discount lifecycle. Retailer-scoped.

export const generatePromotions = asyncHandler(async (req, res) => {
  const input = generatePromotionsSchema.parse(req.body ?? {});
  const result = await promotionService.generatePromotions(
    getRetailerId(req),
    input,
  );
  res.status(result.sufficient_data ? 201 : 200).json(result);
});

export const listSuggestions = asyncHandler(async (req, res) => {
  const query = listPromotionsQuerySchema.parse(req.query);
  const result = await promotionService.listSuggestions(getRetailerId(req), query);
  res.status(200).json(result);
});

// Part 2 — currently-live applied promotions only.
export const listActive = asyncHandler(async (req, res) => {
  const result = await promotionService.listActivePromotions(getRetailerId(req));
  res.status(200).json(result);
});

// Create a manual promotion (created already APPLIED / live).
export const createManualPromotion = asyncHandler(async (req, res) => {
  const input = createManualPromotionSchema.parse(req.body);
  const suggestion = await promotionService.createManualPromotion(
    getRetailerId(req),
    input,
  );
  res.status(201).json({ suggestion });
});

// Apply the discount to the product for a retailer-specified duration.
export const applyPromotion = asyncHandler(async (req, res) => {
  const { id } = promotionIdParamSchema.parse(req.params);
  const input = applyPromotionSchema.parse(req.body);
  const suggestion = await promotionService.applyPromotion(
    getRetailerId(req),
    id,
    input,
  );
  res.status(200).json({ suggestion });
});

// End an applied discount early (manual).
export const endPromotion = asyncHandler(async (req, res) => {
  const { id } = promotionIdParamSchema.parse(req.params);
  const suggestion = await promotionService.endPromotion(getRetailerId(req), id);
  res.status(200).json({ suggestion });
});

// Dismiss (decline) a suggestion.
export const dismissPromotion = asyncHandler(async (req, res) => {
  const { id } = promotionIdParamSchema.parse(req.params);
  const suggestion = await promotionService.dismissPromotion(getRetailerId(req), id);
  res.status(200).json({ suggestion });
});

// Re-open a dismissed/expired suggestion back to PENDING.
export const reopenPromotion = asyncHandler(async (req, res) => {
  const { id } = promotionIdParamSchema.parse(req.params);
  const suggestion = await promotionService.reopenPromotion(getRetailerId(req), id);
  res.status(200).json({ suggestion });
});
