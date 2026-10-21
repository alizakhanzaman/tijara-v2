import path from "node:path";
import { fileURLToPath } from "node:url";
import express from "express";
import { env } from "./config/env.ts";
import { errorHandler, notFoundHandler } from "./middleware/errorHandler.ts";
import adminRoutes from "./modules/admin/admin.routes.ts";
import analyticsRoutes from "./modules/analytics/analytics.routes.ts";
import authRoutes from "./modules/auth/auth.routes.ts";
import bundleRoutes from "./modules/bundle/bundle.routes.ts";
import channelRoutes from "./modules/channel/channel.routes.ts";
import conversationRoutes from "./modules/conversation/conversation.routes.ts";
import forecastingRoutes from "./modules/forecasting/forecasting.routes.ts";
import marketingRoutes from "./modules/marketing/marketing.routes.ts";
import promotionRoutes from "./modules/promotion/promotion.routes.ts";
import notificationRoutes from "./modules/notification/notification.routes.ts";
import orderRoutes from "./modules/order/order.routes.ts";
import productRoutes from "./modules/product/product.routes.ts";
import retailerRoutes from "./modules/retailer/retailer.routes.ts";
import shopRoutes from "./modules/shop/shop.routes.ts";
import evaluationConfigRoutes from "./modules/vendor/evaluationConfig.routes.ts";
import vendorRoutes from "./modules/vendor/vendor.routes.ts";
import vendorProductRoutes from "./modules/vendor/vendorProduct.routes.ts";
import webhookRoutes from "./modules/webhook/webhook.routes.ts";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
// Static admin console (top-level admin-dashboard/), served same-origin so it
// reuses /auth and /admin with no CORS. app.ts lives in backend/src.
const adminConsoleDir = path.resolve(__dirname, "../../admin-dashboard");

export function createApp() {
  const app = express();

  // `verify` stashes the raw request bytes on req.rawBody purely so the webhook
  // handler can verify Meta's X-Hub-Signature-256 over the EXACT payload (the HMAC
  // must run on the raw bytes, not the re-serialized JSON). Capture only — the raw
  // body is never logged, as it can contain customers' private message content.
  app.use(
    express.json({
      verify: (req, _res, buf) => {
        (req as express.Request).rawBody = buf.toString("utf8");
      },
    }),
  );

  app.get("/health", (_req, res) => {
    res.status(200).json({ status: "ok" });
  });

  // Public, non-secret client config (single source of truth = backend/.env).
  // facebook_app_id is a PUBLIC identifier the mobile app uses for the native
  // Instagram Stories share intent; the App SECRET is never exposed. null when
  // unconfigured (the app then falls back to the generic OS share sheet).
  app.get("/config", (_req, res) => {
    res.status(200).json({ facebook_app_id: env.FACEBOOK_APP_ID || null });
  });

  app.use("/console", express.static(adminConsoleDir));
  // Module 7 — generated marketing images (retailer-scoped subfolders live under
  // this dir). Static, read-only; the write/delete side is the marketing module.
  app.use(env.MARKETING_PUBLIC_PATH, express.static(env.MARKETING_UPLOADS_DIR));

  app.use("/auth", authRoutes);
  app.use("/admin", adminRoutes);
  // More specific prefix mounted before "/retailer" so it isn't shadowed.
  app.use("/retailer/channels", channelRoutes);
  app.use("/retailer", retailerRoutes);
  app.use("/shop", shopRoutes);
  app.use("/vendors", vendorRoutes);
  app.use("/vendor-products", vendorProductRoutes);
  app.use("/vendor-evaluation-config", evaluationConfigRoutes);
  app.use("/products", productRoutes);
  app.use("/notifications", notificationRoutes);
  app.use("/analytics", analyticsRoutes);
  app.use("/marketing", marketingRoutes);
  app.use("/bundles", bundleRoutes);
  app.use("/promotions", promotionRoutes);
  app.use("/forecasting", forecastingRoutes);
  app.use("/orders", orderRoutes);
  app.use("/conversations", conversationRoutes);
  // Meta calls these directly — no auth middleware (see webhook.routes.ts).
  app.use("/webhooks", webhookRoutes);

  app.use(notFoundHandler);
  app.use(errorHandler);

  return app;
}
