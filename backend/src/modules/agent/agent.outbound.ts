import { MessagePlatform } from "../../../generated/prisma/enums.ts";
import { env } from "../../config/env.ts";
import { prisma } from "../../lib/prisma.ts";

export interface SendReplyParams {
  retailerId: string;
  platform: MessagePlatform;
  /** The customer's platform identifier (WhatsApp wa_id / Instagram IGSID). */
  recipient: string;
  text: string;
}

export interface SendReplyResult {
  delivered: boolean;
  mode: "stub" | "live";
}

/**
 * Outbound reply sender (Module 5). The `sendReplyToCustomer` seam is unchanged
 * from the Phase B stub so the agent loop never had to change — Phase D swaps in
 * the real send behind `OUTBOUND_SEND_MODE`:
 *   - "stub" (default): just logs what/where — for tests and offline demos.
 *   - "live": real WhatsApp Business Graph API call using the retailer's
 *     ChannelConnector credentials for tenant routing.
 *
 * Intentionally never throws: a failed send must not roll back an already-
 * committed order or break message processing — failures are logged best-effort.
 */
export async function sendReplyToCustomer(
  params: SendReplyParams,
): Promise<SendReplyResult> {
  if (env.OUTBOUND_SEND_MODE !== "live") {
    console.log(
      `[AGENT SEND stub] platform=${params.platform} -> recipient=${params.recipient} ` +
        `(retailer=${params.retailerId}) :: ${params.text}`,
    );
    return { delivered: true, mode: "stub" };
  }

  try {
    if (params.platform === MessagePlatform.WHATSAPP) {
      await sendWhatsapp(params);
      console.log(
        `[AGENT SEND live] WHATSAPP -> ${params.recipient} delivered :: ${params.text.slice(0, 60)}`,
      );
      return { delivered: true, mode: "live" };
    }
    if (params.platform === MessagePlatform.INSTAGRAM) {
      await sendInstagram(params);
      console.log(
        `[AGENT SEND live] INSTAGRAM -> ${params.recipient} delivered :: ${params.text.slice(0, 60)}`,
      );
      return { delivered: true, mode: "live" };
    }
    console.warn(`[AGENT SEND live] unsupported platform ${params.platform}`);
    return { delivered: false, mode: "live" };
  } catch (err) {
    console.error("[AGENT SEND live] send failed (order, if any, is unaffected):", err);
    return { delivered: false, mode: "live" };
  }
}

/** Resolve a retailer's WhatsApp Cloud API creds from its ChannelConnector. */
async function whatsappCreds(retailerId: string): Promise<{ token: string; phoneNumberId: string }> {
  const connector = await prisma.channelConnector.findFirst({
    where: { retailer_id: retailerId, platform: MessagePlatform.WHATSAPP },
  });
  if (!connector) throw new Error(`no WhatsApp ChannelConnector for retailer ${retailerId}`);
  const creds = JSON.parse(connector.api_credentials) as {
    access_token?: string;
    phone_number_id?: string;
  };
  if (!creds.access_token || !creds.phone_number_id) {
    throw new Error("WhatsApp connector missing access_token/phone_number_id");
  }
  return { token: creds.access_token, phoneNumberId: creds.phone_number_id };
}

/**
 * Send a text message via the WhatsApp Business Cloud API. Resolves the sending
 * number + token from the retailer's WhatsApp ChannelConnector (the same JSON
 * credentials the inbound webhook resolves tenants against).
 */
async function sendWhatsapp(params: SendReplyParams): Promise<void> {
  const { token, phoneNumberId } = await whatsappCreds(params.retailerId);
  const url = `https://graph.facebook.com/${env.WHATSAPP_GRAPH_API_VERSION}/${phoneNumberId}/messages`;
  const res = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      messaging_product: "whatsapp",
      to: params.recipient,
      type: "text",
      text: { body: params.text },
    }),
  });
  if (!res.ok) {
    const body = await res.text().catch(() => "");
    throw new Error(`WhatsApp API ${res.status}: ${body.slice(0, 200)}`);
  }
}

export interface SendDocumentParams {
  retailerId: string;
  platform: MessagePlatform;
  recipient: string;
  /** Public URL of the document (Cloudinary/local) — WhatsApp fetches it by link. */
  url: string;
  filename: string;
  caption?: string;
}

