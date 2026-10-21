import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import * as orderService from "./order.read.service.ts";
import { createManualOrder } from "./order.write.service.ts";
import {
  createManualOrderSchema,
  orderIdParamSchema,
} from "./order.validators.ts";

export const listOrders = asyncHandler(async (req, res) => {
  const result = await orderService.listOrdersAndDrafts(getRetailerId(req));
  res.status(200).json(result);
});

// Module 4 (FE-6) — manually create an order (walk-in / phone sale).
export const createManual = asyncHandler(async (req, res) => {
  const input = createManualOrderSchema.parse(req.body);
  const order = await createManualOrder(getRetailerId(req), input);
  res.status(201).json({ order });
});

export const getOrder = asyncHandler(async (req, res) => {
  const { id } = orderIdParamSchema.parse(req.params);
  const order = await orderService.getOrderDetail(getRetailerId(req), id);
  res.status(200).json({ order });
});

export const getDraft = asyncHandler(async (req, res) => {
  const { id } = orderIdParamSchema.parse(req.params);
  const draft = await orderService.getDraftDetail(getRetailerId(req), id);
  res.status(200).json({ draft });
});
