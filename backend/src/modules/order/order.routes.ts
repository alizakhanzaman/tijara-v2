import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import * as orderController from "./order.controller.ts";

// Module 5 read API — retailer-scoped views of orders + drafts for the app.
const router = Router();

router.use(authenticate, requireRetailer);

router.get("/", orderController.listOrders);
// Module 4 (FE-6) — manually log a walk-in / phone sale.
router.post("/manual", orderController.createManual);
// Static path before "/:id" so a draft id can't be captured as an order id.
router.get("/drafts/:id", orderController.getDraft);
router.get("/:id", orderController.getOrder);

export default router;
