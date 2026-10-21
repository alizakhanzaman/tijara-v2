import { MessagePlatform } from "../../../generated/prisma/enums.ts";
import { env } from "../../config/env.ts";
import { prisma } from "../../lib/prisma.ts";
import { processMessageEvent } from "../agent/agent.service.ts";
import type {
  InstagramWebhookPayload,
  WhatsappWebhookPayload,
} from "./webhook.validators.ts";

/**
 * Result of ingesting one webhook delivery. `persisted` = MessageEvent rows
 * written; `skipped` = messages we saw but couldn't attribute to a retailer or
 * that carried no content (e.g. status callbacks, unknown business number).
 * `eventIds` = the ids just persisted, handed back so the controller can process
 * them AFTER acking Meta (see processPersistedEvents) rather than before.
 */
export interface IngestResult {
  persisted: number;
  skipped: number;
  eventIds: string[];
}

function safeJsonParse(raw: string): Record<string, unknown> | null {
  try {
    const parsed = JSON.parse(raw);
    return typeof parsed === "object" && parsed !== null
      ? (parsed as Record<string, unknown>)
      : null;
  } catch {
    return null;
  }
}

/**
 * Resolve which retailer owns an inbound message by matching the platform's
 * external identifier (WhatsApp phone_number_id / Instagram business account
 * id) against the retailer's ChannelConnector. The identifier is routing
 * metadata supplied by Meta — we match it against connectors WE provisioned, so
 * this never trusts a client-claimed tenant id (multi-tenant rule).
 *
 * The business identifier lives in the indexed `external_id` column (unique per
 * platform), so this is a single indexed lookup — not the earlier in-memory scan
 * — which matters now that self-service onboarding grows the connector count.
 */
async function resolveRetailerId(
  platform: MessagePlatform,
  externalId: string,
): Promise<string | null> {
  const connector = await prisma.channelConnector.findFirst({
    where: { platform, external_id: externalId },
    select: { retailer_id: true },
  });
  return connector?.retailer_id ?? null;
}

/**
 * The Meta app secret to verify a delivery's X-Hub-Signature-256 with: the
 * per-retailer `app_secret` stored on the resolving connector (bring-your-own-app
 * model), falling back to the platform env secret for connectors that don't carry
 * one (e.g. the original demo connectors). Null → no secret available (fail closed).
 */
export async function appSecretForExternalId(
  platform: MessagePlatform,
  externalId: string,
): Promise<string | null> {
  const connector = await prisma.channelConnector.findFirst({
    where: { platform, external_id: externalId },
    select: { api_credentials: true },
  });
  if (connector) {
    const secret = safeJsonParse(connector.api_credentials)?.app_secret;
    if (typeof secret === "string" && secret.length > 0) return secret;
  }
  // Env fallback for connectors without a stored per-retailer secret. Meta signs
  // deliveries with the secret of the app the product is subscribed under; in this
  // deployment both WhatsApp and the Instagram-via-Facebook-Page path run under the
  // Facebook app, so FACEBOOK_APP_SECRET is the primary fallback for both.
  if (platform === MessagePlatform.WHATSAPP) {
    return env.FACEBOOK_APP_SECRET || null;
  }
  return env.FACEBOOK_APP_SECRET || env.INSTAGRAM_APP_SECRET || null;
}

/**
 * Whether `token` matches ANY connector's stored verify_token for this platform.
 * Used by the webhook GET handshake so a retailer's own Meta app (with its own
 * verify token) can complete verification against our shared callback URL. A scan
 * is fine here — verification is a rare, setup-time call.
 */
export async function verifyTokenMatches(
  platform: MessagePlatform,
  token: string,
): Promise<boolean> {
  if (!token) return false;
  const connectors = await prisma.channelConnector.findMany({
    where: { platform },
    select: { api_credentials: true },
  });
  return connectors.some(
    (c) => safeJsonParse(c.api_credentials)?.verify_token === token,
  );
}

/** Normalized inbound message content, uniform across platforms. For an image,
 *  raw_content carries the caption (if any) and the media reference is stored so
 *  the agent can download it (WhatsApp media_id; Instagram direct URL). */
interface ParsedInbound {
  rawContent: string;
  messageType: string; // "text" | "image"
  mediaId?: string | null;
  mediaUrl?: string | null;
  mediaMime?: string | null;
}

async function persistMessageEvent(params: {
  retailerId: string;
  platform: MessagePlatform;
  platformIdentifier: string;
  parsed: ParsedInbound;
}): Promise<string> {
  const event = await prisma.messageEvent.create({
    data: {
      retailer_id: params.retailerId,
      platform: params.platform,
      platform_identifier: params.platformIdentifier,
      raw_content: params.parsed.rawContent,
      message_type: params.parsed.messageType,
      media_id: params.parsed.mediaId ?? null,
      media_url: params.parsed.mediaUrl ?? null,
      media_mime: params.parsed.mediaMime ?? null,
      is_processed: false,
    },
    select: { event_id: true },
  });
  return event.event_id;
}

/**
 * Phase B: process one persisted event. Wrapped so a processing failure never
 * turns into a non-2xx webhook response — Meta must still get its 200 ack. This is
 * now invoked AFTER the ack (see processPersistedEvents / the controller), so the
 * AI round-trip no longer delays Meta's response. No queue — just reordered.
 */
