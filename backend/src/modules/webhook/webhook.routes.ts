import { Router } from "express";
import * as webhookController from "./webhook.controller.ts";

// NOTE: these routes are intentionally NOT behind authenticate/requireRetailer.
// Meta's servers call them directly with no JWT. Tenant attribution happens
// inside the service by matching the payload's business identifier to a
// provisioned ChannelConnector (see webhook.service.ts).
const router = Router();

router.get("/whatsapp", webhookController.verifyWhatsappWebhook);
router.post("/whatsapp", webhookController.receiveWhatsappWebhook);

router.get("/instagram", webhookController.verifyInstagramWebhook);
router.post("/instagram", webhookController.receiveInstagramWebhook);

export default router;