/**
 * Send a document (e.g. the catalog PDF) — WhatsApp `type:document` by link (Meta
 * fetches the public URL, no re-upload). Instagram messaging can't attach arbitrary
 * documents, so it falls back to sending the link as a text message. Best-effort;
 * never throws (a failed attachment must not break message processing).
 */
export async function sendDocumentToCustomer(
  params: SendDocumentParams,
): Promise<SendReplyResult> {
  if (env.OUTBOUND_SEND_MODE !== "live") {
    console.log(
      `[AGENT SEND DOC stub] platform=${params.platform} -> ${params.recipient} ` +
        `(retailer=${params.retailerId}) :: ${params.filename} @ ${params.url}`,
    );
    return { delivered: true, mode: "stub" };
  }
  try {
    if (params.platform === MessagePlatform.WHATSAPP) {
      const { token, phoneNumberId } = await whatsappCreds(params.retailerId);
      const url = `https://graph.facebook.com/${env.WHATSAPP_GRAPH_API_VERSION}/${phoneNumberId}/messages`;
      const res = await fetch(url, {
        method: "POST",
        headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          messaging_product: "whatsapp",
          to: params.recipient,
          type: "document",
          document: {
            link: params.url,
            filename: params.filename,
            ...(params.caption ? { caption: params.caption } : {}),
          },
        }),
      });
      if (!res.ok) {
        const body = await res.text().catch(() => "");
        throw new Error(`WhatsApp document API ${res.status}: ${body.slice(0, 200)}`);
      }
      console.log(`[AGENT SEND DOC live] WHATSAPP -> ${params.recipient} :: ${params.filename}`);
      return { delivered: true, mode: "live" };
    }
    if (params.platform === MessagePlatform.INSTAGRAM) {
      // IG messaging can't attach documents → send the link as text.
      await sendInstagram({
        retailerId: params.retailerId,
        platform: params.platform,
        recipient: params.recipient,
        text: `📄 Our full catalog: ${params.url}`,
      });
      return { delivered: true, mode: "live" };
    }
    return { delivered: false, mode: "live" };
  } catch (err) {
    console.error("[AGENT SEND DOC live] document send failed:", err);
    return { delivered: false, mode: "live" };
  }
}

/**
 * Send an Instagram DM reply via the Instagram Messaging API (Instagram Login
 * flow, graph.instagram.com). The recipient is the customer's IGSID captured on
 * the inbound webhook (persisted as MessageEvent.platform_identifier). Uses the
 * token-scoped `me/messages` endpoint so it doesn't depend on the stored account
 * id. Only deliverable within the 24-hour standard-messaging window (fine right
 * after the customer DMs). Credentials come from the retailer's Instagram
 * ChannelConnector — same tenant-routing pattern as WhatsApp.
 */
async function sendInstagram(params: SendReplyParams): Promise<void> {
  const connector = await prisma.channelConnector.findFirst({
    where: { retailer_id: params.retailerId, platform: MessagePlatform.INSTAGRAM },
  });
  if (!connector) {
    throw new Error(
      `no Instagram ChannelConnector for retailer ${params.retailerId}`,
    );
  }
  const creds = JSON.parse(connector.api_credentials) as {
    access_token?: string;
    page_id?: string;
  };
  if (!creds.access_token) {
    throw new Error("Instagram connector missing access_token");
  }

  // Two supported paths (recipient is the sender's IGSID from the webhook):
  //  - Messenger Platform (page_id present): IG connected to a Facebook Page →
  //    POST graph.facebook.com/<page-id>/messages with the Page token. This one
  //    delivers in Development mode for tester accounts (no app publish needed).
  //  - Instagram Login API (no page_id): POST graph.instagram.com/me/messages.
  const url = creds.page_id
    ? `https://graph.facebook.com/${env.WHATSAPP_GRAPH_API_VERSION}/${creds.page_id}/messages`
    : `https://graph.instagram.com/${env.WHATSAPP_GRAPH_API_VERSION}/me/messages`;
  const body = creds.page_id
    ? {
        messaging_product: "instagram",
        recipient: { id: params.recipient },
        message: { text: params.text },
        messaging_type: "RESPONSE",
      }
    : { recipient: { id: params.recipient }, message: { text: params.text } };

  const res = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${creds.access_token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(body),
  });
  if (!res.ok) {
    const responseBody = await res.text().catch(() => "");
    throw new Error(`Instagram API ${res.status}: ${responseBody.slice(0, 200)}`);
  }
}
