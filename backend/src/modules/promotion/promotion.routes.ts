import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import * as promotionController from "./promotion.controller.ts";

// Module 8 — promotion suggestions + applied-discount lifecycle. All routes behind
// auth + requireRetailer, scoped to the authenticated retailer's retailer_id.
const router = Router();

router.use(authenticate, requireRetailer);

router.post("/generate", promotionController.generatePromotions);
// Manually create a promotion (created already APPLIED / live).
router.post("/manual", promotionController.createManualPromotion);
router.get("/suggestions", promotionController.listSuggestions);
// Literal route declared before the /:id group.
router.get("/active", promotionController.listActive);
router.patch("/suggestions/:id/apply", promotionController.applyPromotion);
router.patch("/suggestions/:id/end", promotionController.endPromotion);
router.patch("/suggestions/:id/dismiss", promotionController.dismissPromotion);
router.patch("/suggestions/:id/reopen", promotionController.reopenPromotion);

export default router;
