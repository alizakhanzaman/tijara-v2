import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import * as channelService from "./channel.service.ts";
import {
  channelIdParamSchema,
  connectChannelSchema,
} from "./channel.validators.ts";

// Module 5 (self-service channels) — retailer-scoped. All routes behind
// authenticate + requireRetailer.

// POST /retailer/channels — validate with Meta, then connect (create/update).
export const connectChannel = asyncHandler(async (req, res) => {
  const input = connectChannelSchema.parse(req.body);
  const result = await channelService.connectChannel(getRetailerId(req), input);
  res.status(201).json(result);
});

// GET /retailer/channels — the retailer's connected channels (no secrets).
export const listChannels = asyncHandler(async (req, res) => {
  const result = await channelService.listChannels(getRetailerId(req));
  res.status(200).json(result);
});

// DELETE /retailer/channels/:id — disconnect (ownership-checked).
export const disconnectChannel = asyncHandler(async (req, res) => {
  const { id } = channelIdParamSchema.parse(req.params);
  const result = await channelService.disconnectChannel(getRetailerId(req), id);
  res.status(200).json(result);
});
