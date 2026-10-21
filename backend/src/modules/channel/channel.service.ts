import { MessagePlatform } from "../../../generated/prisma/enums.ts";
import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";
import { validateInstagram, validateWhatsapp } from "./channel.metaClient.ts";
import type { ConnectChannelInput } from "./channel.validators.ts";

/**
 * Module 5 (self-service channels) — retailer-driven channel connection,
 * replacing the developer-run create-channel-connector.ts seeding.
 *
 * A retailer submits their own Meta credentials; we VALIDATE them against Meta's
 * Graph API before persisting (never save unverified creds), then create/update
 * the one ChannelConnector for (retailer_id, platform). The business identifier
 * is lifted into the indexed `external_id` column (unique per platform) so
 * inbound webhooks resolve the tenant with one indexed lookup and no two
 * retailers can claim the same number/account.
 *
 * Secrets (access_token, app_secret) live in api_credentials and are NEVER
 * returned by any endpoint.
 */

// Fields safe to return to the client — no tokens/secrets.
const publicSelect = {
  connector_id: true,
  platform: true,
  external_id: true,
  is_connected: true,
  last_connected_at: true,
} as const;

function externalIdOf(input: ConnectChannelInput): string {
  return input.platform === "WHATSAPP"
    ? input.phone_number_id
    : input.instagram_business_account_id;
}

/** Serialize the platform-specific credentials to the api_credentials JSON blob. */
function buildCredentials(
  input: ConnectChannelInput,
  meta: Record<string, unknown>,
): string {
  const base: Record<string, unknown> = {
    access_token: input.access_token,
    verify_token: input.verify_token,
    ...(input.app_secret ? { app_secret: input.app_secret } : {}),
    meta, // display_phone_number/verified_name or username/name (for reference)
  };
  if (input.platform === "WHATSAPP") {
    base.phone_number_id = input.phone_number_id;
    if (input.business_account_id) base.business_account_id = input.business_account_id;
  } else {
    base.instagram_business_account_id = input.instagram_business_account_id;
    if (input.page_id) base.page_id = input.page_id;
  }
  return JSON.stringify(base);
}

export async function connectChannel(
  retailerId: string,
  input: ConnectChannelInput,
) {
  // 1. Validate the submitted credentials against Meta (throws AppError(400) with
  //    a specific message on rejection; AppError(502) if Meta is unreachable).
  const meta =
    input.platform === "WHATSAPP"
      ? await validateWhatsapp(input.phone_number_id, input.access_token)
      : await validateInstagram(
          input.instagram_business_account_id,
          input.access_token,
        );

  const platform = input.platform as MessagePlatform;
  const externalId = externalIdOf(input);

  // 2. Uniqueness: another retailer must not already own this number/account.
  const conflict = await prisma.channelConnector.findFirst({
    where: { platform, external_id: externalId, NOT: { retailer_id: retailerId } },
    select: { connector_id: true },
  });
  if (conflict) {
    throw new AppError(
      `This ${input.platform === "WHATSAPP" ? "WhatsApp number" : "Instagram account"} is already connected to another Tijara account.`,
      409,
    );
  }

  const credentials = buildCredentials(input, meta as Record<string, unknown>);

  // 3. One connector per (retailer, platform) — update if it exists, else create.
  const existing = await prisma.channelConnector.findFirst({
    where: { retailer_id: retailerId, platform },
    select: { connector_id: true },
  });

  const data = {
    retailer_id: retailerId,
    platform,
    external_id: externalId,
    api_credentials: credentials,
    is_connected: true,
    last_connected_at: new Date(),
  };

  try {
    const connector = existing
      ? await prisma.channelConnector.update({
          where: { connector_id: existing.connector_id },
          data,
          select: publicSelect,
        })
      : await prisma.channelConnector.create({ data, select: publicSelect });
    return { connector, meta };
  } catch (e) {
    // Backstop for the (platform, external_id) unique constraint.
    if (
      typeof e === "object" &&
      e !== null &&
      "code" in e &&
      (e as { code?: string }).code === "P2002"
    ) {
      throw new AppError(
        `This ${input.platform === "WHATSAPP" ? "WhatsApp number" : "Instagram account"} is already connected to another Tijara account.`,
        409,
      );
    }
    throw e;
  }
}

export async function listChannels(retailerId: string) {
  const channels = await prisma.channelConnector.findMany({
    where: { retailer_id: retailerId },
    select: publicSelect,
    orderBy: { platform: "asc" },
  });
  return { channels };
}

export async function disconnectChannel(retailerId: string, connectorId: string) {
  const existing = await prisma.channelConnector.findFirst({
    where: { connector_id: connectorId, retailer_id: retailerId },
    select: { connector_id: true },
  });
  if (!existing) {
    throw new AppError("Channel connection not found", 404);
  }
  await prisma.channelConnector.delete({ where: { connector_id: connectorId } });
  return { connector_id: connectorId };
}
