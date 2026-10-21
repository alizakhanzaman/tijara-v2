import crypto from "node:crypto";
import type { Request, RequestHandler, Response } from "express";
import { MessagePlatform } from "../../../generated/prisma/enums.ts";
import { env } from "../../config/env.ts";
import { asyncHandler } from "../../utils/asyncHandler.ts";
import * as webhookService from "./webhook.service.ts";
import {
  instagramWebhookSchema,
  webhookVerifyQuerySchema,
  whatsappWebhookSchema,
} from "./webhook.validators.ts";

/**
 * Verify Meta's X-Hub-Signature-256 over the RAW request body (captured on
 * req.rawBody by the express.json `verify` hook). The HMAC key is the Meta app
 * secret of the app that sent the delivery — resolved per-retailer from the
 * connector (bring-your-own-app), with the platform env secret as fallback.
 *
 * Returns true to proceed. On failure: "enforce" (default) responds 401 and
 * returns false (caller stops); "warn" logs and proceeds; "off" skips entirely.
 * This closes the pre-existing gap where anyone who found the callback URL could
 * POST forged events — a prerequisite for onboarding retailers beyond the demo.
 */
async function verifyMetaSignature(
  req: Request,
  res: Response,
  platform: MessagePlatform,
  externalId: string | undefined,
): Promise<boolean> {
  if (env.WEBHOOK_SIGNATURE_MODE === "off") return true;

  const fail = (reason: string): boolean => {
    if (env.WEBHOOK_SIGNATURE_MODE === "warn") {
      console.warn(`[WEBHOOK] signature check (warn): ${reason} — processing anyway`);
      return true;
    }
    console.warn(`[WEBHOOK] signature check FAILED: ${reason} — 401`);
    res.status(401).json({ error: "Invalid webhook signature" });
    return false;
  };

  const header = req.get("x-hub-signature-256");
  if (!header || !header.startsWith("sha256=")) return fail("missing X-Hub-Signature-256");
  const raw = req.rawBody;
  if (!raw) return fail("no raw body captured");
  if (!externalId) return fail("could not determine the sending business id");

  const secret = await webhookService.appSecretForExternalId(platform, externalId);
  if (!secret) return fail("no app secret available for this connector");

  const expected =
    "sha256=" + crypto.createHmac("sha256", secret).update(raw, "utf8").digest("hex");
  const a = Buffer.from(header);
  const b = Buffer.from(expected);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
    return fail("signature mismatch");
  }
  return true;
}

/**
 * Handle Meta's webhook verification GET. Meta sends hub.mode=subscribe,
 * hub.verify_token and hub.challenge. When the token matches the configured
 * one, echo the challenge back as plain text with 200; otherwise 403. An empty
 * configured token never matches (fails safe when unset).
 */
function handleVerification(
  label: string,
  platform: MessagePlatform,
  expectedToken: string,
): RequestHandler {
  return asyncHandler(async (req, res) => {
    const query = webhookVerifyQuerySchema.parse(req.query);
    const mode = query["hub.mode"];
    const token = query["hub.verify_token"] ?? "";
    const challenge = query["hub.challenge"] ?? "";

    // Match the platform env token OR any connector's own verify_token, so a
    // retailer's own Meta app (with its own verify token) can complete the
    // handshake against our shared callback URL (multi-tenant self-service).
    const matches =
      (expectedToken !== "" && token === expectedToken) ||
      (await webhookService.verifyTokenMatches(platform, token));

    if (mode === "subscribe" && token !== "" && matches) {
      console.log(`[WEBHOOK] ${label} verification OK — echoing challenge`);
      res.status(200).type("text/plain").send(challenge);
      return;
    }
    console.warn(
      `[WEBHOOK] ${label} verification FAILED — mode=${mode ?? "(none)"} matched=${matches}`,
    );
    res.status(403).json({ error: "Webhook verification failed" });
  });
}

export const verifyWhatsappWebhook = handleVerification(
  "whatsapp",
  MessagePlatform.WHATSAPP,
  env.WHATSAPP_VERIFY_TOKEN,
);
export const verifyInstagramWebhook = handleVerification(
  "instagram",
  MessagePlatform.INSTAGRAM,
  env.INSTAGRAM_VERIFY_TOKEN,
);

/**
 * Receive a WhatsApp delivery. Parses + persists inbound messages, acks 200
 * IMMEDIATELY (Meta retries and eventually disables subscriptions on non-2xx),
 * then processes the persisted events fire-and-forget — so Meta's response is
 * never blocked on the AI round-trip. A structurally malformed body fails Zod
 * parsing → 400 via errorHandler.
 */
export const receiveWhatsappWebhook = asyncHandler(async (req, res) => {
  const payload = whatsappWebhookSchema.parse(req.body);
  // Business id = the WhatsApp phone_number_id the delivery is for.
  const phoneNumberId =
    payload.entry?.[0]?.changes?.[0]?.value?.metadata?.phone_number_id;
  const ok = await verifyMetaSignature(
    req,
    res,
    MessagePlatform.WHATSAPP,
    phoneNumberId,
  );
  if (!ok) return; // 401 already sent (enforce mode)
  const { eventIds, ...result } = await webhookService.ingestWhatsappPayload(payload);
  // Ack Meta first — BEFORE the AI round-trip.
  res.status(200).json({ received: true, ...result });
  // Then process the persisted events (fire-and-forget; safelyProcess wraps each,
  // so a failure never crashes the request or the process).
  void webhookService.processPersistedEvents(eventIds);
});

export const receiveInstagramWebhook = asyncHandler(async (req, res) => {
  const payload = instagramWebhookSchema.parse(req.body);
  // Business id = the IG business account id (entry.id).
  const igBusinessId = payload.entry?.[0]?.id;
  const ok = await verifyMetaSignature(
    req,
    res,
    MessagePlatform.INSTAGRAM,
    igBusinessId,
  );
  if (!ok) return; // 401 already sent (enforce mode)
  const { eventIds, ...result } = await webhookService.ingestInstagramPayload(payload);
  // Ack Meta first — BEFORE the AI round-trip.
  res.status(200).json({ received: true, ...result });
  // Then process the persisted events (fire-and-forget; safelyProcess wraps each,
  // so a failure never crashes the request or the process).
  void webhookService.processPersistedEvents(eventIds);
});
