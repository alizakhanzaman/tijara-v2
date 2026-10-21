import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import * as channelController from "./channel.controller.ts";

// Module 5 (self-service channels) — retailer-driven WhatsApp/Instagram
// connection. All routes behind auth + requireRetailer, scoped to the
// authenticated retailer. Mounted at /retailer/channels.
const router = Router();

router.use(authenticate, requireRetailer);

router.get("/", channelController.listChannels);
router.post("/", channelController.connectChannel);
router.delete("/:id", channelController.disconnectChannel);

export default router;
