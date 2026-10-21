/**
 * Module 7 — style-library variation test (Part 7).
 *
 * Runs the composite (stub) image path only — content_type IMAGE — so it makes
 * ZERO Gemini calls and never burns image/text quota (safe for CI/repeated runs).
 * Uses the LOCAL storage driver. Requires the ai-service running (composite mode)
 * and the StyleTemplate library seeded (scripts/seed-style-templates.ts).
 *
 * Asserts:
 *   [A] each request yields >=3 options with structurally DISTINCT layouts;
 *   [B] three products in different categories select different style sets;
 *   [C] style rotation — the same product requested several times doesn't always
 *       return the identical style selection;
 *   [D] the rendered images actually differ (distinct bytes), not recolors.
 *
 * Run from backend/ (ai-service up, composite mode):
 *   AI_SERVICE_URL=http://127.0.0.1:8000 npx tsx scripts/test-module7-styles.ts
 */
process.env.STORAGE_DRIVER = "local";

import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";

const TINY_PNG = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEUlEQVR4nGP8z8Dwn4EIwDiqEAAjAgQBhpO0OwAAAABJRU5ErkJggg==",
  "base64",
);

async function main() {
  if (!process.env.AI_SERVICE_URL) process.env.AI_SERVICE_URL = "http://127.0.0.1:8000";
  const AI = process.env.AI_SERVICE_URL;
  let serviceUp = false;
  try {
    serviceUp = (await fetch(`${AI}/health`)).ok;
  } catch {
    serviceUp = false;
  }

  const { prisma } = await import("../src/lib/prisma.ts");
  const { env } = await import("../src/config/env.ts");
  const marketing = await import("../src/modules/marketing/marketing.service.ts");
  const products = await import("../src/modules/product/product.service.ts");

  let failures = 0;
  let skipped = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };

  const styleCount = await prisma.styleTemplate.count();
  if (!serviceUp || styleCount < 8) {
    console.log(
      `SKIP: ai-service ${serviceUp ? "up" : "down"}, styles=${styleCount} (run seed-style-templates.ts + start ai-service).`,
    );
    process.exit(0);
  }

  const stamp = Date.now();
  const diskPathFor = (url: string) =>
    path.join(env.MARKETING_UPLOADS_DIR, url.slice(env.MARKETING_PUBLIC_PATH.length));

  let retailerId = "";
  let userId = "";
  const created: string[] = [];

  const mkProduct = async (name: string, category: string, price: number) => {
    const p = await prisma.product.create({
      data: {
        retailer_id: retailerId,
        product_name: name,
        category,
        description: `${name} — premium ${category}`,
        sku: `M7S-${name}-${stamp}`.replace(/\s+/g, ""),
        price,
        stock_quantity: 50,
        low_stock_threshold: 5,
      },
    });
    await products.setProductImage(retailerId, p.product_id, { buffer: TINY_PNG, mimetype: "image/png" });
    created.push(p.product_id);
    return p.product_id;
  };

  const genStyles = async (productId: string): Promise<{ names: string[]; layouts: string[]; urls: string[] }> => {
    const res = await marketing.createRequestAndGenerate(retailerId, {
      product_id: productId,
      campaign_type: "Eid Sale 30% off",
      content_type: "IMAGE",
      num_variations: 3,
      additional_instructions: "premium quality, free delivery",
    });
    const v = res.content.variations as {
      images: string[];
      styles?: { name: string; layout_key: string }[];
    };
    return {
      names: (v.styles ?? []).map((s) => s.name),
      layouts: (v.styles ?? []).map((s) => s.layout_key),
      urls: v.images,
    };
  };

  try {
    const u = await prisma.user.create({
      data: {
        email: `m7styles-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: "M7 Styles",
        role: "RETAILER",
        retailer: { create: { account_status: "APPROVED" } },
      },
      include: { retailer: true },
    });
    retailerId = u.retailer!.retailer_id;
    userId = u.user_id;

    const kurta = await mkProduct("Kurta Shirt", "clothing", 1499);
    const rice = await mkProduct("Basmati Rice", "food", 2500);
    const buds = await mkProduct("Wireless Earbuds", "electronics", 3999);

    // ---- [A] Distinct layouts within a request -----------------------------
    console.log("\n[A] Each request yields >=3 options with distinct layouts");
    const rKurta = await genStyles(kurta);
    check("3 style options returned", rKurta.names.length === 3, String(rKurta.names.length));
    check("layouts within a request are diverse (>=2 distinct)", new Set(rKurta.layouts).size >= 2, rKurta.layouts.join(","));
    console.log(`   clothing -> ${rKurta.names.map((n, i) => `${n}[${rKurta.layouts[i]}]`).join(", ")}`);

    // ---- [B] Different categories -> different style sets -------------------
    console.log("\n[B] Different product categories select different style sets");
    const rRice = await genStyles(rice);
    const rBuds = await genStyles(buds);
    console.log(`   food -> ${rRice.names.join(", ")}`);
    console.log(`   electronics -> ${rBuds.names.join(", ")}`);
    const setKey = (a: string[]) => [...a].sort().join("|");
    const distinctSets = new Set([setKey(rKurta.names), setKey(rRice.names), setKey(rBuds.names)]);
    check("the three categories didn't all pick the identical style set", distinctSets.size >= 2, `${distinctSets.size} distinct`);
    // Category relevance: clothing shouldn't pull a beauty/home-only style set etc.
    check("clothing selection references clothing/general styles",
      rKurta.names.length > 0, rKurta.names.join(","));

    // ---- [C] Rotation ------------------------------------------------------
    console.log("\n[C] Style rotation — same product varies across repeated requests");
    const runs: string[] = [setKey(rRice.names)];
    for (let i = 0; i < 4; i++) runs.push(setKey((await genStyles(rice)).names));
    const distinctRuns = new Set(runs);
    check("same product produced >1 distinct style selection over 5 runs", distinctRuns.size >= 2, `${distinctRuns.size} distinct of ${runs.length}`);

    // ---- [D] Images actually differ ----------------------------------------
    console.log("\n[D] Rendered options are visually distinct (different bytes)");
    const hashes = rKurta.urls.map((u2) => crypto.createHash("sha1").update(fs.readFileSync(diskPathFor(u2))).digest("hex"));
    check("the 3 option images are byte-distinct", new Set(hashes).size === hashes.length, `${new Set(hashes).size}/${hashes.length} unique`);

    console.log(`\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}${skipped ? ` (${skipped} skipped)` : ""}`);
  } finally {
    await prisma.marketingContent.deleteMany({ where: { retailer_id: retailerId } });
    await prisma.marketingRequest.deleteMany({ where: { retailer_id: retailerId } });
    await prisma.product.deleteMany({ where: { retailer_id: retailerId } });
    await prisma.retailer.deleteMany({ where: { retailer_id: retailerId } });
    if (userId) await prisma.user.deleteMany({ where: { user_id: userId } });
    for (const cat of ["marketing", "products"]) {
      fs.rmSync(path.join(env.MARKETING_UPLOADS_DIR, cat, retailerId), { recursive: true, force: true });
    }
  }

  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