async function safelyProcess(eventId: string): Promise<void> {
  try {
    await processMessageEvent(eventId);
  } catch (err) {
    console.error(`[WEBHOOK] processing failed for event ${eventId}:`, err);
  }
}

/**
 * Process the events persisted by a delivery, AFTER the webhook has already acked
 * Meta 200. The controller calls this fire-and-forget (no await), so Meta's
 * response isn't blocked on the AI round-trip. Each event still goes through
 * safelyProcess, so a failure is swallowed and never crashes the request or the
 * process. Sequential, to preserve per-delivery ordering. Nothing about HOW
 * processMessageEvent runs or the is_processed flag changes here — only WHEN.
 */
export async function processPersistedEvents(eventIds: string[]): Promise<void> {
  for (const eventId of eventIds) {
    await safelyProcess(eventId);
  }
}

/**
 * Parse a WhatsApp Cloud API delivery and persist one MessageEvent per inbound
 * message. Status callbacks and messages from unrecognized business numbers are
 * skipped (not persisted). Never throws on unattributable messages — the caller
 * always acks 200 so Meta doesn't retry/disable the subscription.
 */
export async function ingestWhatsappPayload(
  payload: WhatsappWebhookPayload,
): Promise<IngestResult> {
  const result: IngestResult = { persisted: 0, skipped: 0, eventIds: [] };

  for (const entry of payload.entry) {
    for (const change of entry.changes ?? []) {
      const value = change.value;
      const messages = value?.messages ?? [];
      if (messages.length === 0) continue; // status callback / non-message

      const phoneNumberId = value?.metadata?.phone_number_id;
      const retailerId = phoneNumberId
        ? await resolveRetailerId(MessagePlatform.WHATSAPP, phoneNumberId)
        : null;

      if (!retailerId) {
        result.skipped += messages.length;
        continue;
      }

      for (const message of messages) {
        const eventId = await persistMessageEvent({
          retailerId,
          platform: MessagePlatform.WHATSAPP,
          platformIdentifier: message.from,
          parsed: parseWhatsappMessage(message),
        });
        result.persisted += 1;
        // Collect the id — processed AFTER the ack (controller → processPersistedEvents).
        result.eventIds.push(eventId);
      }
    }
  }

  return result;
}

function parseWhatsappMessage(message: {
  type?: string;
  text?: { body: string };
  image?: { id: string; mime_type?: string; caption?: string };
}): ParsedInbound {
  // Image order: store the media id (resolved + downloaded later with the
  // retailer's token) and the caption as raw_content.
  if (message.image?.id) {
    return {
      rawContent: message.image.caption ?? "",
      messageType: "image",
      mediaId: message.image.id,
      mediaMime: message.image.mime_type ?? null,
    };
  }
  if (message.text?.body) {
    return { rawContent: message.text.body, messageType: "text" };
  }
  // Other non-text messages (audio/location/etc.) — audited as a typed placeholder.
  return {
    rawContent: `[${message.type ?? "unsupported"} message]`,
    messageType: "text",
  };
}

/**
 * Parse an Instagram messaging delivery and persist one MessageEvent per inbound
 * DM. Same skip/ack semantics as WhatsApp.
 */
export async function ingestInstagramPayload(
  payload: InstagramWebhookPayload,
): Promise<IngestResult> {
  const result: IngestResult = { persisted: 0, skipped: 0, eventIds: [] };

  for (const entry of payload.entry) {
    const messagingEvents = entry.messaging ?? [];
    if (messagingEvents.length === 0) continue;

    const retailerId = await resolveRetailerId(MessagePlatform.INSTAGRAM, entry.id);

    if (!retailerId) {
      result.skipped += messagingEvents.length;
      continue;
    }

    for (const event of messagingEvents) {
      // Skip the page's OWN outgoing messages echoed back by the Messenger
      // Platform (is_echo=true), and any event whose sender is the business
      // account itself — otherwise the agent processes its own replies and loops.
      if (event.message?.is_echo || event.sender.id === entry.id) {
        result.skipped += 1;
        continue;
      }
      const msg = event.message;
      // An image attachment carries a direct CDN URL → treat as an image order.
      const imageAttachment = msg?.attachments?.find(
        (a) => a.type === "image" && a.payload?.url,
      );
      let parsed: ParsedInbound | null = null;
      if (imageAttachment?.payload?.url) {
        parsed = {
          rawContent: msg?.text ?? "",
          messageType: "image",
          mediaUrl: imageAttachment.payload.url,
        };
      } else if (msg?.text) {
        parsed = { rawContent: msg.text, messageType: "text" };
      }
      if (!parsed) {
        // Reactions, read receipts, or non-image attachment DMs — nothing to store.
        result.skipped += 1;
        continue;
      }
      const eventId = await persistMessageEvent({
        retailerId,
        platform: MessagePlatform.INSTAGRAM,
        platformIdentifier: event.sender.id,
        parsed,
      });
      result.persisted += 1;
      // Collect the id — processed AFTER the ack (controller → processPersistedEvents).
      result.eventIds.push(eventId);
    }
  }

  return result;
}
