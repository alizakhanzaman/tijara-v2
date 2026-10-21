/**
 * Module 1 (FE-6 — Admin activity monitoring) smoke test.
 *
 * Fully OFFLINE (no ai-service): seeds retailers across every account_status,
 * some with recent/old last_login_at, plus products/vendors/orders/sessions/
 * message events, then drives admin.service.getPlatformStats directly and asserts
 * the platform-wide aggregates. Because stats are cross-retailer (admin is not a
 * tenant), assertions use >= against a known-seeded delta rather than exact totals
 * (the shared dev DB may hold other rows).
 *
 * Run from backend/:  npx tsx scripts/test-module1-stats.ts
 */
async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const admin = await import("../src/modules/admin/admin.service.ts");

  const stamp = Date.now();
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };

  const createdUserIds: string[] = [];
  const createdRetailerIds: string[] = [];

  async function seedRetailer(
    tag: string,
    status: "PENDING" | "APPROVED" | "REJECTED" | "SUSPENDED",
    lastLoginDaysAgo: number | null,
  ) {
    const lastLogin =
      lastLoginDaysAgo === null
        ? null
        : new Date(Date.now() - lastLoginDaysAgo * 24 * 60 * 60 * 1000);
    const u = await prisma.user.create({
      data: {
        email: `m1stats-${tag}-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: `M1 ${tag}`,
        role: "RETAILER",
        retailer: {
          create: { account_status: status, last_login_at: lastLogin },
        },
      },
      include: { retailer: true },
    });
    createdUserIds.push(u.user_id);
    createdRetailerIds.push(u.retailer!.retailer_id);
    return u.retailer!.retailer_id;
  }

  try {
    // Baseline before seeding, so we can assert exact deltas on a shared DB.
    const before = await admin.getPlatformStats(30);

    // 6 retailers: 2 APPROVED+recent (active), 1 APPROVED+stale (inactive),
    // 1 PENDING, 1 REJECTED, 1 SUSPENDED.
    const rActive1 = await seedRetailer("active1", "APPROVED", 2);
    await seedRetailer("active2", "APPROVED", 20);
    await seedRetailer("stale", "APPROVED", 90); // logged in, but outside 30d window
    await seedRetailer("pending", "PENDING", null);
    await seedRetailer("rejected", "REJECTED", null);
    await seedRetailer("suspended", "SUSPENDED", 1);

    // Catalog + AI activity for one retailer.
    const product = await prisma.product.create({
      data: {
        retailer_id: rActive1,
        product_name: "Stats Rice",
        category: "grocery",
        description: "d",
        sku: `M1STATS-${stamp}`,
        price: 100,
        stock_quantity: 50,
        low_stock_threshold: 5,
      },
    });
    await prisma.vendor.create({
      data: {
        retailer_id: rActive1,
        vendor_name: "Stats Vendor",
        contact_email: "v@x.com",
        contact_phone: "0300",
        product_categories: "grocery",
        composite_score: 0,
      },
    });
    const customer = await prisma.customer.create({
      data: {
        retailer_id: rActive1,
        platform_identifier: `m1stats-${stamp}`,
        platform: "WHATSAPP",
        display_name: "cust",
      },
    });
    const session = await prisma.agentSession.create({
      data: {
        retailer_id: rActive1,
        customer_id: customer.customer_id,
        session_status: "COMPLETED",
        context_prompt: "t",
        expires_at: new Date(),
      },
    });
    await prisma.messageEvent.create({
      data: {
        retailer_id: rActive1,
        platform_identifier: `m1stats-${stamp}`,
        platform: "WHATSAPP",
        raw_content: "hi",
      },
    });
    // One CONFIRMED order (created just now → inside the active window).
    const draft = await prisma.draftOrder.create({
      data: {
        retailer_id: rActive1,
        customer_id: customer.customer_id,
        session_id: session.session_id,
        draft_status: "CONFIRMED",
        draft_content: {},
        expires_at: new Date(),
      },
    });
    await prisma.order.create({
      data: {
        retailer_id: rActive1,
        customer_id: customer.customer_id,
        session_id: session.session_id,
        draft_id: draft.draft_id,
        order_status: "CONFIRMED",
        origin_channel: "WHATSAPP",
        total_amount: 100,
        order_items: {
          create: { product_id: product.product_id, quantity: 1, unit_price: 100, line_total: 100 },
        },
      },
    });

    const after = await admin.getPlatformStats(30);

    // [A] Retailer totals + per-status deltas.
    check("total retailers +6", after.retailers.total - before.retailers.total === 6);
    check(
      "PENDING +1",
      after.retailers.by_status.PENDING - before.retailers.by_status.PENDING === 1,
    );
    check(
      "APPROVED +3",
      after.retailers.by_status.APPROVED - before.retailers.by_status.APPROVED === 3,
    );
    check(
      "REJECTED +1",
      after.retailers.by_status.REJECTED - before.retailers.by_status.REJECTED === 1,
    );
    check(
      "SUSPENDED +1",
      after.retailers.by_status.SUSPENDED - before.retailers.by_status.SUSPENDED === 1,
    );

    // [B] Active = APPROVED + login within window. Two of the three APPROVED are
    // recent; the 90-day-stale one and the SUSPENDED-recent one must NOT count.
    check("active retailers +2 (APPROVED & recent only)", after.retailers.active - before.retailers.active === 2);
    check("active_days echoed", after.retailers.active_days === 30);

    // [C] Catalog + orders + AI activity deltas.
    check("active products +1", after.catalog.active_products - before.catalog.active_products === 1);
    check("active vendors +1", after.catalog.active_vendors - before.catalog.active_vendors === 1);
    check("total orders +1", after.orders.total - before.orders.total === 1);
    check("confirmed orders +1", after.orders.confirmed - before.orders.confirmed === 1);
    check("orders in window +1", after.orders.in_active_window - before.orders.in_active_window === 1);
    check("agent sessions +1", after.ai_activity.agent_sessions - before.ai_activity.agent_sessions === 1);
    check("messages received +1", after.ai_activity.messages_received - before.ai_activity.messages_received === 1);

    // [D] Window tunable: a 1-day window excludes the 2-day and 20-day logins.
    const narrow = await admin.getPlatformStats(1);
    check("active_days=1 echoed", narrow.retailers.active_days === 1);
    check(
      "narrow window excludes the +2 recent (both older than 1 day)",
      narrow.retailers.active - before.retailers.active <= 0,
    );

    // [E] Shape is stable — every status key present even if 0.
    check(
      "by_status has all four keys",
      ["PENDING", "APPROVED", "REJECTED", "SUSPENDED"].every(
        (k) => typeof (after.retailers.by_status as Record<string, number>)[k] === "number",
      ),
    );
  } finally {
    // Teardown in FK-safe order.
    await prisma.orderItem.deleteMany({ where: { order: { retailer_id: { in: createdRetailerIds } } } });
    await prisma.order.deleteMany({ where: { retailer_id: { in: createdRetailerIds } } });
    await prisma.draftOrder.deleteMany({ where: { retailer_id: { in: createdRetailerIds } } });
    await prisma.messageEvent.deleteMany({ where: { retailer_id: { in: createdRetailerIds } } });
    await prisma.agentSession.deleteMany({ where: { retailer_id: { in: createdRetailerIds } } });
    await prisma.customer.deleteMany({ where: { retailer_id: { in: createdRetailerIds } } });
    await prisma.vendor.deleteMany({ where: { retailer_id: { in: createdRetailerIds } } });
    await prisma.product.deleteMany({ where: { retailer_id: { in: createdRetailerIds } } });
    await prisma.retailerProfile.deleteMany({ where: { retailer_id: { in: createdRetailerIds } } });
    await prisma.retailer.deleteMany({ where: { retailer_id: { in: createdRetailerIds } } });
    await prisma.user.deleteMany({ where: { user_id: { in: createdUserIds } } });
    await prisma.$disconnect();
  }

  console.log(`\n${failures === 0 ? "ALL PASS" : `${failures} FAILURE(S)`}`);
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
