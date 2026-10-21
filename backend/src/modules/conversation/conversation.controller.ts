import { z } from "zod";
import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import * as conversationService from "./conversation.service.ts";

const idParamSchema = z.object({
  id: z.string().trim().min(1, "id is required"),
});

export const listConversations = asyncHandler(async (req, res) => {
  const sessions = await conversationService.listSessions(getRetailerId(req));
  res.status(200).json({ sessions });
});

export const getConversation = asyncHandler(async (req, res) => {
  const { id } = idParamSchema.parse(req.params);
  const thread = await conversationService.getSessionThread(
    getRetailerId(req),
    id,
  );
  res.status(200).json(thread);
});

export const deleteConversation = asyncHandler(async (req, res) => {
  const { id } = idParamSchema.parse(req.params);
  await conversationService.deleteSession(getRetailerId(req), id);
  res.status(204).send();
});
