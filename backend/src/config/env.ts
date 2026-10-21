import path from "node:path";
import { fileURLToPath } from "node:url";
import "dotenv/config";

function required(name: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Missing required environment variable: ${name}`);
  }
  return value;
}

const EMAIL_TRANSPORT = (process.env.EMAIL_TRANSPORT ?? "sendgrid") as
  | "sendgrid"
  | "console";

export const env = {
  NODE_ENV: process.env.NODE_ENV ?? "development",
  PORT: Number(process.env.PORT ?? 4000),
  DATABASE_URL: required("DATABASE_URL"),
  JWT_SECRET: required("JWT_SECRET"),
  JWT_EXPIRES_IN_SECONDS: Number(process.env.JWT_EXPIRES_IN_SECONDS ?? 3600),

  // Password-reset OTP settings.
  OTP_EXPIRY_MINUTES: Number(process.env.OTP_EXPIRY_MINUTES ?? 10),

  // Email delivery. Defaults to "sendgrid" (sends real mail). "console" is an
  // optional local-dev override that just logs the message instead of sending.
  EMAIL_TRANSPORT,
  // Only required when EMAIL_TRANSPORT === "sendgrid"; validated lazily in the mailer.
  SENDGRID_API_KEY: process.env.SENDGRID_API_KEY ?? "",
  SENDGRID_FROM_EMAIL: process.env.SENDGRID_FROM_EMAIL ?? "",

  // Meta webhook verification tokens (Module 5). Meta calls the webhook GET
  // endpoint with hub.verify_token during setup; it must equal these. Left as
  // "" (not required()) so earlier-module dev doesn't break if unset — the
  // verify handler rejects with 403 when the configured token is empty.
  // Instagram falls back to the WhatsApp token since one Meta app commonly
  // shares a single verify token across products.
  WHATSAPP_VERIFY_TOKEN: process.env.WHATSAPP_VERIFY_TOKEN ?? "",
  INSTAGRAM_VERIFY_TOKEN:
    process.env.INSTAGRAM_VERIFY_TOKEN ?? process.env.WHATSAPP_VERIFY_TOKEN ?? "",

  // Module 5 Phase B — AI Agent message processing.
  // Base URL of the Python AI microservice the agent calls for replies.
  AI_SERVICE_URL: process.env.AI_SERVICE_URL ?? "http://localhost:8000",
  // Inactivity window after which an ACTIVE AgentSession is considered stale and
  // a new one is opened for the next message (single-active-session rule). This is
  // now the FALLBACK default only — the effective value is the retailer's
  // configurable `Retailer.session_expiry_minutes` (read per-message via
  // getRetailerTimings); this applies when that row/field is somehow unset.
  SESSION_INACTIVITY_MINUTES: Number(process.env.SESSION_INACTIVITY_MINUTES ?? 30),
  // Fallback default for the retailer-configurable post-order cancellation window
  // (`Retailer.cancellation_window_hours`): how long after placing a CONFIRMED
  // order a customer may still cancel it via the agent (Module 5). 0 disables it.
  ORDER_CANCELLATION_WINDOW_HOURS: Number(
    process.env.ORDER_CANCELLATION_WINDOW_HOURS ?? 24,
  ),

  // Module 5 Phase C — tier-2 semantic match confidence bands (cosine similarity).
  // top-1 >= ACCEPT -> accept; CLARIFY..ACCEPT -> ask "did you mean X?"; below -> not found.
  // Starting values for paraphrase-multilingual-MiniLM; tune against the real catalog.
  MATCH_ACCEPT_THRESHOLD: Number(process.env.MATCH_ACCEPT_THRESHOLD ?? 0.55),
  MATCH_CLARIFY_THRESHOLD: Number(process.env.MATCH_CLARIFY_THRESHOLD ?? 0.4),

  // Module 1/5 — KB trigger matching (knowledge.findMatchingEntry). Fraction of a
  // trigger's significant words (typo-tolerant) that must appear in the message
  // for the deterministic KB short-circuit to fire before the LLM fallback.
  // 0.75 => all words for short triggers (<=3 significant), one may be missing for
  // longer phrases. Higher = stricter (closer to exact), lower = riskier false fires.
  KB_MATCH_THRESHOLD: Number(process.env.KB_MATCH_THRESHOLD ?? 0.75),

  // Module 5 Phase D — outbound send. "stub" (default) only logs; "live" calls the
  // real WhatsApp Graph API using the retailer's ChannelConnector credentials.
  // Kept at "stub" so tests/offline demos run without live Meta credentials
  // (mirrors AI_STUB_MODE on the ai-service).
  OUTBOUND_SEND_MODE: (process.env.OUTBOUND_SEND_MODE ?? "stub") as "stub" | "live",
  WHATSAPP_GRAPH_API_VERSION: process.env.WHATSAPP_GRAPH_API_VERSION ?? "v21.0",

  // Meta Graph API version used by the self-service channel-connect validation
  // calls (falls back to the WhatsApp version).
  META_GRAPH_API_VERSION:
    process.env.META_GRAPH_API_VERSION ??
    process.env.WHATSAPP_GRAPH_API_VERSION ??
    "v21.0",
  // Platform-level Meta app secrets — the FALLBACK for X-Hub-Signature-256 webhook
  // verification when a connector has no per-retailer app_secret stored (a retailer
  // using their own Meta app supplies their own secret at connect time). "" = no
  // fallback (fails closed if a connector also lacks one).
  FACEBOOK_APP_SECRET: process.env.FACEBOOK_APP_SECRET ?? "",
  INSTAGRAM_APP_SECRET: process.env.INSTAGRAM_APP_SECRET ?? "",
  // The Meta/Facebook APP ID is a PUBLIC identifier (unlike the secret above). The
  // mobile app needs it for the native Instagram Stories share intent
  // (source_application), and reads it from GET /config so it lives only here in
  // backend/.env — never hardcoded client-side. "" = not configured.
  FACEBOOK_APP_ID: process.env.FACEBOOK_APP_ID ?? "",
  // Inbound webhook X-Hub-Signature-256 verification. "enforce" (default) rejects
  // any delivery whose signature doesn't match with 401 — the correct posture once
  // real retailers onboard. "warn" logs a mismatch but still processes (a debug
  // escape hatch if an app secret is misconfigured mid-demo). "off" disables it.
  WEBHOOK_SIGNATURE_MODE: (process.env.WEBHOOK_SIGNATURE_MODE ?? "enforce") as
    | "enforce"
    | "warn"
    | "off",

  // Module 7 — AI Marketing Content Generator. Generated promotional images are
  // stored under a retailer-scoped subfolder of this directory (default
  // backend/uploads) and served statically at MARKETING_PUBLIC_PATH. Local-disk
  // storage is deliberate for FYP scope — cloud media storage (S3/Cloudinary) is
  // a drop-in behind marketing.storage.ts if this ever needs to scale.
  MARKETING_UPLOADS_DIR:
    process.env.MARKETING_UPLOADS_DIR ??
    path.resolve(fileURLToPath(import.meta.url), "../../../uploads"),
  MARKETING_PUBLIC_PATH: process.env.MARKETING_PUBLIC_PATH ?? "/uploads",

  // Cloudinary (Module 7 storage for product photos + marketing images). When all
  // three are set the storage layer uploads to Cloudinary; otherwise it falls back
  // to local disk (tests/offline). STORAGE_DRIVER can force "local"/"cloudinary";
  // "auto" (default) picks cloudinary when configured.
  CLOUDINARY_CLOUD_NAME: process.env.CLOUDINARY_CLOUD_NAME ?? "",
  CLOUDINARY_API_KEY: process.env.CLOUDINARY_API_KEY ?? "",
  CLOUDINARY_API_SECRET: process.env.CLOUDINARY_API_SECRET ?? "",
  STORAGE_DRIVER: (process.env.STORAGE_DRIVER ?? "auto") as
    | "auto"
    | "local"
    | "cloudinary",

  // Uploaded product-image constraints (Module 4 upload endpoint).
  MAX_IMAGE_UPLOAD_BYTES: Number(
    process.env.MAX_IMAGE_UPLOAD_BYTES ?? 5 * 1024 * 1024,
  ),

  // Module 8 — Bundling & Promotion Optimizer.
  // Fractional discount applied when pricing an AI-suggested bundle: the
  // suggested price is sum(member prices) * (1 - AI_BUNDLE_DISCOUNT). 0.10 = a
  // 10% "buy the combo" incentive. The retailer can override the price on review.
  AI_BUNDLE_DISCOUNT: Number(process.env.AI_BUNDLE_DISCOUNT ?? 0.1),
  // How far back (days) to pull confirmed orders when mining co-purchase
  // patterns. Default 180 — enough history for an SME shop without going stale.
  BUNDLE_LOOKBACK_DAYS: Number(process.env.BUNDLE_LOOKBACK_DAYS ?? 180),

  // Underperformer analysis (promotions). Trailing window over which sales
  // velocity is measured, and the discount band applied to slow movers.
  PROMOTION_LOOKBACK_DAYS: Number(process.env.PROMOTION_LOOKBACK_DAYS ?? 30),

  // Module 5 — "share catalog". At or below this combined item count (products +
  // bundles + applied promotions) the catalog is sent as a plain text message;
  // above it, a one-per-retailer PDF (overwritten in place) is generated + attached.
  CATALOG_TEXT_MAX_ITEMS: Number(process.env.CATALOG_TEXT_MAX_ITEMS ?? 20),

  // Module 9 — Demand Forecasting (ARIMA).
  // Bucketing granularity for the demand series and how many future periods to
  // forecast. Weekly smooths intermittent SME demand into a learnable trend and
  // matches how retailers reason about restocking ("units per week").
  FORECAST_GRANULARITY: (process.env.FORECAST_GRANULARITY ?? "weekly") as
    | "weekly"
    | "daily",
  FORECAST_HORIZON: Number(process.env.FORECAST_HORIZON ?? 4),
  // Domain rule (SRS/CLAUDE.md): need >= 10 historical sale records to train.
  FORECAST_MIN_RECORDS: Number(process.env.FORECAST_MIN_RECORDS ?? 10),
  // How far back (days) to pull confirmed sale history for the series.
  FORECAST_LOOKBACK_DAYS: Number(process.env.FORECAST_LOOKBACK_DAYS ?? 180),
  // Retrain triggers (staleness): a model is stale after this many days OR this
  // many new confirmed sale records since it was last trained.
  FORECAST_RETRAIN_DAYS: Number(process.env.FORECAST_RETRAIN_DAYS ?? 7),
  FORECAST_RETRAIN_SALES: Number(process.env.FORECAST_RETRAIN_SALES ?? 20),
  // Safety-stock buffer (fraction of horizon demand) folded into the reorder
  // target, and the lead time assumed when no vendor delivery data exists.
  FORECAST_SAFETY_STOCK_PCT: Number(process.env.FORECAST_SAFETY_STOCK_PCT ?? 0.2),
  FORECAST_DEFAULT_LEAD_DAYS: Number(process.env.FORECAST_DEFAULT_LEAD_DAYS ?? 7),
  // Module 9 — proactive forecast alert: raise a FORECAST_ALERT notification when
  // a product's forecast shows fewer than this many days of stock cover left
  // (near-term stock-out window). Checked lazily on the forecast read/refresh
  // path (no scheduler). Set to 0 to disable forecast alerts entirely.
  FORECAST_ALERT_WINDOW_DAYS: Number(process.env.FORECAST_ALERT_WINDOW_DAYS ?? 5),
};
