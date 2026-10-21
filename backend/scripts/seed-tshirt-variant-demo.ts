/**
 * Demo seed — a ready-made T-Shirt VARIANT product (Module 4), so you can jump
 * straight to the mobile variant screens without hand-entering the matrix.
 *
 * Adds one variant parent "T-Shirt" (Color × Size) with per-variant SKU/price/
 * stock to a demo retailer. Green is DECLARED but has no variants yet, so you can
 * exercise "Add variant" (add a Green one) and the agent's "green t-shirt" →
 * needs_variant path. Blue/S is intentionally low-stock to show the low pill.
 *
 * Idempotent: best-effort removes any prior demo T-Shirt for that retailer first.
 * Non-destructive to the rest of the account (only touches T-Shirt demo rows).
 *
 * Run from backend/:
 *   npx tsx scripts/seed-tshirt-variant-demo.ts [retailer-email]
 * (defaults to demo-m5m6@tijara.test; falls back to the first approved retailer.)
 */
async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const { createProduct } = await import("../src/modules/product/product.service.ts");

  const wantedEmail = process.argv[2] ?? "demo-m5m6@tijara.test";

  // Resolve the target retailer (the named demo account, else the first approved one).
  let user = await prisma.user.findUnique({
    where: { email: wantedEmail },
    include: { retailer: true },
  });
  if (!user?.retailer) {
    const r = await prisma.retailer.findFirst({
      where: { account_status: "APPROVED" },
      include: { user: true },
      orderBy: { approved_at: "asc" },
    });
    if (!r) {
      console.error(
        "No approved retailer found. Log in / register a retailer first, or run " +
          "scripts/seed-module5-6-demo.ts to create demo-m5m6@tijara.test.",
      );
      process.exit(1);
    }
    user = await prisma.user.findUnique({
      where: { user_id: r.user_id },
      include: { retailer: true },
    });
    console.log(
      `"${wantedEmail}" not found — using the first approved retailer instead.`,
    );
  }
  const retailerId = user!.retailer!.retailer_id;
  console.log(`Seeding T-Shirt variant product for: ${user!.email}`);

  // Best-effort cleanup of any prior demo T-Shirt (parent + children) so re-runs
  // don't accumulate. Skipped silently if something references it (e.g. an order).
  try {
    const prior = await prisma.product.findMany({
      where: {
        retailer_id: retailerId,
        OR: [
          { sku: { startsWith: "TSHIRT-DEMO" } },
          { product_name: { startsWith: "T-Shirt" } },
        ],
      },
      select: { product_id: true },
    });
    const ids = prior.map((p) => p.product_id);
    if (ids.length) {
      // Remove the demo orders that reference these variants first (they're
      // self-contained T-Shirt orders), so the products can be deleted.
      const priorItems = await prisma.orderItem.findMany({
        where: { product_id: { in: ids } },
        select: { order_id: true },
      });
      const priorOrderIds = [...new Set(priorItems.map((i) => i.order_id))];
      if (priorOrderIds.length) {
        await prisma.orderItem.deleteMany({
          where: { order_id: { in: priorOrderIds } },
        });
        await prisma.order.deleteMany({
          where: { order_id: { in: priorOrderIds } },
        });
      }
      await prisma.stockLedger.deleteMany({ where: { product_id: { in: ids } } });
      await prisma.productKeywordMapping.deleteMany({
        where: { product_id: { in: ids } },
      });
      // Children first (they FK the parent), then the parents.
      await prisma.product.deleteMany({
        where: { product_id: { in: ids }, parent_product_id: { not: null } },
      });
      await prisma.product.deleteMany({ where: { product_id: { in: ids } } });
      console.log(`Removed ${ids.length} prior demo T-Shirt row(s).`);
    }
  } catch (e) {
    console.log(
      "Could not remove a prior demo T-Shirt (it may be referenced by an order) — " +
        "creating a fresh one with unique SKUs.",
      (e as Error).message,
    );
  }

  // Unique-ish base SKU so a re-run never collides with a leftover we couldn't remove.
  const tag = `${Date.now()}`.slice(-5);
  const base = `TSHIRT-DEMO-${tag}`;
  const v = (
    color: string,
    size: string,
    price: number,
    stock: number,
  ) => ({
    sku: `${base}-${color.slice(0, 2).toUpperCase()}-${size}`,
    price,
    stock_quantity: stock,
    low_stock_threshold: 3,
    variant_values: { Color: color, Size: size },
  });

  const parent = await createProduct(retailerId, {
    product_name: "T-Shirt",
    category: "apparel",
    description: "Soft cotton crew-neck tee.",
    sku: base,
    price: 0,
    stock_quantity: 0,
    low_stock_threshold: 0,
    // Green is declared but intentionally has NO variants yet (add one in-app).
    variant_attributes: [
      { name: "Color", values: ["Blue", "Red", "Green"] },
      { name: "Size", values: ["S", "M", "L"] },
    ],
    variants: [
      v("Blue", "S", 800, 2), // low stock → shows the low pill
      v("Blue", "M", 800, 14),
      v("Blue", "L", 800, 9),
      v("Red", "S", 850, 11),
      v("Red", "M", 850, 7),
      v("Red", "L", 850, 4),
    ],
  } as Parameters<typeof createProduct>[1]);

  // Seed CONFIRMED sales across the variants so the parent roll-up + demand curve
  // show real numbers (Blue/M is deliberately the best-seller), plus a live
  // discount on one variant so the promotions roll-up is populated.
  const kids = await prisma.product.findMany({
    where: { parent_product_id: (parent as { product_id: string }).product_id },
    select: { product_id: true, price: true, variant_values: true },
  });
  const findKid = (color: string, size: string) =>
    kids.find((k) => {
      const v = (k.variant_values ?? {}) as Record<string, string>;
      return v.Color === color && v.Size === size;
    });
  const plan = [
    { color: "Blue", size: "M", qty: 3, daysAgo: 40 },
    { color: "Blue", size: "M", qty: 2, daysAgo: 33 },
    { color: "Blue", size: "M", qty: 4, daysAgo: 20 },
    { color: "Blue", size: "M", qty: 2, daysAgo: 6 },
    { color: "Red", size: "M", qty: 2, daysAgo: 35 },
    { color: "Red", size: "M", qty: 3, daysAgo: 14 },
    { color: "Blue", size: "L", qty: 1, daysAgo: 28 },
    { color: "Blue", size: "L", qty: 2, daysAgo: 9 },
    { color: "Red", size: "S", qty: 1, daysAgo: 22 },
    { color: "Blue", size: "S", qty: 1, daysAgo: 3 },
  ];
  let orders = 0;
  for (const p of plan) {
    const kid = findKid(p.color, p.size);
    if (!kid) continue;
    const unit = Number(kid.price);
    const total = (unit * p.qty).toFixed(2);
    await prisma.order.create({
      data: {
        retailer_id: retailerId,
        order_status: "CONFIRMED",
        origin_channel: "DIRECT",
        total_amount: total,
        created_at: new Date(Date.now() - p.daysAgo * 24 * 3600 * 1000),
        order_items: {
          create: [
            {
              product_id: kid.product_id,
              quantity: p.qty,
              unit_price: unit.toFixed(2),
              line_total: total,
            },
          ],
        },
      },
    });
    orders += 1;
  }
  const blueM = findKid("Blue", "M");
  if (blueM) {
    const price = Number(blueM.price);
    await prisma.product.update({
      where: { product_id: blueM.product_id },
      data: {
        discount_percent: "15",
        discounted_price: (price * 0.85).toFixed(2),
        discount_expires_at: new Date(Date.now() + 14 * 24 * 3600 * 1000),
      },
    });
  }
  console.log(`Seeded ${orders} confirmed orders + a 15% discount on Blue/M.`);

  const variants = await prisma.product.count({
    where: { parent_product_id: (parent as { product_id: string }).product_id },
  });
  console.log(
    `\n✅ Created "T-Shirt" (parent ${(parent as { product_id: string }).product_id}) ` +
      `with ${variants} variants.\n` +
      `   Attributes: Color [Blue, Red, Green] × Size [S, M, L]\n` +
      `   Try in the app: open Products → "T-Shirt" (shows "6 variants"), tap a\n` +
      `   variant, use "Add variant" to add a Green one. Agent: "blue medium t-shirt".\n`,
  );

  process.exit(0);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
