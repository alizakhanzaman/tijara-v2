/**
 * Module 6 (Business Analytics) smoke test — pure DB aggregation, fully offline
 * (no ai-service). Drives analytics.service.ts directly against seeded data.
 *
 * Covers: [A] KPIs count CONFIRMED orders only, [B] date-range filtering,
 * [C] sales-trend same-day bucketing, [D] vendor performance (persisted scores +
 * raw breakdown, inactive excluded, sorted desc), [E] retailer isolation.
 *
 * Run from backend/:  npx tsx scripts/test-module6.ts
 */
async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const { getKpis, getSalesTrend, getVendorPerformance } = await import(
    "../src/modules/analytics/analytics.service.ts"
  );

  const stamp = Date.now();
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };

  const retailers: { id: string; userId: string }[] = [];
  async function seedRetailer(tag: string) {
    const u = await prisma.user.create({
      data: {
        email: `m6-${tag}-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: `M6 ${tag}`,
        role: "RETAILER",
        retailer: { create: { account_status: "APPROVED" } },
      },
      include: { retailer: true },
    });
    retailers.push({ id: u.retailer!.retailer_id, userId: u.user_id });
    return u.retailer!.retailer_id;
  }
  const mkProduct = (retailerId: string, name: string, price: number) =>
    prisma.product.create({
      data: {
        retailer_id: retailerId,
        product_name: name,
        category: "grocery",
        description: `${name} desc`,
        sku: `M6-${name}-${retailerId.slice(0, 6)}-${stamp}`,
        price,
        stock_quantity: 100,
        low_stock_threshold: 5,
      },
    });

  // Each Order needs a Customer + Session + DraftOrder (FK chain from Phase D).
  async function makeContext(retailerId: string, ident: string) {
    const customer = await prisma.customer.create({
      data: { retailer_id: retailerId, platform_identifier: ident, platform: "WHATSAPP", display_name: ident },
    });
    const session = await prisma.agentSession.create({
      data: { retailer_id: retailerId, customer_id: customer.customer_id, session_status: "COMPLETED", context_prompt: "t", expires_at: new Date() },
    });
    return { customer, session };
  }
  async function seedOrder(
    retailerId: string,
    ctx: { customer: { customer_id: string }; session: { session_id: string } },
    opts: { status: "CONFIRMED" | "CANCELLED" | "PENDING"; total: number; createdAt: Date; items: { pid: string; qty: number; unit: number; line: number }[] },
  ) {
    const draft = await prisma.draftOrder.create({
      data: { retailer_id: retailerId, customer_id: ctx.customer.customer_id, session_id: ctx.session.session_id, draft_status: "CONFIRMED", draft_content: {}, expires_at: new Date() },
      select: { draft_id: true },
    });
    return prisma.order.create({
      data: {
        retailer_id: retailerId,
        customer_id: ctx.customer.customer_id,
        session_id: ctx.session.session_id,
        draft_id: draft.draft_id,
        order_status: opts.status,
        origin_channel: "WHATSAPP",
        total_amount: opts.total,
        created_at: opts.createdAt, // created_at is settable (not @updatedAt)
        order_items: { create: opts.items.map((i) => ({ product_id: i.pid, quantity: i.qty, unit_price: i.unit, line_total: i.line })) },
      },
    });
  }
  const mkVendor = (retailerId: string, name: string, score: number, isActive: boolean) =>
    prisma.vendor.create({
      data: {
        retailer_id: retailerId,
        vendor_name: name,
        contact_email: "v@x.com",
        contact_phone: "0",
        product_categories: "grocery",
        composite_score: score,
        is_active: isActive,
      },
    });
  const mkVendorProduct = (vendorId: string, productId: string, price: number, quality: number, days: number) =>
    prisma.vendorProduct.create({
      data: { vendor_id: vendorId, product_id: productId, unit_price: price, quality_rating: quality, delivery_days: days },
    });

  const now = new Date();
  const tenDaysAgo = new Date(now.getTime() - 10 * 86400_000);

  try {
    const A = await seedRetailer("a");
    const B = await seedRetailer("b");
    const pA1 = await mkProduct(A, "Sugar", 250);
    const pA2 = await mkProduct(A, "Salt", 100);
    const pB1 = await mkProduct(B, "Rice", 400);
    const ctxA = await makeContext(A, `a-cust-${stamp}`);
    const ctxB = await makeContext(B, `b-cust-${stamp}`);

    // Retailer A orders: 3 confirmed (2 today, 1 ten days ago) + 1 cancelled + 1 pending.
    await seedOrder(A, ctxA, { status: "CONFIRMED", total: 500, createdAt: now, items: [{ pid: pA1.product_id, qty: 2, unit: 250, line: 500 }] });
    await seedOrder(A, ctxA, { status: "CONFIRMED", total: 300, createdAt: now, items: [{ pid: pA2.product_id, qty: 3, unit: 100, line: 300 }] });
    await seedOrder(A, ctxA, { status: "CONFIRMED", total: 1000, createdAt: tenDaysAgo, items: [{ pid: pA1.product_id, qty: 4, unit: 250, line: 1000 }] });
    await seedOrder(A, ctxA, { status: "CANCELLED", total: 999, createdAt: now, items: [{ pid: pA1.product_id, qty: 1, unit: 250, line: 250 }] });
    await seedOrder(A, ctxA, { status: "PENDING", total: 888, createdAt: now, items: [{ pid: pA2.product_id, qty: 1, unit: 100, line: 100 }] });
    // Retailer B: one confirmed order (isolation).
    await seedOrder(B, ctxB, { status: "CONFIRMED", total: 7777, createdAt: now, items: [{ pid: pB1.product_id, qty: 1, unit: 7777, line: 7777 }] });

    // ---- [A] KPIs: confirmed only ------------------------------------------
    console.log("\n[A] KPIs count CONFIRMED orders only (all-time)");
    const kAll = await getKpis(A, {});
    check("revenue = 1800 (confirmed only, excludes 999+888)", kAll.total_revenue === 1800, String(kAll.total_revenue));
    check("order_count = 3", kAll.order_count === 3, String(kAll.order_count));
    check("average_order_value = 600", kAll.average_order_value === 600, String(kAll.average_order_value));
    check("total_items_sold = 9 (2+3+4)", kAll.total_items_sold === 9, String(kAll.total_items_sold));

    // ---- [B] Date-range filtering ------------------------------------------
    console.log("\n[B] Date-range filtering (today window excludes the 10-day-old order)");
    const from = new Date(now.getTime() - 3600_000).toISOString();
    const to = new Date(now.getTime() + 3600_000).toISOString();
    const kRange = await getKpis(A, { from, to });
    check("range revenue = 800 (only the two 'today' orders)", kRange.total_revenue === 800, String(kRange.total_revenue));
    check("range order_count = 2", kRange.order_count === 2, String(kRange.order_count));
    check("range items_sold = 5 (2+3)", kRange.total_items_sold === 5, String(kRange.total_items_sold));

    // ---- [C] Sales-trend bucketing -----------------------------------------
    console.log("\n[C] Sales-trend: same-day orders aggregate into one bucket");
    const trend = await getSalesTrend(A, { granularity: "day" });
    check("2 day-buckets (cancelled/pending excluded)", trend.points.length === 2, `${trend.points.length}`);
    const todayBucket = trend.points.find((p) => p.order_count === 2);
    const oldBucket = trend.points.find((p) => p.order_count === 1);
    check("today bucket: 2 orders, revenue 800", !!todayBucket && todayBucket.revenue === 800, JSON.stringify(todayBucket));
    check("old bucket: 1 order, revenue 1000", !!oldBucket && oldBucket.revenue === 1000, JSON.stringify(oldBucket));
    const trendRange = await getSalesTrend(A, { granularity: "day", from, to });
    check("range trend has only the today bucket", trendRange.points.length === 1 && trendRange.points[0]?.order_count === 2, `${trendRange.points.length}`);

    // ---- [D] Vendor performance --------------------------------------------
    console.log("\n[D] Vendor performance (persisted scores, raw breakdown, inactive excluded, sorted)");
    const vHigh = await mkVendor(A, "HighVendor", 90, true);
    const vLow = await mkVendor(A, "LowVendor", 70, true);
    const vGone = await mkVendor(A, "InactiveVendor", 80, false);
    await mkVendorProduct(vHigh.vendor_id, pA1.product_id, 100, 4.5, 2);
    await mkVendorProduct(vHigh.vendor_id, pA1.product_id, 200, 3.5, 4); // avg: price 150, quality 4.0, days 3
    await mkVendorProduct(vLow.vendor_id, pA1.product_id, 300, 2.0, 6);
    await mkVendorProduct(vGone.vendor_id, pA1.product_id, 999, 1.0, 9);

    const vp = await getVendorPerformance(A);
    check("2 vendors (inactive excluded)", vp.vendors.length === 2, `${vp.vendors.length}`);
    check("sorted by composite_score desc", vp.vendors[0]?.composite_score === 90 && vp.vendors[1]?.composite_score === 70);
    check("composite_score read from Vendor as-is", vp.vendors[0]?.vendor_name === "HighVendor");
    const high = vp.vendors[0];
    check("HighVendor breakdown: cost 150 / quality 4 / delivery 3 / count 2", high?.cost_avg_price === 150 && high?.quality_avg_rating === 4 && high?.delivery_avg_days === 3 && high?.product_count === 2, JSON.stringify(high));
    check("InactiveVendor absent from results", !vp.vendors.some((v) => v.vendor_name === "InactiveVendor"));

    // ---- [E] Retailer isolation --------------------------------------------
    console.log("\n[E] Retailer isolation (A never sees B's data)");
    check("A revenue excludes B's 7777", kAll.total_revenue === 1800);
    const kB = await getKpis(B, {});
    check("B sees only its own revenue (7777)", kB.total_revenue === 7777, String(kB.total_revenue));
    const vpB = await mkVendor(B, "BVendor", 95, true);
    await mkVendorProduct(vpB.vendor_id, pB1.product_id, 50, 5, 1);
    const vpA2 = await getVendorPerformance(A);
    check("A's vendor-performance excludes B's vendor", !vpA2.vendors.some((v) => v.vendor_name === "BVendor"));
    const trendB = await getSalesTrend(B, { granularity: "day" });
    check("B's trend total = 7777, A's data absent", trendB.points.reduce((s, p) => s + p.revenue, 0) === 7777);

    console.log(`\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}`);
  } finally {
    for (const r of retailers) {
      await prisma.orderItem.deleteMany({ where: { order: { retailer_id: r.id } } });
      await prisma.order.deleteMany({ where: { retailer_id: r.id } });
      await prisma.draftOrder.deleteMany({ where: { retailer_id: r.id } });
      await prisma.vendorProduct.deleteMany({ where: { vendor: { retailer_id: r.id } } });
      await prisma.vendor.deleteMany({ where: { retailer_id: r.id } });
      await prisma.agentSession.deleteMany({ where: { retailer_id: r.id } });
      await prisma.customer.deleteMany({ where: { retailer_id: r.id } });
      await prisma.product.deleteMany({ where: { retailer_id: r.id } });
      await prisma.retailer.deleteMany({ where: { retailer_id: r.id } });
      await prisma.user.deleteMany({ where: { user_id: r.userId } });
    }
  }

  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
