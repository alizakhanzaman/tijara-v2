/**
 * Module 4 (FE-10 — retailer notified of unavailable automated-order items).
 *
 * Fully OFFLINE (no ai-service): drives order.service.createDraftForMatches
 * directly with crafted MentionMatch inputs (in-stock / out-of-stock / short /
 * unmatched) and asserts an OUT_OF_STOCK Notification is created for each
 * matched-but-unavailable line, de-duplicated while unread, and NOT created for
 * unmatched mentions or fully in-stock lines.
 *
 * Run from backend/:  npx tsx scripts/test-module4-oos-notification.ts
 */
async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const order = await import("../src/modules/agent/order.service.ts");

  const stamp = Date.now();
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };

  const userIds: string[] = [];
  const retailerIds: string[] = [];
  async function seedRetailer(tag: string) {
    const u = await prisma.user.create({
      data: {
        email: `m4oos-${tag}-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: `M4 ${tag}`,
        role: "RETAILER",
        retailer: { create: { account_status: "APPROVED" } },
      },
      include: { retailer: true },
    });
    userIds.push(u.user_id);
    retailerIds.push(u.retailer!.retailer_id);
    return u.retailer!.retailer_id;
  }
  const mkProduct = (retailerId: string, name: string, stock: number) =>
    prisma.product.create({
      data: {
        retailer_id: retailerId, product_name: name, category: "grocery",
        description: "d", sku: `M4OOS-${name}-${retailerId.slice(0, 6)}-${stamp}`,
        price: 100, stock_quantity: stock, low_stock_threshold: 2,
      },
    });

  // Build a MentionMatch like matching.service would.
  function match(product: { product_id: string; product_name: string; price: string; stock_quantity: number }, qty: number) {
    return {
      mention: product.product_name, quantity: qty, status: "matched" as const,
      tier: 1 as const, score: null, product,
    };
  }

  async function makeContext(retailerId: string) {
    const customer = await prisma.customer.create({
      data: { retailer_id: retailerId, platform_identifier: `oos-${stamp}`, platform: "WHATSAPP", display_name: "c" },
    });
    const session = await prisma.agentSession.create({
      data: { retailer_id: retailerId, customer_id: customer.customer_id, session_status: "ACTIVE", context_prompt: "t", expires_at: new Date(Date.now() + 60000) },
    });
    return { customerId: customer.customer_id, sessionId: session.session_id };
  }

  try {
    const r = await seedRetailer("r");
    const ctx = await makeContext(r);

    const inStock = await mkProduct(r, "Rice", 20); // enough
    const outStock = await mkProduct(r, "Oil", 0); // out of stock
    const shortStock = await mkProduct(r, "Sugar", 3); // short (asked 10)
    const pack = (p: { product_id: string; product_name: string; price: unknown; stock_quantity: number }) => ({
      product_id: p.product_id, product_name: p.product_name, price: String(p.price), stock_quantity: p.stock_quantity,
    });

    // [A] Order: 2 Rice (ok), 1 Oil (out), 10 Sugar (short), plus an unmatched item.
    const unmatched = { mention: "unicorn horn", quantity: 1, status: "not_found" as const, tier: null, score: null, product: undefined };
    await order.createDraftForMatches({
      retailerId: r,
      customerId: ctx.customerId,
      sessionId: ctx.sessionId,
      matches: [
        match(pack(inStock), 2),
        match(pack(outStock), 1),
        match(pack(shortStock), 10),
        unmatched,
      ],
    });

    const notifs = await prisma.notification.findMany({
      where: { retailer_id: r, notification_type: "OUT_OF_STOCK" },
    });
    check("[A] 2 OUT_OF_STOCK notifications (out + short)", notifs.length === 2, `got ${notifs.length}`);
    const byProduct = new Map(notifs.map((n) => [n.product_id, n.message]));
    check("[A] notification for out-of-stock Oil", byProduct.has(outStock.product_id));
    check("[A] notification for short-stock Sugar", byProduct.has(shortStock.product_id));
    check("[A] NO notification for in-stock Rice", !byProduct.has(inStock.product_id));
    check(
      "[A] out-of-stock message wording",
      (byProduct.get(outStock.product_id) ?? "").toLowerCase().includes("out of stock"),
      byProduct.get(outStock.product_id),
    );
    check(
      "[A] short-stock message cites requested + available",
      /10/.test(byProduct.get(shortStock.product_id) ?? "") && /3/.test(byProduct.get(shortStock.product_id) ?? ""),
      byProduct.get(shortStock.product_id),
    );

    // [B] De-dupe: a second identical attempt while unread creates NO new rows.
    await order.createDraftForMatches({
      retailerId: r,
      customerId: ctx.customerId,
      sessionId: ctx.sessionId,
      matches: [match(pack(outStock), 1)],
    });
    const afterDup = await prisma.notification.count({
      where: { retailer_id: r, notification_type: "OUT_OF_STOCK", product_id: outStock.product_id },
    });
    check("[B] de-dup: still 1 unread OUT_OF_STOCK for Oil", afterDup === 1, `got ${afterDup}`);

    // [C] After the retailer reads it, a fresh attempt re-notifies (edge-triggered).
    await prisma.notification.updateMany({
      where: { retailer_id: r, notification_type: "OUT_OF_STOCK", product_id: outStock.product_id },
      data: { is_read: true },
    });
    await order.createDraftForMatches({
      retailerId: r,
      customerId: ctx.customerId,
      sessionId: ctx.sessionId,
      matches: [match(pack(outStock), 1)],
    });
    const afterRead = await prisma.notification.count({
      where: { retailer_id: r, notification_type: "OUT_OF_STOCK", product_id: outStock.product_id },
    });
    check("[C] re-notifies after being read (now 2 total)", afterRead === 2, `got ${afterRead}`);
  } finally {
    await prisma.notification.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.draftOrder.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.agentSession.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.customer.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.product.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.retailer.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.user.deleteMany({ where: { user_id: { in: userIds } } });
    await prisma.$disconnect();
  }

  console.log(`\n${failures === 0 ? "ALL PASS" : `${failures} FAILURE(S)`}`);
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
