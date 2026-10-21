import { MessagePlatform } from "../../../generated/prisma/enums.ts";
import { env } from "../../config/env.ts";
import { prisma } from "../../lib/prisma.ts";

/**
 * Inbound media download (Module 5 — image orders). Given a persisted image
 * MessageEvent's media reference, download the actual image bytes so the agent
 * can hand them to Gemini vision. Tenant-scoped: credentials come from the
 * retailer's own ChannelConnector (the same JSON the outbound sender + inbound
 * webhook resolution use), so one retailer can never pull another's media.
 *
 *  - WhatsApp: `media_id` is a Graph API handle. Resolve it to a short-lived
 *    download URL (GET /<media-id>) then fetch the bytes — BOTH calls need the
 *    retailer's access token.
 *  - Instagram: `media_url` is a direct CDN URL from the webhook; fetch it
 *    directly (retry with the page token if the CDN requires auth).
 *
 * Returns null on any failure (missing connector/token, bad id, network) so the
 * caller can degrade gracefully ("couldn't read the image, please type your order")
 * — an unreadable image must never crash message processing.
 */
export interface InboundImage {
  base64: string;
  mime: string;
}

interface MediaRef {
  mediaId?: string | null;
  mediaUrl?: string | null;
  mediaMime?: string | null;
}

export async function fetchInboundImage(
  retailerId: string,
  platform: MessagePlatform,
  ref: MediaRef,
): Promise<InboundImage | null> {
  try {
    if (platform === MessagePlatform.WHATSAPP) {
      return await fetchWhatsappMedia(retailerId, ref);
    }
    if (platform === MessagePlatform.INSTAGRAM) {
      return await fetchInstagramMedia(retailerId, ref);
    }
    return null;
  } catch (err) {
    console.error(
      `[AGENT MEDIA] failed to download image for retailer ${retailerId} (${platform}):`,
      err,
    );
    return null;
  }
}

async function connectorToken(
  retailerId: string,
  platform: MessagePlatform,
): Promise<{ access_token?: string; page_id?: string } | null> {
  const connector = await prisma.channelConnector.findFirst({
    where: { retailer_id: retailerId, platform },
    select: { api_credentials: true },
  });
  if (!connector) return null;
  try {
    return JSON.parse(connector.api_credentials) as {
      access_token?: string;
      page_id?: string;
    };
  } catch {
    return null;
  }
}

async function fetchWhatsappMedia(
  retailerId: string,
  ref: MediaRef,
): Promise<InboundImage | null> {
  if (!ref.mediaId) return null;
  const creds = await connectorToken(retailerId, MessagePlatform.WHATSAPP);
  if (!creds?.access_token) {
    console.error("[AGENT MEDIA] WhatsApp connector missing access_token");
    return null;
  }
  const ver = env.WHATSAPP_GRAPH_API_VERSION;

  // 1) Resolve the media id to a (short-lived, token-gated) download URL.
  const metaRes = await fetch(`https://graph.facebook.com/${ver}/${ref.mediaId}`, {
    headers: { Authorization: `Bearer ${creds.access_token}` },
  });
  if (!metaRes.ok) {
    const t = await metaRes.text().catch(() => "");
    console.error(`[AGENT MEDIA] WhatsApp media lookup ${metaRes.status}: ${t.slice(0, 200)}`);
    return null;
  }
  const meta = (await metaRes.json()) as { url?: string; mime_type?: string };
  if (!meta.url) return null;

  // 2) Download the bytes (also token-gated on graph/lookaside).
  const binRes = await fetch(meta.url, {
    headers: { Authorization: `Bearer ${creds.access_token}` },
  });
  if (!binRes.ok) {
    console.error(`[AGENT MEDIA] WhatsApp media download ${binRes.status}`);
    return null;
  }
  const buf = Buffer.from(await binRes.arrayBuffer());
  const mime =
    meta.mime_type ??
    ref.mediaMime ??
    binRes.headers.get("content-type") ??
    "image/jpeg";
  return { base64: buf.toString("base64"), mime: mime.split(";")[0].trim() };
}

async function fetchInstagramMedia(
  retailerId: string,
  ref: MediaRef,
): Promise<InboundImage | null> {
  if (!ref.mediaUrl) return null;
  // IG webhook attachment URLs are usually directly fetchable; retry with the
  // page/IG token if the CDN rejects an anonymous request.
  let res = await fetch(ref.mediaUrl);
  if (!res.ok) {
    const creds = await connectorToken(retailerId, MessagePlatform.INSTAGRAM);
    if (creds?.access_token) {
      res = await fetch(ref.mediaUrl, {
        headers: { Authorization: `Bearer ${creds.access_token}` },
      });
    }
  }
  if (!res.ok) {
    console.error(`[AGENT MEDIA] Instagram media download ${res.status}`);
    return null;
  }
  const buf = Buffer.from(await res.arrayBuffer());
  const mime = (res.headers.get("content-type") ?? ref.mediaMime ?? "image/jpeg")
    .split(";")[0]
    .trim();
  return { base64: buf.toString("base64"), mime };
}
