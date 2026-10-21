import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import * as analyticsService from "./analytics.service.ts";
import {
  analyticsRangeSchema,
  productRollupParamSchema,
  productRollupQuerySchema,
  salesTrendQuerySchema,
} from "./analytics.validators.ts";

export const getKpis = asyncHandler(async (req, res) => {
  const range = analyticsRangeSchema.parse(req.query);
  const kpis = await analyticsService.getKpis(getRetailerId(req), range);
  res.status(200).json(kpis);
});

export const getSalesTrend = asyncHandler(async (req, res) => {
  const query = salesTrendQuerySchema.parse(req.query);
  const trend = await analyticsService.getSalesTrend(getRetailerId(req), query);
  res.status(200).json(trend);
});

export const getVendorPerformance = asyncHandler(async (req, res) => {
  const result = await analyticsService.getVendorPerformance(getRetailerId(req));
  res.status(200).json(result);
});

// Module 4 × 6 — parent-level variant roll-up (aggregate across all variants).
export const getProductRollup = asyncHandler(async (req, res) => {
  const { productId } = productRollupParamSchema.parse(req.params);
  const query = productRollupQuerySchema.parse(req.query);
  const rollup = await analyticsService.getProductRollup(
    getRetailerId(req),
    productId,
    query,
  );
  res.status(200).json(rollup);
});
