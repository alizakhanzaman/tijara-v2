import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import * as configController from "./evaluationConfig.controller.ts";

// Mounted at /vendor-evaluation-config (one config per retailer).
const router = Router();

router.use(authenticate, requireRetailer);

router.get("/", configController.getEvaluationConfig);
router.put("/", configController.putEvaluationConfig);

export default router;
