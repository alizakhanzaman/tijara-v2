import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import {
  recalculateAllVendorScores,
  recalculateVendorScore,
} from "./scoring.service.ts";
import * as vendorService from "./vendor.service.ts";
import {
  createVendorSchema,
  updateVendorSchema,
  vendorIdParamSchema,
} from "./vendor.validators.ts";

export const listVendors = asyncHandler(async (req, res) => {
  const vendors = await vendorService.listVendors(getRetailerId(req));
  res.status(200).json({ vendors });
});

export const getVendor = asyncHandler(async (req, res) => {
  const { id } = vendorIdParamSchema.parse(req.params);
  const vendor = await vendorService.getVendor(getRetailerId(req), id);
  res.status(200).json({ vendor });
});

export const createVendor = asyncHandler(async (req, res) => {
  const input = createVendorSchema.parse(req.body);
  const vendor = await vendorService.createVendor(getRetailerId(req), input);
  res.status(201).json({ vendor });
});

export const updateVendor = asyncHandler(async (req, res) => {
  const { id } = vendorIdParamSchema.parse(req.params);
  const input = updateVendorSchema.parse(req.body);
  const vendor = await vendorService.updateVendor(getRetailerId(req), id, input);
  res.status(200).json({ vendor });
});

export const deleteVendor = asyncHandler(async (req, res) => {
  const { id } = vendorIdParamSchema.parse(req.params);
  const vendor = await vendorService.deactivateVendor(getRetailerId(req), id);
  res.status(200).json({ vendor, message: "Vendor deactivated" });
});

export const recalculateScore = asyncHandler(async (req, res) => {
  const { id } = vendorIdParamSchema.parse(req.params);
  const retailerId = getRetailerId(req);
  // Ownership check (404 if not the retailer's active vendor) before scoring.
  await vendorService.getVendor(retailerId, id);
  const composite_score = await recalculateVendorScore(retailerId, id);
  res.status(200).json({ vendor_id: id, composite_score });
});

export const recalculateAllScores = asyncHandler(async (req, res) => {
  const changes = await recalculateAllVendorScores(getRetailerId(req));
  res.status(200).json({ recalculated: changes.length, changes });
});

export const reactivateVendor = asyncHandler(async (req, res) => {
  const { id } = vendorIdParamSchema.parse(req.params);
  const vendor = await vendorService.reactivateVendor(getRetailerId(req), id);
  res.status(200).json({ vendor, message: "Vendor reactivated" });
});
