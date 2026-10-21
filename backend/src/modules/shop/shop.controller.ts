import { AppError } from "../../utils/AppError.ts";
import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import * as shopService from "./shop.service.ts";
import { createShopSchema, updateShopSchema } from "./shop.validators.ts";

export const getShop = asyncHandler(async (req, res) => {
  const shop = await shopService.getShop(getRetailerId(req));
  res.status(200).json({ shop });
});

export const createShop = asyncHandler(async (req, res) => {
  const input = createShopSchema.parse(req.body);
  const shop = await shopService.createShop(getRetailerId(req), input);
  res.status(201).json({ shop });
});

export const updateShop = asyncHandler(async (req, res) => {
  const input = updateShopSchema.parse(req.body);
  const shop = await shopService.updateShop(getRetailerId(req), input);
  res.status(200).json({ shop });
});

// Shop logo upload (multipart, field "image") — mirrors Module 4 product photos.
export const uploadShopLogo = asyncHandler(async (req, res) => {
  if (!req.file) {
    throw new AppError('No image file provided (send multipart field "image").', 400);
  }
  const shop = await shopService.setShopLogo(getRetailerId(req), {
    buffer: req.file.buffer,
    mimetype: req.file.mimetype,
  });
  res.status(200).json({ shop, message: "Shop logo updated" });
});
