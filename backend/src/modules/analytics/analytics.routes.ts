import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import * as analyticsController from "./analytics.controller.ts";

// Module 6 — Business Analytics. Read-only, retailer-scoped aggregates over data
// Modules 1–5 already produce. All routes behind auth + requireRetailer.
const router = Router();

router.use(authenticate, requireRetailer);

router.get("/kpis", analyticsController.getKpis);
router.get("/sales-trend", analyticsController.getSalesTrend);
router.get("/vendor-performance", analyticsController.getVendorPerformance);
// Parent-level variant roll-up (aggregate across a base product's variants).
router.get("/product-rollup/:productId", analyticsController.getProductRollup);

export default router;
