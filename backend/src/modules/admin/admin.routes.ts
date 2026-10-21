import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireAdmin } from "../../middleware/requireAdmin.ts";
import knowledgeRoutes from "../knowledge/knowledge.routes.ts";
import * as adminController from "./admin.controller.ts";

const router = Router();

router.use(authenticate, requireAdmin);

router.get("/stats", adminController.getStats);
router.get("/retailers", adminController.listRetailers);
router.patch("/retailers/:id/approve", adminController.approveRetailer);
router.patch("/retailers/:id/reject", adminController.rejectRetailer);
router.patch("/retailers/:id/suspend", adminController.suspendRetailer);

// Admin-only knowledge-base management (Module 1). Inherits the auth + admin
// guard applied above, so it does not re-declare middleware.
router.use("/knowledge-base", knowledgeRoutes);

export default router;
