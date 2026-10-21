import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import * as bundleService from "./bundle.service.ts";
import {
  addBundleItemSchema,
  bundleIdParamSchema,
  bundleItemIdParamSchema,
  createBundleSchema,
  generateSuggestionsSchema,
  updateBundleSchema,
} from "./bundle.validators.ts";
import * as suggestionService from "./suggestion.service.ts";

// Module 8 — Bundling & Promotion Optimizer (bundle routes). All retailer-scoped.

// ---- Manual bundle CRUD ---------------------------------------------------

export const listBundles = asyncHandler(async (req, res) => {
  const result = await bundleService.listBundles(getRetailerId(req));
  res.status(200).json(result);
});

export const createBundle = asyncHandler(async (req, res) => {
  const input = createBundleSchema.parse(req.body);
  const bundle = await bundleService.createBundle(getRetailerId(req), input);
  res.status(201).json({ bundle });
});

export const getBundle = asyncHandler(async (req, res) => {
  const { id } = bundleIdParamSchema.parse(req.params);
  const bundle = await bundleService.getBundle(getRetailerId(req), id);
  res.status(200).json({ bundle });
});

export const updateBundle = asyncHandler(async (req, res) => {
  const { id } = bundleIdParamSchema.parse(req.params);
  const input = updateBundleSchema.parse(req.body);
  const bundle = await bundleService.updateBundle(getRetailerId(req), id, input);
  res.status(200).json({ bundle });
});

export const deleteBundle = asyncHandler(async (req, res) => {
  const { id } = bundleIdParamSchema.parse(req.params);
  const bundle = await bundleService.deactivateBundle(getRetailerId(req), id);
  res.status(200).json({ bundle, message: "Bundle deactivated" });
});

export const reactivateBundle = asyncHandler(async (req, res) => {
  const { id } = bundleIdParamSchema.parse(req.params);
  const bundle = await bundleService.reactivateBundle(getRetailerId(req), id);
  res.status(200).json({ bundle, message: "Bundle reactivated" });
});

// ---- Bundle items ---------------------------------------------------------

export const listBundleItems = asyncHandler(async (req, res) => {
  const { id } = bundleIdParamSchema.parse(req.params);
  const result = await bundleService.listBundleItems(getRetailerId(req), id);
  res.status(200).json(result);
});

export const addBundleItem = asyncHandler(async (req, res) => {
  const { id } = bundleIdParamSchema.parse(req.params);
  const input = addBundleItemSchema.parse(req.body);
  const bundle = await bundleService.addBundleItem(getRetailerId(req), id, input);
  res.status(201).json({ bundle });
});

export const removeBundleItem = asyncHandler(async (req, res) => {
  const { id, itemId } = bundleItemIdParamSchema.parse(req.params);
  const bundle = await bundleService.removeBundleItem(getRetailerId(req), id, itemId);
  res.status(200).json({ bundle, message: "Bundle item removed" });
});

// ---- AI suggestions -------------------------------------------------------

export const generateSuggestions = asyncHandler(async (req, res) => {
  const input = generateSuggestionsSchema.parse(req.body ?? {});
  const result = await suggestionService.generateSuggestions(
    getRetailerId(req),
    input,
  );
  res.status(result.sufficient_data ? 201 : 200).json(result);
});

export const listSuggestions = asyncHandler(async (req, res) => {
  const result = await suggestionService.listSuggestions(getRetailerId(req));
  res.status(200).json(result);
});

export const approveSuggestion = asyncHandler(async (req, res) => {
  const { id } = bundleIdParamSchema.parse(req.params);
  const bundle = await suggestionService.approveSuggestion(getRetailerId(req), id);
  res.status(200).json({ bundle, message: "Bundle approved" });
});

export const rejectSuggestion = asyncHandler(async (req, res) => {
  const { id } = bundleIdParamSchema.parse(req.params);
  const result = await suggestionService.rejectSuggestion(getRetailerId(req), id);
  res.status(200).json({ ...result, message: "Bundle suggestion rejected" });
});
