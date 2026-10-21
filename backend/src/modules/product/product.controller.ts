import { asyncHandler } from "../../utils/asyncHandler.ts";
import { AppError } from "../../utils/AppError.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import { rebuildIndexForRetailer } from "../agent/matching.service.ts";
import { generateAndStoreKeywords } from "./keyword.service.ts";
import * as productService from "./product.service.ts";
import {
  addVariantSchema,
  createProductSchema,
  listProductsQuerySchema,
  productIdParamSchema,
  updateProductSchema,
} from "./product.validators.ts";

export const listProducts = asyncHandler(async (req, res) => {
  const query = listProductsQuerySchema.parse(req.query);
  const products = await productService.listProducts(getRetailerId(req), query);
  res.status(200).json({ products });
});

export const getProduct = asyncHandler(async (req, res) => {
  const { id } = productIdParamSchema.parse(req.params);
  const product = await productService.getProduct(getRetailerId(req), id);
  res.status(200).json({ product });
});

export const createProduct = asyncHandler(async (req, res) => {
  const input = createProductSchema.parse(req.body);
  const product = await productService.createProduct(getRetailerId(req), input);
  res.status(201).json({ product });
});

export const updateProduct = asyncHandler(async (req, res) => {
  const { id } = productIdParamSchema.parse(req.params);
  const input = updateProductSchema.parse(req.body);
  const product = await productService.updateProduct(getRetailerId(req), id, input);
  res.status(200).json({ product });
});

export const deleteProduct = asyncHandler(async (req, res) => {
  const { id } = productIdParamSchema.parse(req.params);
  const product = await productService.deactivateProduct(getRetailerId(req), id);
  res.status(200).json({ product, message: "Product deactivated" });
});

export const reactivateProduct = asyncHandler(async (req, res) => {
  const { id } = productIdParamSchema.parse(req.params);
  const product = await productService.reactivateProduct(getRetailerId(req), id);
  res.status(200).json({ product, message: "Product reactivated" });
});

// Module 4 — list a variant parent's variants.
export const listVariants = asyncHandler(async (req, res) => {
  const { id } = productIdParamSchema.parse(req.params);
  const variants = await productService.listVariants(getRetailerId(req), id);
  res.status(200).json({ variants });
});

// Module 4 — add one variant to an existing parent.
export const addVariant = asyncHandler(async (req, res) => {
  const { id } = productIdParamSchema.parse(req.params);
  const input = addVariantSchema.parse(req.body);
  const variant = await productService.addVariant(getRetailerId(req), id, input);
  res.status(201).json({ variant });
});

// Module 5 Phase C — manual keyword (re)generation for one product. Also used to
// retry after the automatic on-create hook failed, or refresh after an edit.
export const generateProductKeywords = asyncHandler(async (req, res) => {
  const { id } = productIdParamSchema.parse(req.params);
  const retailerId = getRetailerId(req);
  await productService.getProduct(retailerId, id); // 404 if not owned/active
  const mapping = await generateAndStoreKeywords(retailerId, id);
  res.status(200).json({ mapping, message: "Keywords generated" });
});

// Module 5 Phase C — force a rebuild of this retailer's semantic (FAISS) index.
export const rebuildProductIndex = asyncHandler(async (req, res) => {
  const result = await rebuildIndexForRetailer(getRetailerId(req));
  res.status(200).json({ ...result, message: "Semantic index rebuilt" });
});

// Module 4 — upload/replace a product photo (multipart, field "image"). The
// uploadSingleImage middleware validates type/size before this runs.
export const uploadProductImage = asyncHandler(async (req, res) => {
  const { id } = productIdParamSchema.parse(req.params);
  if (!req.file) {
    throw new AppError('No image file provided (send multipart field "image").', 400);
  }
  const product = await productService.setProductImage(getRetailerId(req), id, {
    buffer: req.file.buffer,
    mimetype: req.file.mimetype,
  });
  res.status(200).json({ product, message: "Product image updated" });
});
