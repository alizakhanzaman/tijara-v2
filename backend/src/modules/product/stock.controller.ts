import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import { adjustStockSchema, productIdParamSchema } from "./product.validators.ts";
import * as stockService from "./stock.service.ts";

export const adjustStock = asyncHandler(async (req, res) => {
  const { id } = productIdParamSchema.parse(req.params);
  const input = adjustStockSchema.parse(req.body);
  const result = await stockService.adjustStock(getRetailerId(req), id, input);
  res.status(200).json(result);
});

export const getStockHistory = asyncHandler(async (req, res) => {
  const { id } = productIdParamSchema.parse(req.params);
  const history = await stockService.getStockHistory(getRetailerId(req), id);
  res.status(200).json({ stock_history: history });
});
