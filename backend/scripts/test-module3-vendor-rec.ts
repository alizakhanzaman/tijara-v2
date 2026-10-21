/**
 * Module 3 (FE-6 AI vendor recommendation + FE-7 override) smoke test.
 *
 * Two layers, mirroring test-module9:
 *   OFFLINE (no ai-service) — drive the service directly:
 *     [A] No-vendor path: a product with no active vendor offer returns
 *         generated:false (no ai-service call).
 *     [B] Tenant isolation: generate/override/get across retailers -> 404.
 *     [C] Override (FE-7): a seeded recommendation can be overridden with an
 *         owned active vendor (is_overridden + overridden_vendor_id set), while a
 *         non-owned vendor or non-owned recommendation -> 404.
 *
 *   GENERATION (needs the ai-service at AI_SERVICE_URL, AI_STUB_MODE=true — no
 *   Gemini key needed):
 *     [D] Generate: picks the best-composite vendor (tie-break shorter delivery)
 *         among those that stock the product, persists a VendorRecommendation with
 *         a justification citing the real figures.
 *     [E] Regenerate replaces the prior recommendation (snapshot) and clears an
 *         earlier override.
 *   These blocks SKIP if the service is down.
 *
 * Run from backend/ (start the ai-service first, AI_STUB_MODE=true):
 *   AI_SERVICE_URL=http://127.0.0.1:8000 npx tsx scripts/test-module3-vendor-rec.ts
 */
