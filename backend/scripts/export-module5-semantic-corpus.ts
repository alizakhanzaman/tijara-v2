/**
 * Exports the Module 5 (AI order agent) semantic-matching corpus to Excel.
 *
 * Tier-2 product matching embeds a per-retailer FAISS index whose "training"
 * corpus is, per product, the text `product_name + description + keywords` joined
 * (see matching.service.ts rebuildSemanticIndex). Tier-1 matching uses the
 * Gemini-generated `ProductKeywordMapping` (EN / Urdu / Roman-Urdu synonyms +
 * misspellings). This script exports both for the demo-m5m6 retailer:
 *
 *   • "Semantic Corpus"  — one row per product: the exact text embedded into FAISS
 *   • "Keyword Mappings" — the Gemini-generated tier-1 keyword sets
 *
 * NOTE: this is not a "trained model on a sample set" like Apriori/ARIMA — FAISS
 * embeds the LIVE catalog. It's exported here as the data that feeds the semantic
 * index. Gemini keyword generation is quota-limited, so only some products have a
 * keyword mapping; the corpus (name + description) exists for every product.
 *
 * Output: backend/seed-data/module5-semantic-catalog-corpus.xlsx (regenerated
 * each run). Run from backend/:  npx tsx scripts/export-module5-semantic-corpus.ts
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import ExcelJS from "exceljs";
import { prisma } from "../src/lib/prisma.ts";

const DEMO_EMAIL = "demo-m5m6@tijara.test";

async function main() {
  const user = await prisma.user.findUnique({
    where: { email: DEMO_EMAIL },
    include: { retailer: true },
  });
  if (!user?.retailer) {
    console.error(`No ${DEMO_EMAIL} retailer found. Seed it first:\n  npx tsx scripts/seed-module5-6-demo.ts`);
    await prisma.$disconnect();
    process.exit(1);
  }
  const retailerId = user.retailer.retailer_id;

  const products = await prisma.product.findMany({
    where: { retailer_id: retailerId, is_active: true },
    select: {
      product_id: true,
      product_name: true,
      category: true,
      description: true,
    },
    orderBy: { product_name: "asc" },
  });

  const mappings = await prisma.productKeywordMapping.findMany({
    where: { retailer_id: retailerId },
    select: {
      product_id: true,
      keywords: true,
      language: true,
      generated_at: true,
    },
  });
  const kwById = new Map<string, string[]>();
  const langById = new Map<string, string>();
  const genById = new Map<string, Date>();
  for (const m of mappings) {
    const kws = Array.isArray(m.keywords)
      ? (m.keywords as unknown[]).map(String)
      : [];
    kwById.set(m.product_id, kws);
    langById.set(m.product_id, m.language);
    genById.set(m.product_id, m.generated_at);
  }

  const wb = new ExcelJS.Workbook();
  wb.creator = "Tijara Module 5 semantic-corpus export";
  wb.created = new Date();
  const bold = (ws: ExcelJS.Worksheet) => (ws.getRow(1).font = { bold: true });

  const corpus = wb.addWorksheet("Semantic Corpus");
  corpus.columns = [
    { header: "product_id", key: "product_id", width: 40 },
    { header: "product_name", key: "product_name", width: 24 },
    { header: "category", key: "category", width: 16 },
    { header: "description", key: "description", width: 40 },
    { header: "embedding_text (FAISS input)", key: "text", width: 70 },
    { header: "has_keywords", key: "has_kw", width: 13 },
  ];
  bold(corpus);
  for (const p of products) {
    const kws = kwById.get(p.product_id) ?? [];
    corpus.addRow({
      product_id: p.product_id,
      product_name: p.product_name,
      category: p.category,
      description: p.description,
      // Exactly what matching.service embeds: name + description + keywords.
      text: [p.product_name, p.description, ...kws].join(" "),
      has_kw: kws.length > 0 ? "yes" : "no",
    });
  }

  const kw = wb.addWorksheet("Keyword Mappings");
  kw.columns = [
    { header: "product_id", key: "product_id", width: 40 },
    { header: "product_name", key: "product_name", width: 24 },
    { header: "language", key: "language", width: 12 },
    { header: "keyword_count", key: "count", width: 14 },
    { header: "keywords (tier-1 synonyms)", key: "keywords", width: 80 },
    { header: "generated_at", key: "generated_at", width: 22 },
  ];
  bold(kw);
  const nameById = new Map(products.map((p) => [p.product_id, p.product_name]));
  for (const m of mappings) {
    const kws = kwById.get(m.product_id) ?? [];
    kw.addRow({
      product_id: m.product_id,
      product_name: nameById.get(m.product_id) ?? "(unknown)",
      language: m.language,
      count: kws.length,
      keywords: kws.join(", "),
      generated_at: genById.get(m.product_id)?.toISOString() ?? "",
    });
  }

  const outDir = path.resolve(fileURLToPath(import.meta.url), "../../seed-data");
  fs.mkdirSync(outDir, { recursive: true });
  const outPath = path.join(outDir, "module5-semantic-catalog-corpus.xlsx");
  await wb.xlsx.writeFile(outPath);

  console.log(`Exported Module 5 semantic corpus -> ${outPath}`);
  console.log(
    `  ${products.length} products in the corpus; ${mappings.length} with ` +
      `Gemini keyword mappings (rest embed on name + description only).`,
  );
  await prisma.$disconnect();
}

main().catch(async (err) => {
  console.error(err);
  await prisma.$disconnect();
  process.exit(1);
});
