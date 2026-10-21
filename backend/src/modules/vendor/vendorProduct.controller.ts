import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import { vendorIdParamSchema } from "./vendor.validators.ts";
import * as vendorProductService from "./vendorProduct.service.ts";
import {
  createVendorProductSchema,
  updateVendorProductSchema,
  vendorProductIdParamSchema,
} from "./vendorProduct.validators.ts";

export const linkProduct = asyncHandler(async (req, res) => {
  const { id } = vendorIdParamSchema.parse(req.params);
  const input = createVendorProductSchema.parse(req.body);
  const vendorProduct = await vendorProductService.linkProduct(
    getRetailerId(req),
    id,
    input,
  );
  res.status(201).json({ vendor_product: vendorProduct });
});

export const listVendorProducts = asyncHandler(async (req, res) => {
  const { id } = vendorIdParamSchema.parse(req.params);
  const vendorProducts = await vendorProductService.listVendorProducts(
    getRetailerId(req),
    id,
  );
  res.status(200).json({ vendor_products: vendorProducts });
});

export const updateVendorProduct = asyncHandler(async (req, res) => {
  const { id } = vendorProductIdParamSchema.parse(req.params);
  const input = updateVendorProductSchema.parse(req.body);
  const vendorProduct = await vendorProductService.updateVendorProduct(
    getRetailerId(req),
    id,
    input,
  );
  res.status(200).json({ vendor_product: vendorProduct });
});
