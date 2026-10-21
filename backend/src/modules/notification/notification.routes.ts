import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import * as notificationController from "./notification.controller.ts";

const router = Router();

router.use(authenticate, requireRetailer);

router.get("/", notificationController.listNotifications);
router.patch("/:id/read", notificationController.markRead);

export default router;
