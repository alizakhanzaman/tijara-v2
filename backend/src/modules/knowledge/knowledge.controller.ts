import type { Request } from "express";
import { asyncHandler } from "../../utils/asyncHandler.ts";
import { AppError } from "../../utils/AppError.ts";
import * as knowledgeService from "./knowledge.service.ts";
import {
  createEntrySchema,
  entryIdParamSchema,
  updateEntrySchema,
} from "./knowledge.validators.ts";

// The acting admin's user_id, used as AiKnowledgeBase.updated_by.
function actingAdminId(req: Request): string {
  const id = req.user?.id;
  if (!id) {
    throw new AppError("Not authenticated", 401);
  }
  return id;
}

export const listEntries = asyncHandler(async (_req, res) => {
  const result = await knowledgeService.listEntries();
  res.status(200).json(result);
});

export const createEntry = asyncHandler(async (req, res) => {
  const input = createEntrySchema.parse(req.body);
  const entry = await knowledgeService.createEntry(actingAdminId(req), input);
  res.status(201).json({ entry });
});

export const updateEntry = asyncHandler(async (req, res) => {
  const { id } = entryIdParamSchema.parse(req.params);
  const input = updateEntrySchema.parse(req.body);
  const entry = await knowledgeService.updateEntry(actingAdminId(req), id, input);
  res.status(200).json({ entry });
});
