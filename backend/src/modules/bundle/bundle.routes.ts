import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import * as bundleController from "./bundle.controller.ts";

// Module 8 — Bundling & Promotion Optimizer (bundles). All routes behind auth +
// requireRetailer, scoped to the authenticated retailer's retailer_id.
const router = Router();

router.use(authenticate, requireRetailer);

// Literal paths declared BEFORE the "/:id" group so they're never captured as ids.
router.post("/generate-suggestions", bundleController.generateSuggestions);
router.get("/suggestions", bundleController.listSuggestions);

router.get("/", bundleController.listBundles);
router.post("/", bundleController.createBundle);

router.get("/:id", bundleController.getBundle);
router.patch("/:id", bundleController.updateBundle);
router.delete("/:id", bundleController.deleteBundle);

router.post("/:id/reactivate", bundleController.reactivateBundle);

// AI-suggestion review actions (approve activates, reject deletes the suggestion).
router.post("/:id/approve", bundleController.approveSuggestion);
router.post("/:id/reject", bundleController.rejectSuggestion);

// Bundle-item links nested under the owning bundle.
router.get("/:id/items", bundleController.listBundleItems);
router.post("/:id/items", bundleController.addBundleItem);
router.delete("/:id/items/:itemId", bundleController.removeBundleItem);

export default router;
