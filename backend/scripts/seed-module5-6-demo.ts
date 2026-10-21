/**
 * Seeds a self-contained DEMO retailer with rich Module 5/6 data so the mobile
 * app's Orders / Conversations / Analytics / Vendor-performance screens are all
 * populated. Idempotent: re-running wipes and recreates the demo retailer.
 *
 * Login for the app:  demo-m5m6@tijara.test  /  Demo1234
 *
 * Run from backend/:  npx tsx scripts/seed-module5-6-demo.ts
 * Remove later:       this script only touches the one demo retailer; re-run or
 *                     delete the user demo-m5m6@tijara.test to clean up.
 */
import { hashPassword } from "../src/lib/password.ts";
import { prisma } from "../src/lib/prisma.ts";
import { recalculateAllVendorScores } from "../src/modules/vendor/scoring.service.ts";

const EMAIL = "demo-m5m6@tijara.test";
const PASSWORD = "Demo1234";

async function wipeExisting() {
  const existing = await prisma.user.findUnique({
    where: { email: EMAIL },
    include: { retailer: true },
  });
  // Nothing to wipe if the demo user doesn't exist. If it exists but has no
  // retailer (an earlier run was interrupted after deleting the retailer but
  // before the user), fall through to the user-cleanup tail so the orphan is
  // removed and the re-seed's user.create doesn't hit the unique-email constraint.
  if (!existing) return;
  if (existing.retailer) {
  const r = existing.retailer.retailer_id;
  // Delete every retailer-owned child row before its FK parents, in dependency
  // order, so the wipe stays idempotent no matter which modules have since written
  // rows against this reused demo retailer (Module 3 vendor recommendations,
  // Module 8/9 promotions/forecasts, Module 7 marketing, etc. all FK back here —
  // deleting a vendor/product with those still present hits a foreign-key error).
  await prisma.orderItem.deleteMany({ where: { order: { retailer_id: r } } });
  await prisma.order.deleteMany({ where: { retailer_id: r } });
  await prisma.draftOrder.deleteMany({ where: { retailer_id: r } });
  await prisma.conversationLog.deleteMany({ where: { retailer_id: r } });
  await prisma.agentSession.deleteMany({ where: { retailer_id: r } });
  await prisma.messageEvent.deleteMany({ where: { retailer_id: r } });
  await prisma.customer.deleteMany({ where: { retailer_id: r } });
  // Module 7/8 marketing (content references its request; both nullable-scoped to
  // product OR bundle) and bundles.
  await prisma.marketingContent.deleteMany({ where: { retailer_id: r } });
  await prisma.marketingRequest.deleteMany({ where: { retailer_id: r } });
  await prisma.bundleItem.deleteMany({ where: { bundle: { retailer_id: r } } });
  await prisma.bundle.deleteMany({ where: { retailer_id: r } });
  // Module 9 forecasting (result references its model), Module 8 promotions,
  // Module 3 vendor recommendations — all FK to vendor and/or product.
  await prisma.forecastResult.deleteMany({ where: { retailer_id: r } });
  await prisma.forecastModel.deleteMany({ where: { retailer_id: r } });
  await prisma.restockingRecommendation.deleteMany({ where: { retailer_id: r } });
  await prisma.vendorRecommendation.deleteMany({ where: { retailer_id: r } });
  await prisma.promotionSuggestion.deleteMany({ where: { retailer_id: r } });
  await prisma.productPerformance.deleteMany({ where: { retailer_id: r } });
  await prisma.notification.deleteMany({ where: { retailer_id: r } });
  // Vendors and their dependents.
  await prisma.vendorAnalytics.deleteMany({ where: { retailer_id: r } });
  await prisma.vendorProduct.deleteMany({ where: { vendor: { retailer_id: r } } });
  await prisma.vendor.deleteMany({ where: { retailer_id: r } });
  // Products and their dependents.
  await prisma.stockLedger.deleteMany({ where: { retailer_id: r } });
  await prisma.productKeywordMapping.deleteMany({ where: { retailer_id: r } });
  await prisma.productVectorIndex.deleteMany({ where: { retailer_id: r } });
  await prisma.product.deleteMany({ where: { retailer_id: r } });
  // Remaining retailer-scoped rows.
  await prisma.salesAnalytics.deleteMany({ where: { retailer_id: r } });
  await prisma.aiAgentConfig.deleteMany({ where: { retailer_id: r } });
  await prisma.channelConnector.deleteMany({ where: { retailer_id: r } });
  await prisma.retailerProfile.deleteMany({ where: { retailer_id: r } });
  await prisma.vendorEvaluationConfig.deleteMany({ where: { retailer_id: r } });
  await prisma.retailer.delete({ where: { retailer_id: r } });
  }
  // User-scoped rows (AuthSession / OtpVerification) FK to the user, so they must
  // go before user.delete — a demo login leaves an AuthSession that would
  // otherwise block the delete. Runs whether or not a retailer was present.
  await prisma.authSession.deleteMany({ where: { user_id: existing.user_id } });
  await prisma.otpVerification.deleteMany({ where: { user_id: existing.user_id } });
  await prisma.user.delete({ where: { user_id: existing.user_id } });
}

