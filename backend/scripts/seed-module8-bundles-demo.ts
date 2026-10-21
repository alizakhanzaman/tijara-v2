/**
 * Seeds a self-contained DEMO retailer with realistic synthetic order history
 * whose co-purchases are DELIBERATELY correlated, so Module 8's Apriori miner
 * surfaces meaningful AI bundle suggestions (and the promotion analyzer flags a
 * dead-stock + a slow-mover). Idempotent: re-running wipes and recreates it.
 *
 * Login for the app:  demo-m8@tijara.test  /  Demo1234
 *
 * Planted co-purchase patterns (what you should see surface as bundles):
 *   • Atta + Cooking Oil        — 8 orders  (chapati staples, strongest pair)
 *   • Tea + Sugar + Milk        — 5 orders  (chai set; also strong Tea/Sugar/Milk pairs)
 *   • Eggs + Bread              — 5 orders  (breakfast combo)
 *   plus single-item + unrelated orders as noise. 23 confirmed orders total.
 *
 * Run from backend/:            npx tsx scripts/seed-module8-bundles-demo.ts
 * Then generate suggestions:    POST /bundles/generate-suggestions  (or the
 *   script auto-runs the miner at the end if the ai-service is reachable).
 */
import { hashPassword } from "../src/lib/password.ts";
import { prisma } from "../src/lib/prisma.ts";

const EMAIL = "demo-m8@tijara.test";
const PASSWORD = "Demo1234";

async function wipeExisting() {
  const existing = await prisma.user.findUnique({
    where: { email: EMAIL },
    include: { retailer: true },
  });
  if (!existing?.retailer) return;
  const r = existing.retailer.retailer_id;
  await prisma.bundleItem.deleteMany({ where: { bundle: { retailer_id: r } } });
  await prisma.bundle.deleteMany({ where: { retailer_id: r } });
  await prisma.promotionSuggestion.deleteMany({ where: { retailer_id: r } });
  await prisma.productPerformance.deleteMany({ where: { retailer_id: r } });
  await prisma.orderItem.deleteMany({ where: { order: { retailer_id: r } } });
  await prisma.order.deleteMany({ where: { retailer_id: r } });
  await prisma.draftOrder.deleteMany({ where: { retailer_id: r } });
  await prisma.agentSession.deleteMany({ where: { retailer_id: r } });
  await prisma.customer.deleteMany({ where: { retailer_id: r } });
  await prisma.stockLedger.deleteMany({ where: { retailer_id: r } });
  await prisma.productKeywordMapping.deleteMany({ where: { retailer_id: r } });
  await prisma.product.deleteMany({ where: { retailer_id: r } });
  await prisma.retailerProfile.deleteMany({ where: { retailer_id: r } });
  await prisma.vendorEvaluationConfig.deleteMany({ where: { retailer_id: r } });
  await prisma.retailer.delete({ where: { retailer_id: r } });
  await prisma.user.delete({ where: { user_id: existing.user_id } });
}

const daysAgo = (n: number) => new Date(Date.now() - n * 86400_000);

