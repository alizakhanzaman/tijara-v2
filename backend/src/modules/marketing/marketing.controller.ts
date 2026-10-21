import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import * as marketingService from "./marketing.service.ts";
import {
  contentIdParamSchema,
  createBundleMarketingRequestSchema,
  createMarketingRequestSchema,
  createPromotionMarketingRequestSchema,
  downloadImageQuerySchema,
  editContentSchema,
} from "./marketing.validators.ts";

// Module 7 — AI Marketing Content Generator. All routes retailer-scoped.

export const createRequest = asyncHandler(async (req, res) => {
  const input = createMarketingRequestSchema.parse(req.body);
  const result = await marketingService.createRequestAndGenerate(
    getRetailerId(req),
    input,
  );
  res.status(201).json(result);
});

// Module 8 — generate promo content for a formalized bundle (on-demand only).
export const createBundleRequest = asyncHandler(async (req, res) => {
  const input = createBundleMarketingRequestSchema.parse(req.body);
  const result = await marketingService.createBundleRequestAndGenerate(
    getRetailerId(req),
    input,
  );
  res.status(201).json(result);
});

// Module 8 — generate promo content for an APPLIED promotion (on-demand only).
export const createPromotionRequest = asyncHandler(async (req, res) => {
  const input = createPromotionMarketingRequestSchema.parse(req.body);
  const result = await marketingService.createPromotionRequestAndGenerate(
    getRetailerId(req),
    input,
  );
  res.status(201).json(result);
});

export const listRequests = asyncHandler(async (req, res) => {
  const result = await marketingService.listRequests(getRetailerId(req));
  res.status(200).json(result);
});

export const getContent = asyncHandler(async (req, res) => {
  const { id } = contentIdParamSchema.parse(req.params);
  const content = await marketingService.getContent(getRetailerId(req), id);
  res.status(200).json({ content });
});

// Module 7 FE-3 — edit a caption variation of generated content.
export const updateContent = asyncHandler(async (req, res) => {
  const { id } = contentIdParamSchema.parse(req.params);
  const input = editContentSchema.parse(req.body);
  const content = await marketingService.updateCaption(
    getRetailerId(req),
    id,
    input,
  );
  res.status(200).json({ content });
});

// Module 7 FE-4 — download one generated image variant as a file attachment.
export const downloadImage = asyncHandler(async (req, res) => {
  const { id } = contentIdParamSchema.parse(req.params);
  const { variant } = downloadImageQuerySchema.parse(req.query);
  const { bytes, contentType, filename } =
    await marketingService.getImageForDownload(getRetailerId(req), id, variant);
  res.setHeader("Content-Type", contentType);
  res.setHeader("Content-Disposition", `attachment; filename="${filename}"`);
  res.setHeader("Content-Length", bytes.length);
  res.status(200).send(bytes);
});

export const deleteContent = asyncHandler(async (req, res) => {
  const { id } = contentIdParamSchema.parse(req.params);
  const result = await marketingService.deleteContent(getRetailerId(req), id);
  res.status(200).json({ ...result, message: "Marketing content deleted" });
});
