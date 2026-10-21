import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import { uploadSingleImage } from "../../middleware/upload.ts";
import * as retailerController from "./retailer.controller.ts";

const router = Router();

router.use(authenticate, requireRetailer);

router.get("/profile", retailerController.getProfile);
router.patch("/profile", retailerController.updateProfile);
router.get("/agent-settings", retailerController.getAgentSettings);
router.patch("/agent-settings", retailerController.updateAgentSettings);
// Module 7 — retailer branding for marketing images.
router.get("/brand", retailerController.getBranding);
router.patch("/brand", retailerController.updateBranding);
router.post("/brand/logo", uploadSingleImage, retailerController.uploadBrandLogo);
router.delete("/brand/logo", retailerController.removeBrandLogo);
router.delete("/account", retailerController.deleteAccount);

export default router;
