/**
 * Module 9 (Demand Forecasting) DEMO seed.
 *
 * Builds a self-contained demo retailer with realistic synthetic sales history so
 * the ARIMA forecaster has something to learn from, plus two scored vendors so
 * restocking recommendations can name a preferred supplier. Idempotent: re-running
 * wipes and recreates the one demo retailer.
 *
 * Login for the app:  demo-m9@tijara.test  /  Demo1234
 *
 * Planted demand profiles (per product, ~24 weekly buckets of history):
 *   • Basmati Rice 5kg  — strong, steadily RISING demand (clear trend to forecast)
 *   • Cooking Oil 1L    — stable moderate demand
 *   • Sugar 1kg         — high, stable volume
 *   • Imported Chocolate— SPARSE (only ~7 sale records) -> demonstrates the
 *     <10-record "insufficient data" path (no model trains).
 * Rice is left LOW on stock so its recommendation says "order now"; the others
 * are well-stocked.
 *
 * Also EXPORTS the exact seeded sales to backend/seed-data/forecast-training-data.xlsx
 * (Sales sheet: one row per sale record; Summary sheet: per-product totals).
 * Regenerated every run.
 *
 * Run from backend/:   npx tsx scripts/seed-module9-forecast-demo.ts
 * If the ai-service is reachable it also trains each product + generates a
 * restocking recommendation at the end so the app is pre-populated.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import ExcelJS from "exceljs";
import { hashPassword } from "../src/lib/password.ts";
import { prisma } from "../src/lib/prisma.ts";

const EMAIL = "demo-m9@tijara.test";
const PASSWORD = "Demo1234";
const WEEKS = 24;

const day = 86400_000;
const weeksAgo = (w: number, offsetDays = 0) =>
  new Date(Date.now() - ((WEEKS - 1 - w) * 7 - offsetDays) * day);

interface SaleRow {
  product_id: string;
  product_name: string;
  date: string; // YYYY-MM-DD
  quantity_sold: number;
  unit_price: number;
  order_id: string;
}
const saleRows: SaleRow[] = [];

async function wipeExisting() {
  const existing = await prisma.user.findUnique({
    where: { email: EMAIL },
    include: { retailer: true },
  });
  if (!existing?.retailer) return;
  const r = existing.retailer.retailer_id;
  await prisma.restockingRecommendation.deleteMany({ where: { retailer_id: r } });
  await prisma.forecastResult.deleteMany({ where: { retailer_id: r } });
  await prisma.forecastModel.deleteMany({ where: { retailer_id: r } });
  await prisma.orderItem.deleteMany({ where: { order: { retailer_id: r } } });
  await prisma.order.deleteMany({ where: { retailer_id: r } });
  await prisma.draftOrder.deleteMany({ where: { retailer_id: r } });
  await prisma.agentSession.deleteMany({ where: { retailer_id: r } });
  await prisma.customer.deleteMany({ where: { retailer_id: r } });
  await prisma.vendorProduct.deleteMany({ where: { vendor: { retailer_id: r } } });
  await prisma.vendor.deleteMany({ where: { retailer_id: r } });
  await prisma.stockLedger.deleteMany({ where: { retailer_id: r } });
  await prisma.productPerformance.deleteMany({ where: { retailer_id: r } });
  await prisma.productKeywordMapping.deleteMany({ where: { retailer_id: r } });
  await prisma.product.deleteMany({ where: { retailer_id: r } });
  await prisma.retailerProfile.deleteMany({ where: { retailer_id: r } });
  await prisma.vendorEvaluationConfig.deleteMany({ where: { retailer_id: r } });
  await prisma.retailer.delete({ where: { retailer_id: r } });
  await prisma.user.delete({ where: { user_id: existing.user_id } });
}

async function main() {
  await wipeExisting();

  const user = await prisma.user.create({
    data: {
      email: EMAIL,
      password_hash: await hashPassword(PASSWORD),
      full_name: "Forecast Demo Retailer",
      role: "RETAILER",
      retailer: {
        create: {
          account_status: "APPROVED",
          approved_at: new Date(),
          profile: {
            create: {
              business_name: "Al-Karam Kiryana Store",
              business_type: "Grocery",
              operating_hours: "9am-11pm",
              city: "Lahore",
              phone_number: "+923001234567",
            },
          },
        },
      },
    },
    include: { retailer: true },
  });
  const R = user.retailer!.retailer_id;

  const mkProduct = (
    name: string,
    category: string,
    price: number,
    stock: number,
    threshold = 10,
  ) =>
    prisma.product.create({
      data: {
        retailer_id: R,
        product_name: name,
        category,
        description: `${name} — demo product`,
        sku: `M9-${name.replace(/\s+/g, "-")}-${Date.now()}`,
        price,
        stock_quantity: stock,
        low_stock_threshold: threshold,
      },
    });

  // Rice deliberately left low on stock (12) so its rec says "order now".
  const rice = await mkProduct("Basmati Rice 5kg", "grocery", 1450, 12, 10);
  const oil = await mkProduct("Cooking Oil 1L", "grocery", 620, 180, 20);
  const sugar = await mkProduct("Sugar 1kg", "grocery", 140, 400, 40);
  const choc = await mkProduct("Imported Chocolate Box", "confectionery", 950, 30, 5);

  // Two vendors with distinct persisted composite_scores + lead times, so the
  // recommender picks the best-scored one (Metro) as preferred supplier.
  const metro = await prisma.vendor.create({
    data: {
      retailer_id: R,
      vendor_name: "Metro Wholesale",
      contact_email: "sales@metro.test",
      contact_phone: "+924200000001",
      product_categories: "grocery",
      composite_score: 84.5,
    },
  });
  const corner = await prisma.vendor.create({
    data: {
      retailer_id: R,
      vendor_name: "Corner Supplier",
      contact_email: "info@corner.test",
      contact_phone: "+924200000002",
      product_categories: "grocery",
      composite_score: 58.0,
    },
  });
  // Vendor offers: Metro is faster (3 days) AND better-scored; Corner slower (7).
  for (const p of [rice, oil, sugar]) {
    await prisma.vendorProduct.create({
      data: {
        vendor_id: metro.vendor_id,
        product_id: p.product_id,
        unit_price: Number(p.price) * 0.7,
        quality_rating: 4.5,
        delivery_days: 3,
      },
    });
    await prisma.vendorProduct.create({
      data: {
        vendor_id: corner.vendor_id,
        product_id: p.product_id,
        unit_price: Number(p.price) * 0.72,
        quality_rating: 4.0,
        delivery_days: 7,
      },
    });
  }

  // Order FK chain: a single customer + session, and one draft per order.
  const customer = await prisma.customer.create({
    data: {
      retailer_id: R,
      platform_identifier: `demo-m9-cust-${Date.now()}`,
      platform: "WHATSAPP",
      display_name: "Demo Customer",
    },
  });
  const session = await prisma.agentSession.create({
    data: {
      retailer_id: R,
      customer_id: customer.customer_id,
      session_status: "COMPLETED",
      context_prompt: "demo",
      expires_at: new Date(),
    },
  });

  async function seedSale(
    product: { product_id: string; product_name: string; price: unknown },
    quantity: number,
    when: Date,
  ) {
    if (quantity <= 0) return;
    const unit = Number(product.price);
    const draft = await prisma.draftOrder.create({
      data: {
        retailer_id: R,
        customer_id: customer.customer_id,
        session_id: session.session_id,
        draft_status: "CONFIRMED",
        draft_content: {},
        expires_at: when,
      },
      select: { draft_id: true },
    });
    const order = await prisma.order.create({
      data: {
        retailer_id: R,
        customer_id: customer.customer_id,
        session_id: session.session_id,
        draft_id: draft.draft_id,
        order_status: "CONFIRMED",
        origin_channel: "WHATSAPP",
        total_amount: unit * quantity,
        created_at: when, // backdate so the demand series spans real history
        order_items: {
          create: [
            {
              product_id: product.product_id,
              quantity,
              unit_price: unit,
              line_total: unit * quantity,
            },
          ],
        },
      },
    });
    saleRows.push({
      product_id: product.product_id,
      product_name: product.product_name,
      date: when.toISOString().slice(0, 10),
      quantity_sold: quantity,
      unit_price: unit,
      order_id: order.order_id,
    });
  }

  // Weekly demand profiles. One (sometimes two) confirmed orders per week.
  for (let w = 0; w < WEEKS; w++) {
    // Rice: rising trend 8 -> ~18 with mild noise.
    const riceUnits = Math.round(8 + w * 0.42 + Math.sin(w) * 1.2);
    await seedSale(rice, Math.max(1, riceUnits), weeksAgo(w, 1));

    // Oil: stable ~6, gentle noise.
    const oilUnits = Math.round(6 + Math.sin(w / 2) * 1.5);
    await seedSale(oil, Math.max(1, oilUnits), weeksAgo(w, 2));

    // Sugar: high stable ~15, split across two orders some weeks.
    const sugarUnits = Math.round(15 + Math.cos(w / 3) * 2);
    const half = Math.floor(sugarUnits / 2);
    await seedSale(sugar, half, weeksAgo(w, 3));
    await seedSale(sugar, sugarUnits - half, weeksAgo(w, 5));

    // Chocolate: sparse — a sale only every ~3-4 weeks (=> ~7 records < 10).
    if (w % 3 === 2) await seedSale(choc, 2, weeksAgo(w, 4));
  }

  // ---- Export the seeded sales to an .xlsx workbook ------------------------
  const wb = new ExcelJS.Workbook();
  wb.creator = "Tijara Module 9 seed";
  wb.created = new Date();

  const sales = wb.addWorksheet("Sales");
  sales.columns = [
    { header: "product_id", key: "product_id", width: 40 },
    { header: "product_name", key: "product_name", width: 24 },
    { header: "date", key: "date", width: 14 },
    { header: "quantity_sold", key: "quantity_sold", width: 14 },
    { header: "unit_price", key: "unit_price", width: 12 },
    { header: "order_id", key: "order_id", width: 40 },
  ];
  sales.getRow(1).font = { bold: true };
  for (const r of [...saleRows].sort((a, b) => a.date.localeCompare(b.date))) {
    sales.addRow(r);
  }

  const summary = wb.addWorksheet("Summary");
  summary.columns = [
    { header: "product_id", key: "product_id", width: 40 },
    { header: "product_name", key: "product_name", width: 24 },
    { header: "units_sold", key: "units_sold", width: 12 },
    { header: "first_sale", key: "first_sale", width: 14 },
    { header: "last_sale", key: "last_sale", width: 14 },
    { header: "data_point_count", key: "data_point_count", width: 16 },
    { header: "trainable_>=10", key: "trainable", width: 14 },
  ];
  summary.getRow(1).font = { bold: true };
  const byProduct = new Map<string, SaleRow[]>();
  for (const r of saleRows) {
    (byProduct.get(r.product_id) ?? byProduct.set(r.product_id, []).get(r.product_id)!).push(r);
  }
  for (const rows of byProduct.values()) {
    const dates = rows.map((r) => r.date).sort();
    summary.addRow({
      product_id: rows[0].product_id,
      product_name: rows[0].product_name,
      units_sold: rows.reduce((s, r) => s + r.quantity_sold, 0),
      first_sale: dates[0],
      last_sale: dates[dates.length - 1],
      data_point_count: rows.length,
      trainable: rows.length >= 10 ? "yes" : "no",
    });
  }

  const outDir = path.resolve(fileURLToPath(import.meta.url), "../../seed-data");
  fs.mkdirSync(outDir, { recursive: true });
  const outPath = path.join(outDir, "forecast-training-data.xlsx");
  await wb.xlsx.writeFile(outPath);

  console.log(`\nSeeded demo retailer ${EMAIL} (login ${EMAIL} / ${PASSWORD}).`);
  console.log(`  ${saleRows.length} sale records across ${byProduct.size} products.`);
  for (const rows of byProduct.values()) {
    console.log(
      `  - ${rows[0].product_name}: ${rows.length} records, ${rows.reduce((s, r) => s + r.quantity_sold, 0)} units` +
        (rows.length >= 10 ? "" : "  (sparse -> insufficient to train)"),
    );
  }
  console.log(`  Excel exported -> ${outPath}`);

  // Best-effort: train + recommend if the ai-service is reachable.
  const AI = process.env.AI_SERVICE_URL ?? "http://127.0.0.1:8000";
  let up = false;
  try {
    up = (await fetch(`${AI}/health`)).ok;
  } catch {
    up = false;
  }
  if (!up) {
    console.log(
      `\nai-service not reachable at ${AI} — skipping auto-train. Start it (AI_STUB_MODE=true` +
        ` for the recommendation text offline) and POST /forecasting/train/:productId.`,
    );
  } else {
    process.env.AI_SERVICE_URL = AI;
    const svc = await import("../src/modules/forecasting/forecasting.service.ts");
    console.log("\nai-service up — training models + generating recommendations...");
    for (const p of [rice, oil, sugar, choc]) {
      const t = await svc.trainModel(R, p.product_id, {});
      if (!t.sufficient_data) {
        console.log(`  - ${p.product_name}: not trained (${t.reason})`);
        continue;
      }
      const rec = await svc.recommendRestock(R, p.product_id, {});
      const line = rec.generated
        ? `qty ${rec.recommendation.suggested_quantity}, "${rec.recommendation.suggested_timing}", via ${rec.vendor.vendor_name}`
        : `no rec (${rec.reason})`;
      console.log(`  - ${p.product_name}: trained (${t.data_points_used} pts) -> ${line}`);
    }
  }

  await prisma.$disconnect();
}

main().catch(async (err) => {
  console.error(err);
  await prisma.$disconnect();
  process.exit(1);
});