async function main() {
  if (!process.env.AI_SERVICE_URL)
    process.env.AI_SERVICE_URL = "http://127.0.0.1:8000";
  const AI = process.env.AI_SERVICE_URL;
  let serviceUp = false;
  try {
    serviceUp = (await fetch(`${AI}/health`)).ok;
  } catch {
    serviceUp = false;
  }

  const { prisma } = await import("../src/lib/prisma.ts");
  const { AppError } = await import("../src/utils/AppError.ts");
  const svc = await import(
    "../src/modules/vendor/vendorRecommendation.service.ts"
  );

  const stamp = Date.now();
  let failures = 0;
  let skipped = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };
  const skip = (name: string, why: string) => {
    console.log(`  SKIP: ${name} -> ${why}`);
    skipped += 1;
  };
  const expect404 = async (fn: () => Promise<unknown>): Promise<boolean> => {
    try {
      await fn();
      return false;
    } catch (err) {
      return err instanceof AppError && err.statusCode === 404;
    }
  };

  const userIds: string[] = [];
  const retailerIds: string[] = [];
  async function seedRetailer(tag: string) {
    const u = await prisma.user.create({
      data: {
        email: `m3rec-${tag}-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: `M3 ${tag}`,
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
    stock: number,
    threshold: number,
  ) =>
    prisma.product.create({
      data: {
        retailer_id: retailerId,
        product_name: name,
        category: "grocery",
        description: `${name} desc`,
        sku: `M3REC-${name}-${retailerId.slice(0, 6)}-${stamp}`,
        price: 100,
        stock_quantity: stock,
        low_stock_threshold: threshold,
      },
    });
  const mkVendor = (retailerId: string, name: string, score: number) =>
    prisma.vendor.create({
      data: {
        retailer_id: retailerId,
        vendor_name: name,
        contact_email: `${name}@x.com`,
        contact_phone: "0300",
        product_categories: "grocery",
        composite_score: score,
      },
    });
  const linkOffer = (
    vendorId: string,
    productId: string,
    price: number,
    quality: number,
    delivery: number,
  ) =>
    prisma.vendorProduct.create({
      data: {
        vendor_id: vendorId,
        product_id: productId,
        unit_price: price,
        quality_rating: quality,
        delivery_days: delivery,
      },
    });

  try {
    const r1 = await seedRetailer("r1");
    const r2 = await seedRetailer("r2");

    // ---- [A] OFFLINE — no-vendor path ------------------------------------
    const orphanProduct = await mkProduct(r1, "Orphan", 3, 10);
    const noVendor = await svc.generateRecommendation(r1, {
      product_id: orphanProduct.product_id,
    });
    check("[A] no-vendor product -> generated:false", noVendor.generated === false);
    check(
      "[A] reason mentions no active vendor",
      noVendor.generated === false && /no active vendor/i.test(noVendor.reason),
    );

    // ---- [B] OFFLINE — tenant isolation ----------------------------------
    check(
      "[B] generate for another tenant's product -> 404",
      await expect404(() =>
        svc.generateRecommendation(r2, { product_id: orphanProduct.product_id }),
      ),
    );

    // ---- [C] OFFLINE — override (FE-7) -----------------------------------
    // Seed a recommendation row directly (no ai-service needed for override).
    const cProduct = await mkProduct(r1, "COverride", 5, 10);
    const cVendorA = await mkVendor(r1, "COverrideA", 70);
    const cVendorB = await mkVendor(r1, "COverrideB", 50);
    const seededRec = await prisma.vendorRecommendation.create({
      data: {
        retailer_id: r1,
        product_id: cProduct.product_id,
        vendor_id: cVendorA.vendor_id,
        justification: "seeded",
      },
    });
    // Override with an owned active vendor.
    const overridden = await svc.overrideRecommendation(r1, seededRec.recommendation_id, {
      vendor_id: cVendorB.vendor_id,
    });
    check("[C] override sets is_overridden", overridden!.is_overridden === true);
    check(
      "[C] override sets overridden_vendor_id",
      overridden!.overridden_vendor_id === cVendorB.vendor_id,
    );
    check(
      "[C] original AI vendor_id preserved (audit trail)",
      overridden!.vendor_id === cVendorA.vendor_id,
    );
    // Override with a vendor that isn't the retailer's -> 404.
    const r2Vendor = await mkVendor(r2, "R2Vendor", 90);
    check(
      "[C] override with non-owned vendor -> 404",
      await expect404(() =>
        svc.overrideRecommendation(r1, seededRec.recommendation_id, {
          vendor_id: r2Vendor.vendor_id,
        }),
      ),
    );
    // Override another tenant's recommendation -> 404.
    check(
      "[C] override non-owned recommendation -> 404",
      await expect404(() =>
        svc.overrideRecommendation(r2, seededRec.recommendation_id, {
          vendor_id: r2Vendor.vendor_id,
        }),
      ),
    );

    // ---- [D]/[E] GENERATION (need ai-service) ----------------------------
    if (!serviceUp) {
      skip("[D] generate picks best vendor", `ai-service down at ${AI}`);
      skip("[E] regenerate replaces + clears override", `ai-service down at ${AI}`);
    } else {
      // Low stock (urgent). Three vendors stock it:
      //   V1 score 80, delivery 3 | V2 score 60, delivery 1 | V3 score 80, delivery 1
      // Best score is a tie 80 (V1,V3); tie-break shorter delivery -> V3 wins.
      const gProduct = await mkProduct(r1, "GenProd", 3, 10);
      const v1 = await mkVendor(r1, "GenV1", 80);
      const v2 = await mkVendor(r1, "GenV2", 60);
      const v3 = await mkVendor(r1, "GenV3", 80);
      await linkOffer(v1.vendor_id, gProduct.product_id, 100, 4.5, 3);
      await linkOffer(v2.vendor_id, gProduct.product_id, 90, 4.0, 1);
      await linkOffer(v3.vendor_id, gProduct.product_id, 95, 4.2, 1);

      const gen = await svc.generateRecommendation(r1, {
        product_id: gProduct.product_id,
      });
      check("[D] generate -> generated:true", gen.generated === true);
      if (gen.generated) {
        check("[D] candidate_count = 3", gen.candidate_count === 3);
        check(
          "[D] winner is V3 (tie-break shorter delivery)",
          gen.recommendation!.vendor.vendor_id === v3.vendor_id,
          `got ${gen.recommendation!.vendor.vendor_id}`,
        );
        check(
          "[D] ranked[0] is V3",
          gen.ranked[0].vendor_id === v3.vendor_id,
        );
        check(
          "[D] justification is non-empty and names the vendor",
          gen.recommendation!.justification.length > 0 &&
            gen.recommendation!.justification.includes("GenV3"),
          gen.recommendation!.justification,
        );
        check("[D] not overridden initially", gen.recommendation!.is_overridden === false);
        // Exactly one recommendation row persisted for this product.
        const rows = await prisma.vendorRecommendation.count({
          where: { retailer_id: r1, product_id: gProduct.product_id },
        });
        check("[D] exactly one recommendation persisted", rows === 1);

        // Override it, then regenerate — the snapshot must replace it and the
        // override must be gone (fresh row).
        await svc.overrideRecommendation(r1, gen.recommendation!.recommendation_id, {
          vendor_id: v2.vendor_id,
        });
        const regen = await svc.generateRecommendation(r1, {
          product_id: gProduct.product_id,
        });
        check("[E] regenerate -> generated:true", regen.generated === true);
        const rows2 = await prisma.vendorRecommendation.findMany({
          where: { retailer_id: r1, product_id: gProduct.product_id },
        });
        check("[E] still exactly one row after regenerate", rows2.length === 1);
        check(
          "[E] regenerated row is not overridden (override cleared)",
          rows2[0].is_overridden === false && rows2[0].overridden_vendor_id === null,
        );

        // list returns it with includes.
        const listed = await svc.listRecommendations(r1);
        check(
          "[E] list includes the recommendation with product+vendor joins",
          listed.recommendations.some(
            (r) =>
              r.product_id === gProduct.product_id &&
              r.product.product_name === "GenProd" &&
              r.vendor.vendor_name.startsWith("GenV"),
          ),
        );
      }
    }
  } finally {
    await prisma.vendorRecommendation.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.vendorProduct.deleteMany({ where: { vendor: { retailer_id: { in: retailerIds } } } });
    await prisma.vendor.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.product.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.retailer.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.user.deleteMany({ where: { user_id: { in: userIds } } });
    await prisma.$disconnect();
  }

  console.log(
    `\n${failures === 0 ? "ALL PASS" : `${failures} FAILURE(S)`}${skipped ? ` (${skipped} skipped)` : ""}`,
  );
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
