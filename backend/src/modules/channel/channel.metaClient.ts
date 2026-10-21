import { env } from "../../config/env.ts";
import { AppError } from "../../utils/AppError.ts";

/**
 * Module 5 (self-service channels) — lightweight Meta Graph API validation of a
 * retailer's submitted credentials BEFORE we persist a ChannelConnector. We never
 * save unverified credentials: a failed call maps to a specific, retailer-readable
 * AppError(400) ("Invalid access token" vs "Phone number ID not found"), and a
 * network/Meta-outage maps to AppError(502).
 */

const GRAPH = "https://graph.facebook.com";

interface MetaErrorBody {
  error?: { message?: string; type?: string; code?: number; error_subcode?: number };
}

/** Map a Meta error payload to a specific, non-developer-friendly message. */
function messageForMetaError(status: number, body: MetaErrorBody, kind: "WHATSAPP" | "INSTAGRAM"): string {
  const err = body.error ?? {};
  const idLabel =
    kind === "WHATSAPP"
      ? "Phone number ID"
      : "Instagram business account ID";

  // Invalid / expired / wrong-scope token.
  if (err.code === 190 || err.type === "OAuthException") {
    return "Invalid or expired access token. Generate a fresh token in your Meta app and try again.";
  }
  // Object doesn't exist or the token can't see it.
  if (err.code === 100 || err.code === 803 || status === 404) {
    return `${idLabel} not found, or this access token can't access it. Double-check the ${idLabel}.`;
  }
  // Rate limiting.
  if ([4, 17, 32, 613].includes(err.code ?? -1)) {
    return "Meta is rate-limiting requests right now. Please wait a minute and try again.";
  }
  return `Meta rejected the credentials${err.message ? `: ${err.message}` : "."}`;
}

async function metaGet(
  path: string,
  params: Record<string, string>,
  headers: Record<string, string>,
  kind: "WHATSAPP" | "INSTAGRAM",
): Promise<Record<string, unknown>> {
  const url = `${GRAPH}/${env.META_GRAPH_API_VERSION}/${path}?${new URLSearchParams(params).toString()}`;
  let res: Response;
  try {
    res = await fetch(url, { method: "GET", headers });
  } catch (e) {
    throw new AppError(
      `Couldn't reach Meta to validate the credentials: ${(e as Error).message}`,
      502,
    );
  }
  const body = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (!res.ok) {
    throw new AppError(messageForMetaError(res.status, body as MetaErrorBody, kind), 400);
  }
  return body;
}

export interface WhatsappMeta {
  display_phone_number?: string;
  verified_name?: string;
}

/** Validate a WhatsApp phone_number_id + token by fetching the number's display info. */
export async function validateWhatsapp(
  phoneNumberId: string,
  accessToken: string,
): Promise<WhatsappMeta> {
  const body = await metaGet(
    phoneNumberId,
    { fields: "display_phone_number,verified_name" },
    { Authorization: `Bearer ${accessToken}` },
    "WHATSAPP",
  );
  return {
    display_phone_number: body.display_phone_number as string | undefined,
    verified_name: body.verified_name as string | undefined,
  };
}

export interface InstagramMeta {
  username?: string;
  name?: string;
}

/** Validate an IG business account id + token by fetching its basic profile. */
export async function validateInstagram(
  igBusinessAccountId: string,
  accessToken: string,
): Promise<InstagramMeta> {
  const body = await metaGet(
    igBusinessAccountId,
    { fields: "username,name", access_token: accessToken },
    {},
    "INSTAGRAM",
  );
  return {
    username: body.username as string | undefined,
    name: body.name as string | undefined,
  };
}
