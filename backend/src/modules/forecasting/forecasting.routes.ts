import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import * as forecastingController from "./forecasting.controller.ts";

// Module 9 — Demand Forecasting. All routes behind auth + requireRetailer,
// scoped to the authenticated retailer's retailer_id.
const router = Router();

router.use(authenticate, requireRetailer);

// Literal paths declared BEFORE the "/:productId" group so they're never
// captured as a product id.
router.post("/train/:productId", forecastingController.trainModel);
router.get("/recommendations", forecastingController.listRecommendations);

router.get("/:productId", forecastingController.getForecast);
router.post("/:productId/recommend", forecastingController.recommend);

export default router;
