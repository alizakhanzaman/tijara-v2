import { asyncHandler } from "../../utils/asyncHandler.ts";
import * as adminService from "./admin.service.ts";
import {
  listRetailersQuerySchema,
  platformStatsQuerySchema,
  retailerIdParamSchema,
} from "./admin.validators.ts";

export const listRetailers = asyncHandler(async (req, res) => {
  const query = listRetailersQuerySchema.parse(req.query);
  const retailers = await adminService.listRetailers(query.account_status);
  res.status(200).json({ retailers });
});

// Module 1 (FE-6) — platform-wide activity monitoring.
export const getStats = asyncHandler(async (req, res) => {
  const { active_days } = platformStatsQuerySchema.parse(req.query);
  const stats = await adminService.getPlatformStats(active_days);
  res.status(200).json({ stats });
});

export const approveRetailer = asyncHandler(async (req, res) => {
  const { id } = retailerIdParamSchema.parse(req.params);
  const retailer = await adminService.approveRetailer(id);
  res.status(200).json({ retailer });
});

export const rejectRetailer = asyncHandler(async (req, res) => {
  const { id } = retailerIdParamSchema.parse(req.params);
  const retailer = await adminService.rejectRetailer(id);
  res.status(200).json({ retailer });
});

export const suspendRetailer = asyncHandler(async (req, res) => {
  const { id } = retailerIdParamSchema.parse(req.params);
  const retailer = await adminService.suspendRetailer(id);
  res.status(200).json({ retailer });
});
