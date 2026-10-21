/**
 * Exports the Module 8 (Bundling & Promotion Optimizer) training dataset to Excel.
 *
 * Module 8's AI bundle suggestions come from an **Apriori** association-rule miner
 * (ai-service) trained on the retailer's CONFIRMED-order baskets — this is the one
 * ML model trained on a sample dataset BEFORE Module 9. This script reads that
 * exact dataset from the demo-m8 retailer and writes a real .xlsx:
 *
 *   • "Order Items"        — one row per confirmed sale line (the raw records)
 *   • "Baskets"            — one row per order = the Apriori transaction input
 *   • "Co-purchase Pairs"  — how often each product pair is bought together (signal)
 *   • "Product Totals"     — per-product order count + units (support inputs)
 *
 * Output: backend/seed-data/module8-copurchase-training-data.xlsx (regenerated
 * each run). Mirrors the Module 9 forecast-training-data.xlsx export.
 *
 * Run from backend/:  npx tsx scripts/export-module8-training-data.ts
 * (Seed the data first if missing:  npx tsx scripts/seed-module8-bundles-demo.ts)
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import ExcelJS from "exceljs";
import { prisma } from "../src/lib/prisma.ts";

const DEMO_EMAIL = "demo-m8@tijara.test";

async function main() {
  const user = await prisma.user.findUnique({
    where: { email: DEMO_EMAIL },
    include: { retailer: true },
  });
  if (!user?.retailer) {
    console.error(
      `No ${DEMO_EMAIL} retailer found. Seed it first:\n` +
        `  npx tsx scripts/seed-module8-bundles-demo.ts`,
    );
    await prisma.$disconnect();
    process.exit(1);
  }
  const retailerId = user.retailer.retailer_id;

  const orders = await prisma.order.findMany({
    where: { retailer_id: retailerId, order_status: "CONFIRMED" },
    orderBy: { created_at: "asc" },
    include: {
      order_items: { include: { product: { select: { product_name: true } } } },
    },
  });

  const d = (dt: Date) => dt.toISOString().slice(0, 10);

  // ---- Sheet data -----------------------------------------------------------
  interface ItemRow {
    order_id: string;
    order_date: string;
    product_id: string;
    product_name: string;
    quantity: number;
    unit_price: number;
    line_total: number;
  }
  const itemRows: ItemRow[] = [];
  const baskets: {
    order_id: string;
    order_date: string;
    item_count: number;
    products: string;
  }[] = [];

  // Co-purchase counts + per-product counts (the Apriori signal).
  const pairCount = new Map<string, number>();
  const pairNames = new Map<string, [string, string]>();
  const productOrders = new Map<string, number>();
  const productUnits = new Map<string, number>();
  const nameById = new Map<string, string>();

  for (const o of orders) {
    const distinct = new Map<string, string>(); // product_id -> name (basket = set)
    for (const it of o.order_items) {
      const name = it.product?.product_name ?? it.product_id;
      nameById.set(it.product_id, name);
      itemRows.push({
        order_id: o.order_id,
        order_date: d(o.created_at),
        product_id: it.product_id,
        product_name: name,
        quantity: it.quantity,
        unit_price: Number(it.unit_price),
        line_total: Number(it.line_total),
      });
      distinct.set(it.product_id, name);
      productUnits.set(
        it.product_id,
        (productUnits.get(it.product_id) ?? 0) + it.quantity,
      );
    }
    const ids = [...distinct.keys()].sort();
    baskets.push({
      order_id: o.order_id,
      order_date: d(o.created_at),
      item_count: ids.length,
      products: ids.map((id) => distinct.get(id)!).join(", "),
    });
    for (const id of ids) {
      productOrders.set(id, (productOrders.get(id) ?? 0) + 1);
    }
    // Unordered pairs within the basket.
    for (let i = 0; i < ids.length; i++) {
      for (let j = i + 1; j < ids.length; j++) {
        const key = `${ids[i]}|${ids[j]}`;
        pairCount.set(key, (pairCount.get(key) ?? 0) + 1);
        pairNames.set(key, [distinct.get(ids[i])!, distinct.get(ids[j])!]);
      }
    }
  }

  // ---- Workbook -------------------------------------------------------------
  const wb = new ExcelJS.Workbook();
  wb.creator = "Tijara Module 8 training-data export";
  wb.created = new Date();
  const bold = (ws: ExcelJS.Worksheet) => (ws.getRow(1).font = { bold: true });

  const items = wb.addWorksheet("Order Items");
  items.columns = [
    { header: "order_id", key: "order_id", width: 40 },
    { header: "order_date", key: "order_date", width: 14 },
    { header: "product_id", key: "product_id", width: 40 },
    { header: "product_name", key: "product_name", width: 22 },
    { header: "quantity", key: "quantity", width: 10 },
    { header: "unit_price", key: "unit_price", width: 12 },
    { header: "line_total", key: "line_total", width: 12 },
  ];
  bold(items);
  itemRows.forEach((r) => items.addRow(r));

  const bk = wb.addWorksheet("Baskets");
  bk.columns = [
    { header: "order_id", key: "order_id", width: 40 },
    { header: "order_date", key: "order_date", width: 14 },
    { header: "item_count", key: "item_count", width: 12 },
    { header: "products (Apriori transaction)", key: "products", width: 60 },
  ];
  bold(bk);
  baskets.forEach((r) => bk.addRow(r));

  const pairs = wb.addWorksheet("Co-purchase Pairs");
  pairs.columns = [
    { header: "product_a", key: "a", width: 22 },
    { header: "product_b", key: "b", width: 22 },
    { header: "orders_bought_together", key: "n", width: 22 },
  ];
  bold(pairs);
  [...pairCount.entries()]
    .sort((x, y) => y[1] - x[1])
    .forEach(([key, n]) => {
      const [a, b] = pairNames.get(key)!;
      pairs.addRow({ a, b, n });
    });

  const totals = wb.addWorksheet("Product Totals");
  totals.columns = [
    { header: "product_id", key: "product_id", width: 40 },
    { header: "product_name", key: "product_name", width: 22 },
    { header: "orders_containing", key: "orders", width: 18 },
    { header: "total_units", key: "units", width: 14 },
  ];
  bold(totals);
  [...nameById.keys()]
    .sort((a, b) => (productOrders.get(b) ?? 0) - (productOrders.get(a) ?? 0))
    .forEach((id) =>
      totals.addRow({
        product_id: id,
        product_name: nameById.get(id),
        orders: productOrders.get(id) ?? 0,
        units: productUnits.get(id) ?? 0,
      }),
    );

  const outDir = path.resolve(fileURLToPath(import.meta.url), "../../seed-data");
  fs.mkdirSync(outDir, { recursive: true });
  const outPath = path.join(outDir, "module8-copurchase-training-data.xlsx");
  await wb.xlsx.writeFile(outPath);

  console.log(`Exported Module 8 Apriori training data -> ${outPath}`);
  console.log(
    `  ${orders.length} confirmed orders, ${itemRows.length} order-item rows, ` +
      `${baskets.filter((b) => b.item_count >= 2).length} multi-item baskets, ` +
      `${pairCount.size} distinct co-purchase pairs.`,
  );
  await prisma.$disconnect();
}

main().catch(async (err) => {
  console.error(err);
  await prisma.$disconnect();
  process.exit(1);
});
