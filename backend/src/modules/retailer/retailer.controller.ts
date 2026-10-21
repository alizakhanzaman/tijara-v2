import type { Request } from "express";
import { asyncHandler } from "../../utils/asyncHandler.ts";
import { AppError } from "../../utils/AppError.ts";
import * as retailerService from "./retailer.service.ts";
import {
  updateAgentSettingsSchema,
  updateBrandingSchema,
  updateProfileSchema,
} from "./retailer.validators.ts";

// requireRetailer guarantees this is set, but re-check so the value is typed as
// a non-null string and the scoping is explicit at the point of use.
function retailerId(req: Request): string {
  const id = req.user?.retailer_id;
  if (!id) {
    throw new AppError("Retailer context required", 403);
  }
  return id;
}

export const getProfile = asyncHandler(async (req, res) => {
  const retailer = await retailerService.getProfile(retailerId(req));
  res.status(200).json({ retailer });
});

export const updateProfile = asyncHandler(async (req, res) => {
  const input = updateProfileSchema.parse(req.body);
  const profile = await retailerService.updateProfile(retailerId(req), input);
  res.status(200).json({ profile });
});

// Module 5 — retailer's configurable agent timing settings (session/draft expiry
// + post-order cancellation window).
export const getAgentSettings = asyncHandler(async (req, res) => {
  const settings = await retailerService.getAgentSettings(retailerId(req));
  res.status(200).json({ settings });
});

export const updateAgentSettings = asyncHandler(async (req, res) => {
  const input = updateAgentSettingsSchema.parse(req.body);
  const settings = await retailerService.updateAgentSettings(
    retailerId(req),
    input,
  );
  res.status(200).json({ settings });
});

// Module 7 — retailer branding (accent colour + logo) auto-applied to marketing
// images.
export const getBranding = asyncHandler(async (req, res) => {
  const branding = await retailerService.getBranding(retailerId(req));
  res.status(200).json({ branding });
});

export const updateBranding = asyncHandler(async (req, res) => {
  const input = updateBrandingSchema.parse(req.body);
  const branding = await retailerService.updateBranding(retailerId(req), input);
  res.status(200).json({ branding });
});

// Brand logo upload (multipart, field "image") — reuses the product-photo path.
export const uploadBrandLogo = asyncHandler(async (req, res) => {
  if (!req.file) {
    throw new AppError('No image file provided (send multipart field "image").', 400);
  }
  const branding = await retailerService.setBrandLogo(retailerId(req), {
    buffer: req.file.buffer,
    mimetype: req.file.mimetype,
  });
  res.status(200).json({ branding, message: "Brand logo updated" });
});

export const removeBrandLogo = asyncHandler(async (req, res) => {
  const branding = await retailerService.removeBrandLogo(retailerId(req));
  res.status(200).json({ branding, message: "Brand logo removed" });
});

// FE-5 — retailer deletes their own account (soft delete + sign-out everywhere).
export const deleteAccount = asyncHandler(async (req, res) => {
  await retailerService.deactivateAccount(retailerId(req));
  res.status(200).json({
    message:
      "Your account has been deactivated and you have been signed out. Contact " +
      "support to reactivate it.",
  });
});