async function main() {
  await wipeExisting();

  const user = await prisma.user.create({
    data: {
      email: EMAIL,
      password_hash: await hashPassword(PASSWORD),
      full_name: "Bundle Demo Retailer",
      role: "RETAILER",
      retailer: {
        create: {
          account_status: "APPROVED",
          approved_at: new Date(),
          profile: {
            create: {
              business_name: "Bundle Demo Kiryana",
              business_type: "Grocery",
              operating_hours: "9am - 9pm",
              city: "Karachi",
              phone_number: "+92 300 7654321",
            },
          },
        },
      },
    },
    include: { retailer: true },
  });
  const R = user.retailer!.retailer_id;
  const stamp = Date.now();

  // --- Products (realistic PKR grocery prices) ---
  const mk = (name: string, price: number, stock: number, thr = 5) =>
    prisma.product.create({
      data: {
        retailer_id: R,
        product_name: name,
        category: "grocery",
        description: name,
        sku: `M8DEMO-${name.replace(/\s+/g, "")}-${stamp}`,
        price,
        stock_quantity: stock,
        low_stock_threshold: thr,
      },
    });
  const atta = await mk("Atta 5kg", 800, 120);
  const oil = await mk("Cooking Oil 1L", 600, 90);
  const tea = await mk("Tea 190g", 450, 80);
  const sugar = await mk("Sugar 1kg", 250, 150);
  const milk = await mk("Milk 1L", 200, 60);
  const eggs = await mk("Eggs Dozen", 350, 70);
  const bread = await mk("Bread", 180, 40);
  const rice = await mk("Basmati Rice 1kg", 400, 100);
  const biscuits = await mk("Biscuits", 120, 60); // slow mover (1 sale)
  const pickle = await mk("Mango Pickle", 320, 40); // dead stock (0 sales)
  void pickle;

  // --- Customers (rotate across orders for realism) ---
  const mkCustomer = (ident: string, platform: "WHATSAPP" | "INSTAGRAM", name: string) =>
    prisma.customer.create({
      data: { retailer_id: R, platform_identifier: ident, platform, display_name: name },
    });
  const customers = [
    await mkCustomer("923111000001", "WHATSAPP", "Bilal (WhatsApp)"),
    await mkCustomer("923111000002", "WHATSAPP", "Sana (WhatsApp)"),
    await mkCustomer("insta_hamza", "INSTAGRAM", "Hamza (Instagram)"),
  ];
  // One COMPLETED session per customer; orders hang off their session.
  const sessions = await Promise.all(
    customers.map((c) =>
      prisma.agentSession.create({
        data: {
          retailer_id: R,
          customer_id: c.customer_id,
          session_status: "COMPLETED",
          context_prompt: "Bundle Demo Kiryana",
          expires_at: new Date(),
          completed_at: new Date(),
        },
      }),
    ),
  );

  type Prod = { product_id: string; price: unknown };
  let orderSeq = 0;
  async function confirmedOrder(
    when: Date,
    items: { p: Prod; qty: number }[],
  ) {
    // Rotate the customer/session so history looks like several buyers.
    const idx = orderSeq % customers.length;
    orderSeq += 1;
    const cust = customers[idx];
    const sess = sessions[idx];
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
        origin_channel: cust.platform,
        total_amount: total,
        created_at: when,
        order_items: { create: lines },
      },
    });
  }

  // --- Planted co-purchase history (deterministic, spread over ~3 weeks) ---
  // Atta + Cooking Oil — 8 orders (strongest pair).
  const attaOilDays = [1, 2, 4, 6, 9, 12, 15, 20];
  for (const d of attaOilDays)
    await confirmedOrder(daysAgo(d), [
      { p: atta, qty: 1 },
      { p: oil, qty: (d % 2) + 1 }, // 1–2
    ]);

  // Tea + Sugar + Milk — 5 orders (chai set; strong 3-itemset + all pairs).
  const chaiDays = [2, 5, 8, 14, 19];
  for (const d of chaiDays)
    await confirmedOrder(daysAgo(d), [
      { p: tea, qty: 1 },
      { p: sugar, qty: 2 },
      { p: milk, qty: (d % 2) + 1 },
    ]);

  // Eggs + Bread — 5 orders (breakfast combo).
  const breakfastDays = [3, 7, 10, 13, 18];
  for (const d of breakfastDays)
    await confirmedOrder(daysAgo(d), [
      { p: eggs, qty: 1 },
      { p: bread, qty: (d % 2) + 1 },
    ]);

  // Single-item + unrelated noise (5 orders) — no spurious pattern.
  await confirmedOrder(daysAgo(1), [{ p: rice, qty: 2 }]);
  await confirmedOrder(daysAgo(11), [{ p: rice, qty: 1 }]);
  await confirmedOrder(daysAgo(6), [{ p: biscuits, qty: 1 }]); // lone slow-mover sale
  await confirmedOrder(daysAgo(16), [{ p: sugar, qty: 1 }]);
  await confirmedOrder(daysAgo(22), [{ p: atta, qty: 1 }]);

  const orderCount = await prisma.order.count({ where: { retailer_id: R } });
  const multiItem = (
    await prisma.order.findMany({
      where: { retailer_id: R },
      select: { _count: { select: { order_items: true } } },
    })
  ).filter((o) => o._count.order_items >= 2).length;

  console.log("Seeded Module 8 bundle-demo retailer:");
  console.log(`  login:        ${EMAIL} / ${PASSWORD}`);
  console.log(`  retailer_id:  ${R}`);
  console.log(`  products:     10 (incl. 1 dead-stock 'Mango Pickle', 1 slow-mover 'Biscuits')`);
  console.log(`  orders:       ${orderCount} confirmed (${multiItem} multi-item)`);
  console.log("  planted:      Atta+Oil (x8), Tea+Sugar+Milk (x5), Eggs+Bread (x5)");

  // --- Best-effort: run the real miner so suggestions are pre-populated ---
  const AI = process.env.AI_SERVICE_URL ?? "http://127.0.0.1:8000";
  process.env.AI_SERVICE_URL = AI;
  let serviceUp = false;
  try {
    serviceUp = (await fetch(`${AI}/health`)).ok;
  } catch {
    serviceUp = false;
  }

  if (!serviceUp) {
    console.log(`\n  ai-service not reachable at ${AI} — suggestions NOT generated.`);
    console.log("  Start it, then call POST /bundles/generate-suggestions (as this retailer)");
    console.log("  to populate GET /bundles/suggestions.");
  } else {
    const { generateSuggestions } = await import(
      "../src/modules/bundle/suggestion.service.ts"
    );
    // Raise the cap above the default 5 so ALL planted patterns surface for the
    // demo — including Atta+Oil, which has the highest support (8 orders) but a
    // lower LIFT than the chai/breakfast combos, so it'd be crowded out of a top-5.
    const result = await generateSuggestions(R, { max_suggestions: 10 });
    if (!result.sufficient_data) {
      console.log(`\n  Miner ran but reported insufficient data: ${result.reason}`);
    } else {
      console.log(`\n  Generated ${result.created.length} AI bundle suggestion(s) (pending review):`);
      for (const b of result.created as {
        bundle_name: string;
        bundle_price: unknown;
        ai_metadata: { support?: number; confidence?: number; lift?: number } | null;
      }[]) {
        const m = b.ai_metadata ?? {};
        console.log(
          `    • ${b.bundle_name} — Rs. ${b.bundle_price}` +
            `  (support ${m.support}, confidence ${m.confidence}, lift ${m.lift})`,
        );
      }
      console.log("  View via GET /bundles/suggestions; approve with POST /bundles/:id/approve.");
      console.log("  Tip: POST /promotions/generate will also flag Mango Pickle (clearance) + Biscuits (discount).");
    }
  }

  process.exit(0);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
