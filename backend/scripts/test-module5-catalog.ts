/**
 * Module 5 — "share catalog". Fully OFFLINE (no ai-service, local storage driver):
 * detection, assembly, text formatting, threshold routing, and PDF generation are
 * all deterministic.
 *
 *   [A] isCatalogRequest — catalog phrases detected; orders/availability are not.
 *   [B] assembleCatalog + formatCatalogText — active products (effective price +
 *       stock), active bundles, applied promotions; combined count.
 *   [C] Threshold routing — small catalog → text reply (no document); large catalog
 *       → a PDF document (one-per-retailer file, valid %PDF, storage bounded).
 *
 * Run from backend/:  npx tsx scripts/test-module5-catalog.ts
 */
process.env.STORAGE_DRIVER = "local"; // never touch Cloudinary in tests
process.env.CATALOG_TEXT_MAX_ITEMS = "4"; // small threshold so we exercise both paths

import fs from "node:fs";
import path from "node:path";

async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const { env } = await import("../src/config/env.ts");
  const catalog = await import("../src/modules/agent/catalog.service.ts");
  const { buildCatalogTurn } = await import("../src/modules/agent/agent.service.ts");
  const { applyPromotion } = await import("../src/modules/promotion/promotion.service.ts");

  const stamp = Date.now();
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };

  const retailers: { id: string; userId: string }[] = [];
  async function seedRetailer(tag: string, businessName: string) {
    const u = await prisma.user.create({
      data: {
        email: `m5cat-${tag}-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: `M5CAT ${tag}`,
        role: "RETAILER",
        retailer: {
          create: {
            account_status: "APPROVED",
            profile: { create: { business_name: businessName, business_type: "Kiryana", operating_hours: "9-9", city: "Lahore", phone_number: "0300" } },
          },
        },
      },
      include: { retailer: true },
    });
    retailers.push({ id: u.retailer!.retailer_id, userId: u.user_id });
    return u.retailer!.retailer_id;
  }
  const mkProduct = (retailerId: string, name: string, price: number, stock: number) =>
    prisma.product.create({
      data: {
        retailer_id: retailerId, product_name: name, category: "grocery", description: name,
        sku: `M5CAT-${name}-${retailerId.slice(0, 6)}-${stamp}`, price, stock_quantity: stock, low_stock_threshold: 2,
      },
    });

  try {
    // ---- [A] isCatalogRequest ------------------------------------------
    console.log("\n[A] isCatalogRequest detection");
    for (const yes of ["send me your catalog", "what do you sell", "menu bhejo", "list bhejo", "price list", "show me your products", "kya kya hai", "share catalog"]) {
      check(`'${yes}' → catalog request`, catalog.isCatalogRequest(yes), yes);
    }
    for (const no of ["2 sugar", "can i have 1 oil", "hello", "do you have rice", "yes", "add the bundle"]) {
      check(`'${no}' → NOT a catalog request`, !catalog.isCatalogRequest(no), no);
    }

    // ---- [B] assembleCatalog + formatCatalogText -----------------------
    console.log("\n[B] assembleCatalog + text formatting (products + bundle + promo)");
    const R = await seedRetailer("a", "Demo Kiryana");
    const rice = await mkProduct(R, "Rice", 100, 20);
    const oil = await mkProduct(R, "Oil", 60, 0); // out of stock
    const sugar = await mkProduct(R, "Sugar", 50, 10);
    await prisma.bundle.create({ data: { retailer_id: R, bundle_name: "Rice+Oil Combo", bundle_price: 128, source: "MANUAL", is_active: true, bundle_items: { create: [{ product_id: rice.product_id, quantity: 1 }, { product_id: oil.product_id, quantity: 1 }] } } });
    const promoSug = await prisma.promotionSuggestion.create({ data: { retailer_id: R, product_id: sugar.product_id, suggestion_type: "DISCOUNT", suggested_discount: 20, rationale: "t" } });
    await applyPromotion(R, promoSug.suggestion_id, { duration_days: 7 }); // Sugar 50 → 40

    const cat = await catalog.assembleCatalog(R);
    check("count = 3 products + 1 bundle + 1 promo = 5", cat.count === 5, String(cat.count));
    check("shop name from profile", cat.shop_name === "Demo Kiryana", cat.shop_name);
    check("Oil marked out of stock", cat.products.find((p) => p.name === "Oil")?.in_stock === false);
    check("Sugar shows effective discounted price 40", cat.products.find((p) => p.name === "Sugar")?.price === "40", cat.products.find((p) => p.name === "Sugar")?.price);
    check("Sugar carries discount_percent 20", cat.products.find((p) => p.name === "Sugar")?.discount_percent === 20);
    check("bundle present with saving", cat.bundles.length === 1 && cat.bundles[0].saving_percent === 20, JSON.stringify(cat.bundles));
    check("applied promo present", cat.promos.length === 1 && cat.promos[0].name === "Sugar");

    const text = catalog.formatCatalogText(cat);
    check("text has the shop header", /Demo Kiryana/.test(text));
    check("text has a Deals section", /Deals/.test(text) && /Rice\+Oil Combo/.test(text));
    check("text shows the promo discount", /20% OFF Sugar/.test(text), text);
    check("text lists products with stock marks", /Rice/.test(text) && /out of stock/.test(text));

    // ---- [C] Threshold routing -----------------------------------------
    console.log("\n[C] Threshold routing (text under, PDF over)");
    // A second retailer with only 2 products → text path (no document).
    const RT = await seedRetailer("b", "Small Shop");
    await mkProduct(RT, "Salt", 20, 10);
    await mkProduct(RT, "Chai", 200, 10);
    const smallTurn = await buildCatalogTurn(RT);
    check("small catalog (2 ≤ 4) → text, no document", smallTurn.document === undefined && /Small Shop/.test(smallTurn.replyText), JSON.stringify(smallTurn.document));

    // Retailer R has count 5 (> 4) → PDF document.
    const bigTurn = await buildCatalogTurn(R);
    check("large catalog (5 > 4) → a document is attached", bigTurn.document != null, JSON.stringify(bigTurn.document));
    check("reply text mentions the attached PDF", /attached PDF/i.test(bigTurn.replyText), bigTurn.replyText);
    // The local driver writes a single fixed file per retailer → bounded storage.
    const pdfPath = path.join(env.MARKETING_UPLOADS_DIR, "catalog", R, "catalog.pdf");
    check("PDF written to the fixed per-retailer slot", fs.existsSync(pdfPath), pdfPath);
    if (fs.existsSync(pdfPath)) {
      const head = fs.readFileSync(pdfPath).subarray(0, 5).toString("latin1");
      check("file is a valid PDF (%PDF header)", head.startsWith("%PDF"), head);
      // Re-generate → same slot overwritten (still exactly one file).
      await buildCatalogTurn(R);
      const files = fs.readdirSync(path.join(env.MARKETING_UPLOADS_DIR, "catalog", R));
      check("re-share overwrites in place (one file per retailer)", files.length === 1, files.join(","));
    }

    console.log(`\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}`);
  } finally {
    for (const r of retailers) {
      await prisma.bundleItem.deleteMany({ where: { bundle: { retailer_id: r.id } } });
      await prisma.bundle.deleteMany({ where: { retailer_id: r.id } });
      await prisma.promotionSuggestion.deleteMany({ where: { retailer_id: r.id } });
      await prisma.product.deleteMany({ where: { retailer_id: r.id } });
      await prisma.retailerProfile.deleteMany({ where: { retailer_id: r.id } });
      await prisma.retailer.deleteMany({ where: { retailer_id: r.id } });
      await prisma.user.deleteMany({ where: { user_id: r.userId } });
      // Remove the on-disk catalog PDF written by the local driver.
      try {
        const { env } = await import("../src/config/env.ts");
        fs.rmSync(path.join(env.MARKETING_UPLOADS_DIR, "catalog", r.id), { recursive: true, force: true });
      } catch { /* ignore */ }
    }
  }

  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
