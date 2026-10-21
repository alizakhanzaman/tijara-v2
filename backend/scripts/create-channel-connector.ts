/**
 * One-off CLI tool to bind a retailer to a messaging channel (Module 5).
 *
 * SUPERSEDED by the retailer-facing self-service flow — `POST /retailer/channels`
 * (modules/channel/) + the mobile "Connect Channels" screen — which validates the
 * credentials against Meta before saving and sets the indexed `external_id`. This
 * script is kept only as a developer/testing convenience for seeding a connector
 * straight from .env without going through the app; it does NOT validate against
 * Meta. Prefer the API for anything real.
 *
 * The webhook handlers attribute an inbound message to a retailer by matching
 * the payload's business identifier (WhatsApp phone_number_id / Instagram
 * business account id) against a ChannelConnector. This script provisions that
 * connector, pulling the identifiers + access token from the backend .env, so
 * webhook deliveries have a tenant to land on during ngrok testing.
 *
 * Usage:
 *   npx tsx scripts/create-channel-connector.ts --platform whatsapp  --retailer-id <id>
 *   npx tsx scripts/create-channel-connector.ts --platform instagram --email <retailer-email>
 *
 * Identifiers come from these .env vars:
 *   whatsapp  -> WHATSAPP_PHONE_NUMBER_ID, WHATSAPP_BUSINESS_ACCOUNT_ID, WHATSAPP_ACCESS_TOKEN
 *   instagram -> INSTAGRAM_BUSINESS_ACCOUNT_ID, INSTAGRAM_ACCESS_TOKEN
 */
import { MessagePlatform } from "../generated/prisma/enums.ts";
import { prisma } from "../src/lib/prisma.ts";

function parseArgs(argv: string[]): Record<string, string> {
  const out: Record<string, string> = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg?.startsWith("--")) {
      const key = arg.slice(2);
      const value = argv[i + 1];
      if (value === undefined || value.startsWith("--")) {
        throw new Error(`Missing value for --${key}`);
      }
      out[key] = value;
      i++;
    }
  }
  return out;
}

function requireEnv(name: string): string {
  const value = process.env[name];
  if (!value) {
    console.error(`Missing required env var: ${name} (set it in backend/.env)`);
    process.exit(1);
  }
  return value;
}

async function resolveRetailerId(args: Record<string, string>): Promise<string> {
  if (args["retailer-id"]) {
    const retailer = await prisma.retailer.findUnique({
      where: { retailer_id: args["retailer-id"] },
    });
    if (!retailer) {
      console.error(`No retailer with retailer_id ${args["retailer-id"]}`);
      process.exit(1);
    }
    return retailer.retailer_id;
  }

  if (args.email) {
    const user = await prisma.user.findUnique({
      where: { email: args.email },
      include: { retailer: true },
    });
    if (!user?.retailer) {
      console.error(`No retailer account for email ${args.email}`);
      process.exit(1);
    }
    return user.retailer.retailer_id;
  }

  console.error("Provide --retailer-id <id> or --email <retailer-email>");
  process.exit(1);
}

function buildCredentials(platform: MessagePlatform): {
  identifier: string;
  credentials: Record<string, string>;
} {
  if (platform === MessagePlatform.WHATSAPP) {
    const phoneNumberId = requireEnv("WHATSAPP_PHONE_NUMBER_ID");
    return {
      identifier: phoneNumberId,
      credentials: {
        phone_number_id: phoneNumberId,
        business_account_id: requireEnv("WHATSAPP_BUSINESS_ACCOUNT_ID"),
        access_token: requireEnv("WHATSAPP_ACCESS_TOKEN"),
      },
    };
  }
  const igAccountId = requireEnv("INSTAGRAM_BUSINESS_ACCOUNT_ID");
  return {
    identifier: igAccountId,
    credentials: {
      instagram_business_account_id: igAccountId,
      access_token: requireEnv("INSTAGRAM_ACCESS_TOKEN"),
    },
  };
}

async function main() {
  const args = parseArgs(process.argv.slice(2));

  const platformArg = (args.platform ?? "").toLowerCase();
  if (platformArg !== "whatsapp" && platformArg !== "instagram") {
    console.error("Provide --platform whatsapp|instagram");
    process.exit(1);
  }
  const platform =
    platformArg === "whatsapp"
      ? MessagePlatform.WHATSAPP
      : MessagePlatform.INSTAGRAM;

  const retailerId = await resolveRetailerId(args);
  const { identifier, credentials } = buildCredentials(platform);

  // One connector per (retailer, platform): reuse the existing row if present
  // so re-running refreshes credentials instead of creating duplicates.
  const existing = await prisma.channelConnector.findFirst({
    where: { retailer_id: retailerId, platform },
  });

  const connector = existing
    ? await prisma.channelConnector.update({
        where: { connector_id: existing.connector_id },
        data: {
          api_credentials: JSON.stringify(credentials),
          is_connected: true,
          last_connected_at: new Date(),
        },
      })
    : await prisma.channelConnector.create({
        data: {
          retailer_id: retailerId,
          platform,
          api_credentials: JSON.stringify(credentials),
          is_connected: true,
          last_connected_at: new Date(),
        },
      });

  console.log(`${existing ? "Updated" : "Created"} ChannelConnector:`);
  console.log(`  connector_id: ${connector.connector_id}`);
  console.log(`  retailer_id:  ${connector.retailer_id}`);
  console.log(`  platform:     ${connector.platform}`);
  console.log(`  identifier:   ${identifier}`);
  console.log();
  console.log(
    "Inbound webhooks whose business identifier matches this will now persist",
  );
  console.log("MessageEvent rows for this retailer.");

  process.exit(0);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
