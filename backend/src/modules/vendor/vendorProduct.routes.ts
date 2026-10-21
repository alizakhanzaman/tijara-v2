import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import * as vendorProductController from "./vendorProduct.controller.ts";

// Mounted at /vendor-products for operations on an existing link by its own id.
const router = Router();

router.use(authenticate, requireRetailer);

router.patch("/:id", vendorProductController.updateVendorProduct);

export default router;
