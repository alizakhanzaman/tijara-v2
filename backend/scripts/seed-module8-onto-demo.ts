/**
 * Adds Module 8 co-purchase order history to the EXISTING unified demo retailer
 * `demo-m5m6@tijara.test`, so a single login demos every module (Modules 1–7
 * plus Bundles + Promotions) — no separate account needed.
 *
 * ADDITIVE + idempotent: it never wipes the Module 5/6 demo data (conversations,
 * drafts, vendors, its own orders). All co-purchase orders are attached to a
 * dedicated customer (`m8demo-cust`); re-running removes only that customer's
 * previously-seeded orders and re-adds them, so running twice is safe. Existing
 * products (Sugar/Milk/Sunflower Oil/Basmati Rice) are reused; the rest are
 * created once (find-or-create by name).
 *
 * Prereq: run seed-module5-6-demo.ts first (creates the account).
 * Run from backend/:  npx tsx scripts/seed-module8-onto-demo.ts
 */
import { prisma } from "../src/lib/prisma.ts";

const EMAIL = "demo-m5m6@tijara.test";
const CUST_IDENT = "m8demo-cust"; // dedicated co-purchase demo customer

const daysAgo = (n: number) => new Date(Date.now() - n * 86400_000);

async function main() {
  const user = await prisma.user.findUnique({
    where: { email: EMAIL },
    include: { retailer: true },
  });
  if (!user?.retailer) {
    console.error(
      `Retailer ${EMAIL} not found. Run 'npx tsx scripts/seed-module5-6-demo.ts' first.`,
    );
    process.exit(1);
  }
  const R = user.retailer.retailer_id;

  // --- Idempotent cleanup: remove only the previously-seeded co-purchase orders
  //     (identified by the dedicated demo customer). Leaves all other data alone.
  const oldCustomers = await prisma.customer.findMany({
    where: { retailer_id: R, platform_identifier: { startsWith: "m8demo" } },
    select: { customer_id: true },
  });
  const oldIds = oldCustomers.map((c) => c.customer_id);
  if (oldIds.length > 0) {
    await prisma.orderItem.deleteMany({
      where: { order: { customer_id: { in: oldIds } } },
    });
    await prisma.order.deleteMany({ where: { customer_id: { in: oldIds } } });
    await prisma.draftOrder.deleteMany({ where: { customer_id: { in: oldIds } } });
    await prisma.agentSession.deleteMany({ where: { customer_id: { in: oldIds } } });
    await prisma.customer.deleteMany({ where: { customer_id: { in: oldIds } } });
  }

  // --- Products: reuse existing by name, create the rest once. ---
  async function product(
    name: string,
    price: number,
    stock: number,
    thr = 5,
  ) {
    const existing = await prisma.product.findFirst({
      where: { retailer_id: R, product_name: name },
    });
    if (existing) return existing;
    return prisma.product.create({
      data: {
        retailer_id: R,
        product_name: name,
        category: "grocery",
        description: name,
        sku: `M5M6-M8-${name.replace(/\s+/g, "")}`,
        price,
        stock_quantity: stock,
        low_stock_threshold: thr,
      },
    });
  }

  const atta = await product("Atta 5kg", 800, 120);
  const oil = await product("Sunflower Oil", 600, 40); // reused (already exists)
  const tea = await product("Tea 190g", 450, 80);
  const sugar = await product("Sugar", 250, 150); // reused
  const milk = await product("Milk", 200, 60); // reused
  const eggs = await product("Eggs Dozen", 350, 70);
  const bread = await product("Bread", 180, 40);
  const rice = await product("Basmati Rice", 400, 100); // reused
  const biscuits = await product("Biscuits", 120, 60); // slow mover (1 sale)
  const pickle = await product("Mango Pickle", 320, 40); // dead stock (0 sales)
  void pickle;

  // --- Dedicated customer + session for the co-purchase orders. ---
  const cust = await prisma.customer.create({
    data: {
      retailer_id: R,
      platform_identifier: CUST_IDENT,
      platform: "WHATSAPP",
      display_name: "Co-purchase Demo (Module 8)",
    },
  });
  const sess = await prisma.agentSession.create({
    data: {
      retailer_id: R,
      customer_id: cust.customer_id,
      session_status: "COMPLETED",
      context_prompt: "Demo Kiryana Store",
      expires_at: new Date(),
      completed_at: new Date(),
    },
  });

  type Prod = { product_id: string; price: unknown };
  async function order(when: Date, items: { p: Prod; qty: number }[]) {
    const lines = items.map((i) => ({
      product_id: i.p.product_id,
      quantity: i.qty,
      unit_price: Number(i.p.price),
      line_total: i.qty * Number(i.p.price),
    }));
    const total = lines.reduce((s, l) => s + l.line_total, 0);
    const draft = await prisma.draftOrder.create({
      data: {
        retailer_id: R,
        customer_id: cust.customer_id,
        session_id: sess.session_id,
        draft_status: "CONFIRMED",
        draft_content: {},
        expires_at: when,
      },
      select: { draft_id: true },
    });
    await prisma.order.create({
      data: {
        retailer_id: R,
        customer_id: cust.customer_id,
        session_id: sess.session_id,
        draft_id: draft.draft_id,
        order_status: "CONFIRMED",
        origin_channel: "WHATSAPP",
        total_amount: total,
        created_at: when,
        order_items: { create: lines },
      },
    });
  }

  // Planted co-purchase patterns (deterministic, spread over ~3 weeks):
  for (const d of [1, 2, 4, 6, 9, 12, 15, 20]) {
    await order(daysAgo(d), [{ p: atta, qty: 1 }, { p: oil, qty: (d % 2) + 1 }]);
  }
  for (const d of [2, 5, 8, 14, 19]) {
    await order(daysAgo(d), [
      { p: tea, qty: 1 },
      { p: sugar, qty: 2 },
      { p: milk, qty: (d % 2) + 1 },
    ]);
  }
  for (const d of [3, 7, 10, 13, 18]) {
    await order(daysAgo(d), [{ p: eggs, qty: 1 }, { p: bread, qty: (d % 2) + 1 }]);
  }
  // Single-item / noise orders.
  await order(daysAgo(1), [{ p: rice, qty: 2 }]);
  await order(daysAgo(11), [{ p: rice, qty: 1 }]);
  await order(daysAgo(6), [{ p: biscuits, qty: 1 }]); // lone slow-mover sale
  await order(daysAgo(16), [{ p: sugar, qty: 1 }]);
  await order(daysAgo(22), [{ p: atta, qty: 1 }]);

  const confirmed = await prisma.order.count({
    where: { retailer_id: R, order_status: "CONFIRMED" },
  });
  console.log("Added Module 8 co-purchase history to the unified demo:");
  console.log(`  login:  ${EMAIL} / Demo1234`);
  console.log(`  co-purchase orders added: 23 (Atta+Oil ×8, Tea+Sugar+Milk ×5, Eggs+Bread ×5)`);
  console.log(`  total confirmed orders now: ${confirmed}`);

  // --- Best-effort: pre-generate suggestions so the app shows data immediately.
  const AI = process.env.AI_SERVICE_URL ?? "http://127.0.0.1:8000";
  process.env.AI_SERVICE_URL = AI;
  let aiUp = false;
  try {
    aiUp = (await fetch(`${AI}/health`)).ok;
  } catch {
    aiUp = false;
  }

  if (aiUp) {
    const { generateSuggestions } = await import(
      "../src/modules/bundle/suggestion.service.ts"
    );
    const res = await generateSuggestions(R, { max_suggestions: 10 });
    console.log(
      res.sufficient_data
        ? `  AI bundle suggestions ready: ${res.created.length} pending review`
        : `  bundle miner: ${res.reason}`,
    );
  } else {
    console.log(`  (ai-service down at ${AI} — use the app's "Generate suggestions" button)`);
  }

  const { generatePromotions } = await import(
    "../src/modules/promotion/promotion.service.ts"
  );
  const promo = await generatePromotions(R, {});
  console.log(
    promo.sufficient_data
      ? `  promotion suggestions ready: ${promo.created} (${promo.summary.underperformers} underperformers)`
      : `  promotions: ${promo.reason}`,
  );

  process.exit(0);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