const daysAgo = (n: number) => new Date(Date.now() - n * 86400_000);

async function main() {
  await wipeExisting();

  const user = await prisma.user.create({
    data: {
      email: EMAIL,
      password_hash: await hashPassword(PASSWORD),
      full_name: "Demo Retailer",
      role: "RETAILER",
      retailer: {
        create: {
          account_status: "APPROVED",
          approved_at: new Date(),
          profile: {
            create: {
              business_name: "Demo Kiryana Store",
              business_type: "Grocery",
              operating_hours: "9am - 9pm",
              city: "Lahore",
              phone_number: "+92 300 1234567",
            },
          },
        },
      },
    },
    include: { retailer: true },
  });
  const R = user.retailer!.retailer_id;
  const stamp = Date.now();

  // --- Products ---
  const mk = (name: string, price: number, stock: number, thr = 5) =>
    prisma.product.create({
      data: {
        retailer_id: R,
        product_name: name,
        category: "grocery",
        description: `${name}`,
        sku: `DEMO-${name.replace(/\s+/g, "")}-${stamp}`,
        price,
        stock_quantity: stock,
        low_stock_threshold: thr,
      },
    });
  const sugar = await mk("Sugar", 250, 100);
  const oil = await mk("Sunflower Oil", 600, 4); // low stock
  const rice = await mk("Basmati Rice", 400, 0); // out of stock
  const milk = await mk("Milk", 200, 8);

  // --- Vendors + offers, then real composite scores ---
  const mkVendor = (name: string) =>
    prisma.vendor.create({
      data: {
        retailer_id: R,
        vendor_name: name,
        contact_email: `${name.replace(/\s+/g, "").toLowerCase()}@vendor.test`,
        contact_phone: "+92 301 0000000",
        product_categories: "grocery",
        composite_score: 0,
      },
    });
  const vA = await mkVendor("Al-Karam Traders");
  const vB = await mkVendor("City Wholesale");
  const vC = await mkVendor("Punjab Supplies");
  const vp = (vId: string, pId: string, price: number, quality: number, days: number) =>
    prisma.vendorProduct.create({
      data: { vendor_id: vId, product_id: pId, unit_price: price, quality_rating: quality, delivery_days: days },
    });
  await vp(vA.vendor_id, sugar.product_id, 230, 4.6, 2);
  await vp(vA.vendor_id, oil.product_id, 560, 4.4, 3);
  await vp(vB.vendor_id, sugar.product_id, 245, 3.8, 4);
  await vp(vC.vendor_id, milk.product_id, 190, 3.0, 6);
  await recalculateAllVendorScores(R); // sets composite_score peer-relative

  // --- Customers ---
  const custA = await prisma.customer.create({
    data: { retailer_id: R, platform_identifier: "923001112233", platform: "WHATSAPP", display_name: "Ahmed (WhatsApp)" },
  });
  const custB = await prisma.customer.create({
    data: { retailer_id: R, platform_identifier: "insta_zoya", platform: "INSTAGRAM", display_name: "Zoya (Instagram)" },
  });

  // --- Conversation 1 (COMPLETED, ended in a confirmed order) ---
  const sess1 = await prisma.agentSession.create({
    data: { retailer_id: R, customer_id: custA.customer_id, session_status: "COMPLETED", context_prompt: "Demo Kiryana Store", started_at: daysAgo(0), last_activity_at: daysAgo(0), expires_at: new Date(), completed_at: daysAgo(0) },
  });
  await prisma.conversationLog.createMany({
    data: [
      { session_id: sess1.session_id, retailer_id: R, sender_type: "CUSTOMER", message_content: "salam, 2 kg cheeni aur 1 oil chahiye", intent_classified: "ORDER" },
      { session_id: sess1.session_id, retailer_id: R, sender_type: "AGENT", message_content: "Your order:\n• 2 × Sugar @ Rs. 250 = Rs. 500\n• 1 × Sunflower Oil @ Rs. 600 = Rs. 600\nTotal: Rs. 1100\n\nReply YES to confirm.", source: "AI_AGENT" },
      { session_id: sess1.session_id, retailer_id: R, sender_type: "CUSTOMER", message_content: "haan theek hai", intent_classified: "CONFIRM" },
      { session_id: sess1.session_id, retailer_id: R, sender_type: "AGENT", message_content: "Order confirmed! ✅ Total: Rs. 1100. Thank you!", source: "AI_AGENT" },
    ],
  });

  // --- Conversation 2 (ACTIVE, awaiting confirmation → pending draft) ---
  const sess2 = await prisma.agentSession.create({
    data: { retailer_id: R, customer_id: custB.customer_id, session_status: "ACTIVE", context_prompt: "Demo Kiryana Store", last_activity_at: new Date(), expires_at: new Date(Date.now() + 1800_000) },
  });
  await prisma.conversationLog.createMany({
    data: [
      { session_id: sess2.session_id, retailer_id: R, sender_type: "CUSTOMER", message_content: "1 sugar and 2 milk please", intent_classified: "ORDER" },
      { session_id: sess2.session_id, retailer_id: R, sender_type: "AGENT", message_content: "Your order:\n• 1 × Sugar @ Rs. 250 = Rs. 250\n• 2 × Milk @ Rs. 200 = Rs. 400\nTotal: Rs. 650\n\nReply YES to confirm.", source: "AI_AGENT" },
    ],
  });
  await prisma.draftOrder.create({
    data: {
      retailer_id: R, customer_id: custB.customer_id, session_id: sess2.session_id, draft_status: "PENDING",
      draft_content: { items: [
        { product_id: sugar.product_id, product_name: "Sugar", quantity: 1, unit_price: "250", line_total: "250" },
        { product_id: milk.product_id, product_name: "Milk", quantity: 2, unit_price: "200", line_total: "400" },
      ], total: "650" },
      expires_at: new Date(Date.now() + 1800_000),
    },
  });

  // --- Confirmed orders across several days (drives KPIs + trend chart) ---
  async function confirmedOrder(when: Date, items: { p: { product_id: string }; name: string; qty: number; unit: number }[]) {
    const total = items.reduce((s, i) => s + i.qty * i.unit, 0);
    const cd = await prisma.draftOrder.create({
      data: { retailer_id: R, customer_id: custA.customer_id, session_id: sess1.session_id, draft_status: "CONFIRMED", draft_content: {}, expires_at: when },
    });
    await prisma.order.create({
      data: {
        retailer_id: R, customer_id: custA.customer_id, session_id: sess1.session_id, draft_id: cd.draft_id,
        order_status: "CONFIRMED", origin_channel: "WHATSAPP", total_amount: total, created_at: when,
        order_items: { create: items.map((i) => ({ product_id: i.p.product_id, quantity: i.qty, unit_price: i.unit, line_total: i.qty * i.unit })) },
      },
    });
  }
  await confirmedOrder(daysAgo(0), [{ p: sugar, name: "Sugar", qty: 2, unit: 250 }, { p: oil, name: "Oil", qty: 1, unit: 600 }]); // 1100
  await confirmedOrder(daysAgo(1), [{ p: sugar, name: "Sugar", qty: 3, unit: 250 }]); // 750
  await confirmedOrder(daysAgo(3), [{ p: milk, name: "Milk", qty: 1, unit: 200 }, { p: sugar, name: "Sugar", qty: 2, unit: 250 }]); // 700
  await confirmedOrder(daysAgo(5), [{ p: oil, name: "Oil", qty: 1, unit: 600 }]); // 600

  console.log("Seeded demo retailer:");
  console.log(`  login: ${EMAIL} / ${PASSWORD}`);
  console.log(`  retailer_id: ${R}`);
  console.log("  products: 4 (1 low-stock, 1 out-of-stock) | vendors: 3 (scored)");
  console.log("  conversations: 2 (1 completed, 1 active) | pending drafts: 1");
  console.log("  confirmed orders: 4 across 6 days | revenue: Rs. 3150");
  process.exit(0);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
