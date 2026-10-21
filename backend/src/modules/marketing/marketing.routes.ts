import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import * as marketingController from "./marketing.controller.ts";

// Module 7 — AI Marketing Content Generator. All routes behind auth +
// requireRetailer, scoped to the authenticated retailer's retailer_id.
const router = Router();

router.use(authenticate, requireRetailer);

router.post("/requests", marketingController.createRequest);
// Module 8 — bundle-combo promo (on-demand, retailer-triggered).
router.post("/bundle-requests", marketingController.createBundleRequest);
// Module 8 — applied-promotion promo content (on-demand, retailer-triggered).
router.post("/promotion-requests", marketingController.createPromotionRequest);
router.get("/requests", marketingController.listRequests);
router.get("/content/:id", marketingController.getContent);
// FE-4 download — literal suffix declared before the bare "/content/:id" verbs
// don't collide (distinct method/suffix), but keep it grouped with reads.
router.get("/content/:id/image", marketingController.downloadImage);
// FE-3 edit caption.
router.patch("/content/:id", marketingController.updateContent);
router.delete("/content/:id", marketingController.deleteContent);

export default router;
