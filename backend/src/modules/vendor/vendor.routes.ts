import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import * as vendorController from "./vendor.controller.ts";
import * as vendorProductController from "./vendorProduct.controller.ts";
import * as vendorRecommendationController from "./vendorRecommendation.controller.ts";

const router = Router();

router.use(authenticate, requireRetailer);

router.get("/", vendorController.listVendors);
router.post("/", vendorController.createVendor);

// Literal path — declared before the "/:id" group so it is never captured as an id.
router.post("/recalculate-all", vendorController.recalculateAllScores);

// AI vendor recommendations (Module 3 FE-6/FE-7). Literal "recommendations"
// prefix declared BEFORE the "/:id" group so "/recommendations" isn't captured as
// a vendor id.
router.post(
  "/recommendations/generate",
  vendorRecommendationController.generate,
);
router.get("/recommendations", vendorRecommendationController.list);
router.get(
  "/recommendations/:recommendationId",
  vendorRecommendationController.getOne,
);
router.post(
  "/recommendations/:recommendationId/override",
  vendorRecommendationController.override,
);

router.get("/:id", vendorController.getVendor);
router.patch("/:id", vendorController.updateVendor);
router.delete("/:id", vendorController.deleteVendor);

router.post("/:id/recalculate-score", vendorController.recalculateScore);
router.post("/:id/reactivate", vendorController.reactivateVendor);

// Vendor-product links nested under the owning vendor.
router.post("/:id/products", vendorProductController.linkProduct);
router.get("/:id/products", vendorProductController.listVendorProducts);

export default router;
