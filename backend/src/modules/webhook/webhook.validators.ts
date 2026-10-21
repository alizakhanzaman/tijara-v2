import { z } from "zod";

/**
 * Meta webhook verification handshake (GET). Sent by Meta once when you
 * register a callback URL. Express parses the dotted query keys literally, so
 * they arrive as `hub.mode` etc. We only require the three fields; the handler
 * compares the token and echoes the challenge.
 */
export const webhookVerifyQuerySchema = z.object({
  "hub.mode": z.string().optional(),
  "hub.verify_token": z.string().optional(),
  "hub.challenge": z.string().optional(),
});
export type WebhookVerifyQuery = z.infer<typeof webhookVerifyQuerySchema>;

// --- WhatsApp Cloud API POST payload ----------------------------------------
// We validate only the envelope shape we depend on. Unknown keys are stripped
// (zod's default), so status callbacks and future fields are tolerated. A body
// missing `object`/`entry` is rejected as malformed (400 via errorHandler).

const whatsappMessageSchema = z.object({
  from: z.string(), // sender's wa_id = platform_identifier
  id: z.string().optional(),
  timestamp: z.string().optional(),
  type: z.string().optional(),
  text: z.object({ body: z.string() }).optional(),
  // Image messages (Module 5 image orders): `image.id` is a Graph API media id
  // the agent resolves + downloads with the retailer's token; `caption` is the
  // optional text the customer typed with the photo.
  image: z
    .object({
      id: z.string(),
      mime_type: z.string().optional(),
      caption: z.string().optional(),
    })
    .optional(),
});

const whatsappChangeSchema = z.object({
  field: z.string().optional(),
  value: z
    .object({
      metadata: z
        .object({
          display_phone_number: z.string().optional(),
          phone_number_id: z.string().optional(), // identifies the business number
        })
        .optional(),
      contacts: z
        .array(
          z.object({
            wa_id: z.string().optional(),
            profile: z.object({ name: z.string().optional() }).optional(),
          }),
        )
        .optional(),
      messages: z.array(whatsappMessageSchema).optional(),
      // statuses: delivery/read receipts — present but ignored (no messages).
      statuses: z.array(z.unknown()).optional(),
    })
    .optional(),
});

export const whatsappWebhookSchema = z.object({
  object: z.string(),
  entry: z.array(
    z.object({
      id: z.string().optional(),
      changes: z.array(whatsappChangeSchema).optional(),
    }),
  ),
});
export type WhatsappWebhookPayload = z.infer<typeof whatsappWebhookSchema>;

// --- Instagram (Messenger platform) POST payload ----------------------------
// DMs arrive under entry[].messaging[]; entry[].id is the IG business account
// id that identifies which retailer received the message.

const instagramMessagingSchema = z.object({
  sender: z.object({ id: z.string() }), // sender IGSID = platform_identifier
  recipient: z.object({ id: z.string() }).optional(),
  timestamp: z.number().optional(),
  message: z
    .object({
      mid: z.string().optional(),
      text: z.string().optional(),
      // Messenger Platform sends a webhook for the PAGE's own outgoing messages
      // with is_echo=true. Must be captured (not stripped) so we can skip them —
      // otherwise the agent processes its own replies and loops.
      is_echo: z.boolean().optional(),
      // Image (and other media) DMs arrive as attachments; an image attachment
      // carries a direct CDN URL the agent downloads for Gemini vision.
      attachments: z
        .array(
          z.object({
            type: z.string().optional(),
            payload: z.object({ url: z.string().optional() }).optional(),
          }),
        )
        .optional(),
    })
    .optional(),
});

export const instagramWebhookSchema = z.object({
  object: z.string(),
  entry: z.array(
    z.object({
      id: z.string(), // IG business account id
      time: z.number().optional(),
      messaging: z.array(instagramMessagingSchema).optional(),
      // changes: comment/mention events — present but ignored here.
      changes: z.array(z.unknown()).optional(),
    }),
  ),
});
export type InstagramWebhookPayload = z.infer<typeof instagramWebhookSchema>;
