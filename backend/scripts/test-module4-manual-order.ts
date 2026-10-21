/**
 * Module 4 (FE-6 — manually created orders) smoke test.
 *
 * Fully OFFLINE (no ai-service): drives order.write.service.createManualOrder +
 * order.read.service directly and asserts the manual order goes through the SAME
 * atomic + ledgered path as Phase D:
 *   [A] Happy path: CONFIRMED Order, origin_channel=DIRECT, customer/session/draft
 *       null, OrderItems created, stock deducted, StockLedger SALE rows written.
 *   [B] Server-owned pricing: total is computed from catalog prices.
 *   [C] Duplicate product lines are merged (quantities summed).
 *   [D] Insufficient stock -> 400, nothing created, stock unchanged (atomic).
 *   [E] Low-stock notification fires when a deduction crosses the threshold.
 *   [F] Tenant isolation: another retailer's product -> 404, no order.
 *   [G] Read API surfaces the manual order (null customer -> "Walk-in / manual").
 *
 * Run from backend/:  npx tsx scripts/test-module4-manual-order.ts
 */
async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const { AppError } = await import("../src/utils/AppError.ts");
  const write = await import("../src/modules/order/order.write.service.ts");
  const read = await import("../src/modules/order/order.read.service.ts");

  const stamp = Date.now();
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };
  const expectError = async (
    fn: () => Promise<unknown>,
    status: number,
  ): Promise<boolean> => {
    try {
      await fn();
      return false;
    } catch (err) {
      return err instanceof AppError && err.statusCode === status;
    }
  };

  const userIds: string[] = [];
  const retailerIds: string[] = [];
  async function seedRetailer(tag: string) {
    const u = await prisma.user.create({
      data: {
        email: `m4man-${tag}-${stamp}@tijara.test`,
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
  const mkProduct = (
    retailerId: string,
    name: string,
    price: number,
    stock: number,
    threshold = 5,
  ) =>
    prisma.product.create({
      data: {
        retailer_id: retailerId,
        product_name: name,
        category: "grocery",
        description: `${name} desc`,
        sku: `M4MAN-${name}-${retailerId.slice(0, 6)}-${stamp}`,
        price,
        stock_quantity: stock,
        low_stock_threshold: threshold,
      },
    });

  try {
    const r1 = await seedRetailer("r1");
    const r2 = await seedRetailer("r2");

    const rice = await mkProduct(r1, "Rice", 150, 20);
    const oil = await mkProduct(r1, "Oil", 300, 10);
    const sugar = await mkProduct(r1, "Sugar", 100, 6, 5); // near threshold for [E]

    // ---- [A]/[B] Happy path -------------------------------------------------
    const res = await write.createManualOrder(r1, {
      items: [
        { product_id: rice.product_id, quantity: 2 }, // 300
        { product_id: oil.product_id, quantity: 1 }, // 300
      ],
    });
    check("[A] origin_channel = DIRECT", res.origin_channel === "DIRECT");
    check("[B] total from catalog prices (2*150 + 1*300 = 600)", res.total_amount === "600.00", res.total_amount);
    check("[A] item_count = 2", res.item_count === 2);

    const order = await prisma.order.findUnique({
      where: { order_id: res.order_id },
      include: { order_items: true },
    });
    check("[A] order status CONFIRMED", order?.order_status === "CONFIRMED");
    check(
      "[A] customer/session/draft all null",
      order?.customer_id === null && order?.session_id === null && order?.draft_id === null,
    );
    check("[A] 2 order items persisted", order?.order_items.length === 2);

    const riceAfter = await prisma.product.findUnique({ where: { product_id: rice.product_id } });
    const oilAfter = await prisma.product.findUnique({ where: { product_id: oil.product_id } });
    check("[A] rice stock deducted 20 -> 18", riceAfter?.stock_quantity === 18);
    check("[A] oil stock deducted 10 -> 9", oilAfter?.stock_quantity === 9);

    const ledger = await prisma.stockLedger.findMany({
      where: { retailer_id: r1, reference_id: res.order_id },
    });
    check("[A] 2 SALE ledger rows for the order", ledger.length === 2 && ledger.every((l) => l.change_type === "SALE" && l.reference_type === "ORDER"));

    // ---- [C] Duplicate lines merged ----------------------------------------
    const dup = await write.createManualOrder(r1, {
      items: [
        { product_id: rice.product_id, quantity: 1 },
        { product_id: rice.product_id, quantity: 2 },
      ],
    });
    check("[C] duplicate lines merged into 1 item", dup.item_count === 1);
    check("[C] merged total = 3*150 = 450", dup.total_amount === "450.00", dup.total_amount);
    const riceAfterDup = await prisma.product.findUnique({ where: { product_id: rice.product_id } });
    check("[C] rice deducted by 3 (18 -> 15)", riceAfterDup?.stock_quantity === 15);

    // ---- [D] Insufficient stock -> 400, atomic (nothing changes) -----------
    const oilStockBefore = (await prisma.product.findUnique({ where: { product_id: oil.product_id } }))!.stock_quantity;
    const ordersBefore = await prisma.order.count({ where: { retailer_id: r1 } });
    check(
      "[D] over-quantity -> 400",
      await expectError(
        () => write.createManualOrder(r1, { items: [{ product_id: oil.product_id, quantity: 999 }] }),
        400,
      ),
    );
    const oilStockAfter = (await prisma.product.findUnique({ where: { product_id: oil.product_id } }))!.stock_quantity;
    const ordersAfter = await prisma.order.count({ where: { retailer_id: r1 } });
    check("[D] stock unchanged after failed order", oilStockAfter === oilStockBefore);
    check("[D] no order row created", ordersAfter === ordersBefore);

    // ---- [E] Low-stock notification on threshold crossing -------------------
    // Sugar: 6 in stock, threshold 5. Selling 2 -> 4 crosses into low.
    const notifBefore = await prisma.notification.count({
      where: { retailer_id: r1, product_id: sugar.product_id, notification_type: "LOW_STOCK" },
    });
    await write.createManualOrder(r1, { items: [{ product_id: sugar.product_id, quantity: 2 }] });
    const notifAfter = await prisma.notification.count({
      where: { retailer_id: r1, product_id: sugar.product_id, notification_type: "LOW_STOCK" },
    });
    check("[E] low-stock notification fired on crossing", notifAfter === notifBefore + 1);

    // ---- [F] Tenant isolation ----------------------------------------------
    check(
      "[F] another tenant's product -> 404",
      await expectError(
        () => write.createManualOrder(r2, { items: [{ product_id: rice.product_id, quantity: 1 }] }),
        404,
      ),
    );

    // ---- [G] Read API surfaces the manual order ----------------------------
    const list = await read.listOrdersAndDrafts(r1);
    const manualRow = list.orders.find((o) => o.order_id === res.order_id);
    check("[G] manual order appears in list", !!manualRow);
    check("[G] list labels it Walk-in / manual", manualRow?.platform_identifier === "Walk-in / manual");
    check("[G] list platform = DIRECT", manualRow?.platform === "DIRECT");
    const detail = await read.getOrderDetail(r1, res.order_id);
    check("[G] detail customer_name = Walk-in / manual", detail.customer_name === "Walk-in / manual");
    check("[G] detail has 2 line items with names", detail.items.length === 2 && detail.items.every((i) => !!i.product_name));
  } finally {
    await prisma.orderItem.deleteMany({ where: { order: { retailer_id: { in: retailerIds } } } });
    await prisma.order.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.stockLedger.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.notification.deleteMany({ where: { retailer_id: { in: retailerIds } } });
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
