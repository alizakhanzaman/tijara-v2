/**
 * Module 8 (Bundling & Promotion Optimizer) smoke test.
 *
 * Two layers:
 *   OFFLINE (no ai-service) — drive the services directly:
 *     [A] Manual bundle CRUD (create with items, update, add/remove items,
 *         duplicate 409, last-item guard, soft-delete + reactivate).
 *     [B] Tenant isolation (retailer B can't see/touch A's bundle or use A's
 *         products; another tenant can't approve/reject A's suggestion).
 *     [C] Promotion suggestions — underperformer detection over seeded sales
 *         (velocity vs. catalog median), discount %/rationale sanity, the
 *         "no sales" insufficient-data guard, ProductPerformance population,
 *         mark-acted-upon + regenerate-preserves-history.
 *
 *   GENERATION (needs the ai-service at AI_SERVICE_URL — Apriori is pure ML, no
 *   Gemini, so no key/quota needed) — drive suggestion.service.ts end to end:
 *     [D] Seed realistic co-purchase orders, verify Apriori surfaces the expected
 *         bundles (persisted AI_GENERATED, inactive, priced, with metrics),
 *         approve/reject, dedupe on re-run, and the <15-order insufficient path.
 *   These blocks SKIP if the service is down.
 *
 * Run from backend/ (start the ai-service first — no key needed):
 *   AI_SERVICE_URL=http://127.0.0.1:8000 npx tsx scripts/test-module8.ts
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
  const bundleService = await import("../src/modules/bundle/bundle.service.ts");
  const suggestionService = await import(
    "../src/modules/bundle/suggestion.service.ts"
  );
  const promotionService = await import(
    "../src/modules/promotion/promotion.service.ts"
  );
  const { createBundleSchema } = await import(
    "../src/modules/bundle/bundle.validators.ts"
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
  const expectStatus = async (
    status: number,
    fn: () => Promise<unknown>,
  ): Promise<boolean> => {
    try {
      await fn();
      return false;
    } catch (err) {
      return err instanceof AppError && err.statusCode === status;
    }
  };

  const retailers: { id: string; userId: string }[] = [];
  async function seedRetailer(tag: string) {
    const u = await prisma.user.create({
      data: {
        email: `m8-${tag}-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: `M8 ${tag}`,
        role: "RETAILER",
        retailer: { create: { account_status: "APPROVED" } },
      },
      include: { retailer: true },
    });
    retailers.push({ id: u.retailer!.retailer_id, userId: u.user_id });
    return u.retailer!.retailer_id;
  }
  const mkProduct = (
    retailerId: string,
    name: string,
    price: number,
    stock = 100,
    threshold = 5,
  ) =>
    prisma.product.create({
      data: {
        retailer_id: retailerId,
        product_name: name,
        category: "grocery",
        description: `${name} desc`,
        sku: `M8-${name}-${retailerId.slice(0, 6)}-${stamp}`,
        price,
        stock_quantity: stock,
        low_stock_threshold: threshold,
      },
    });

  // Each Order needs a Customer + Session + DraftOrder (Phase D FK chain).
  async function makeContext(retailerId: string, ident: string) {
    const customer = await prisma.customer.create({
      data: { retailer_id: retailerId, platform_identifier: ident, platform: "WHATSAPP", display_name: ident },
    });
    const session = await prisma.agentSession.create({
      data: { retailer_id: retailerId, customer_id: customer.customer_id, session_status: "COMPLETED", context_prompt: "t", expires_at: new Date() },
    });
    return { customer_id: customer.customer_id, session_id: session.session_id };
  }
  async function seedOrder(
    retailerId: string,
    ctx: { customer_id: string; session_id: string },
    items: { pid: string; qty: number; unit: number }[],
    status: "CONFIRMED" | "CANCELLED" | "PENDING" = "CONFIRMED",
  ) {
    const draft = await prisma.draftOrder.create({
      data: { retailer_id: retailerId, customer_id: ctx.customer_id, session_id: ctx.session_id, draft_status: "CONFIRMED", draft_content: {}, expires_at: new Date() },
      select: { draft_id: true },
    });
    const total = items.reduce((s, i) => s + i.qty * i.unit, 0);
    return prisma.order.create({
      data: {
        retailer_id: retailerId,
        customer_id: ctx.customer_id,
        session_id: ctx.session_id,
        draft_id: draft.draft_id,
        order_status: status,
        origin_channel: "WHATSAPP",
        total_amount: total,
        order_items: { create: items.map((i) => ({ product_id: i.pid, quantity: i.qty, unit_price: i.unit, line_total: i.qty * i.unit })) },
      },
    });
  }

  try {
    const A = await seedRetailer("a");
    const B = await seedRetailer("b");
    const C = await seedRetailer("c");

    // Retailer A products: co-purchase set (Rice/Sugar/Tea/Oil) + manual-bundle
    // set (Flour/Salt) kept OUT of the AI patterns to avoid dedupe collisions.
    const rice = await mkProduct(A, "Rice", 500);
    const sugar = await mkProduct(A, "Sugar", 250);
    const tea = await mkProduct(A, "Tea", 300);
    const oil = await mkProduct(A, "Oil", 600);
    const flour = await mkProduct(A, "Flour", 200);
    const salt = await mkProduct(A, "Salt", 100);
    const bProd = await mkProduct(B, "BRice", 400);

    // =====================================================================
    // [A] Manual bundle CRUD
    // =====================================================================
    console.log("\n[A] Manual bundle CRUD (source=MANUAL, soft-delete, items)");
    const bundle = await bundleService.createBundle(A, {
      bundle_name: "Flour + Salt Combo",
      bundle_price: 270,
      items: [
        { product_id: flour.product_id, quantity: 2 },
        { product_id: salt.product_id, quantity: 1 },
      ],
    });
    check("created bundle source=MANUAL", bundle.source === "MANUAL");
    check("created bundle is active", bundle.is_active === true);
    check("bundle has 2 items", bundle.bundle_items.length === 2, String(bundle.bundle_items.length));
    check("ai_metadata is null for manual bundle", bundle.ai_metadata === null);

    const got = await bundleService.getBundle(A, bundle.bundle_id);
    check("getBundle returns it with items", got.bundle_items.length === 2);
    const listed = await bundleService.listBundles(A);
    check("listBundles includes the manual bundle", listed.bundles.some((b) => b.bundle_id === bundle.bundle_id));

    const updated = await bundleService.updateBundle(A, bundle.bundle_id, {
      bundle_name: "Flour + Salt Value Pack",
      bundle_price: 250,
    });
    check("update changes name + price", updated.bundle_name === "Flour + Salt Value Pack" && Number(updated.bundle_price) === 250);

    // Add a 3rd item; duplicate rejected 409.
    const withRice = await bundleService.addBundleItem(A, bundle.bundle_id, { product_id: rice.product_id, quantity: 1 });
    check("addBundleItem -> 3 items", withRice.bundle_items.length === 3, String(withRice.bundle_items.length));
    let dup409 = false;
    try {
      await bundleService.addBundleItem(A, bundle.bundle_id, { product_id: rice.product_id, quantity: 1 });
    } catch (err) {
      dup409 = err instanceof AppError && err.statusCode === 409;
    }
    check("duplicate product in bundle -> 409", dup409);

    // Remove the rice item back to 2.
    const riceItem = withRice.bundle_items.find((i) => i.product_id === rice.product_id)!;
    const afterRemove = await bundleService.removeBundleItem(A, bundle.bundle_id, riceItem.bundle_item_id);
    check("removeBundleItem -> 2 items", afterRemove.bundle_items.length === 2);
    // Can't remove down to zero.
    const items2 = afterRemove.bundle_items;
    await bundleService.removeBundleItem(A, bundle.bundle_id, items2[0].bundle_item_id);
    let lastGuard = false;
    const remaining = await bundleService.getBundle(A, bundle.bundle_id);
    try {
      await bundleService.removeBundleItem(A, bundle.bundle_id, remaining.bundle_items[0].bundle_item_id);
    } catch (err) {
      lastGuard = err instanceof AppError && err.statusCode === 400;
    }
    check("removing the last item -> 400 (deactivate instead)", lastGuard);

    // Soft-delete + reactivate.
    await bundleService.deactivateBundle(A, bundle.bundle_id);
    const afterDeactivate = await bundleService.listBundles(A);
    check("deactivated bundle absent from list", !afterDeactivate.bundles.some((b) => b.bundle_id === bundle.bundle_id));
    check("getBundle on deactivated -> 404", await expect404(() => bundleService.getBundle(A, bundle.bundle_id)));
    const reactivated = await bundleService.reactivateBundle(A, bundle.bundle_id);
    check("reactivate restores is_active", reactivated.is_active === true);

    // Validator: duplicate product in the create payload is rejected.
    let payloadDup = false;
    try {
      createBundleSchema.parse({ bundle_name: "x", bundle_price: 10, items: [ { product_id: rice.product_id, quantity: 1 }, { product_id: rice.product_id, quantity: 1 } ] });
    } catch {
      payloadDup = true;
    }
    check("createBundle payload with duplicate product -> validation error", payloadDup);

    // Create referencing another product that isn't owned -> 404.
    check("create bundle with B's product -> 404", await expect404(() => bundleService.createBundle(A, { bundle_name: "x", bundle_price: 10, items: [{ product_id: bProd.product_id, quantity: 1 }] })));

    // =====================================================================
    // [B] Tenant isolation
    // =====================================================================
    console.log("\n[B] Tenant isolation");
    check("B getBundle on A's bundle -> 404", await expect404(() => bundleService.getBundle(B, bundle.bundle_id)));
    check("B updateBundle on A's bundle -> 404", await expect404(() => bundleService.updateBundle(B, bundle.bundle_id, { bundle_price: 1 })));
    check("B deleteBundle on A's bundle -> 404", await expect404(() => bundleService.deactivateBundle(B, bundle.bundle_id)));
    check("B addBundleItem on A's bundle -> 404", await expect404(() => bundleService.addBundleItem(B, bundle.bundle_id, { product_id: bProd.product_id, quantity: 1 })));
    check("B create bundle with A's product -> 404", await expect404(() => bundleService.createBundle(B, { bundle_name: "x", bundle_price: 10, items: [{ product_id: rice.product_id, quantity: 1 }] })));
    const bList = await bundleService.listBundles(B);
    check("B's bundle list doesn't include A's bundle", !bList.bundles.some((b) => b.bundle_id === bundle.bundle_id));

    // =====================================================================
    // [C] Promotion suggestions (offline, rule-based)
    // =====================================================================
    console.log("\n[C] Promotion suggestions — underperformer detection");
    // Retailer C catalog: controlled single-item sales -> exact velocities.
    const cRice = await mkProduct(C, "CRice", 100, 100);
    const cSugar = await mkProduct(C, "CSugar", 100, 100);
    const cTea = await mkProduct(C, "CTea", 100, 100);
    const cOil = await mkProduct(C, "COil", 100, 100);
    const cSalt = await mkProduct(C, "CSalt", 100, 100);
    const cFlour = await mkProduct(C, "CFlour", 100, 50); // stock 50, threshold 5 -> heavily overstocked

    // No sales yet -> insufficient-data guard.
    const noSales = await promotionService.generatePromotions(C, {});
    check("no confirmed sales -> sufficient_data false", noSales.sufficient_data === false);
    check("no-sales reason mentions no sales", (noSales.reason ?? "").includes("No confirmed sales"), noSales.reason);

    // Seed exact unit totals: Rice 40, Sugar 30, Salt 12, Oil 5, Tea 3, Flour 0.
    const ctxC = await makeContext(C, `c-cust-${stamp}`);
    await seedOrder(C, ctxC, [{ pid: cRice.product_id, qty: 40, unit: 100 }]);
    await seedOrder(C, ctxC, [{ pid: cSugar.product_id, qty: 30, unit: 100 }]);
    await seedOrder(C, ctxC, [{ pid: cSalt.product_id, qty: 12, unit: 100 }]);
    await seedOrder(C, ctxC, [{ pid: cOil.product_id, qty: 5, unit: 100 }]);
    await seedOrder(C, ctxC, [{ pid: cTea.product_id, qty: 3, unit: 100 }]);
    // A CANCELLED order for Flour must NOT count as a sale.
    await seedOrder(C, ctxC, [{ pid: cFlour.product_id, qty: 9, unit: 100 }], "CANCELLED");

    const promo = await promotionService.generatePromotions(C, {});
    check("promotions sufficient_data true", promo.sufficient_data === true);
    check("median_units = 8.5", promo.median_units === 8.5, String(promo.median_units));
    check("analyzed 6 products", promo.analyzed === 6, String(promo.analyzed));
    check("summary: 2 top / 2 avg / 2 under", promo.summary?.top_sellers === 2 && promo.summary?.average === 2 && promo.summary?.underperformers === 2, JSON.stringify(promo.summary));
    check("created 2 suggestions", promo.created === 2, String(promo.created));

    const byProduct = new Map(promo.suggestions.map((s) => [s.product_id, s]));
    const flourSug = byProduct.get(cFlour.product_id);
    const teaSug = byProduct.get(cTea.product_id);
    check("Flour flagged CLEARANCE (dead stock)", flourSug?.suggestion_type === "CLEARANCE", JSON.stringify(flourSug));
    check("Flour clearance discount = 40 (heavily overstocked)", flourSug != null && Number(flourSug.suggested_discount) === 40, String(flourSug?.suggested_discount));
    check("Flour rationale cites stock + %", !!flourSug && flourSug.rationale.includes("50 unit") && flourSug.rationale.includes("40%"), flourSug?.rationale);
    check("Tea flagged DISCOUNT (slow mover)", teaSug?.suggestion_type === "DISCOUNT", JSON.stringify(teaSug));
    check("Tea discount in 15..25 band (=18)", teaSug != null && Number(teaSug.suggested_discount) === 18, String(teaSug?.suggested_discount));
    check("Tea rationale cites units + median", !!teaSug && teaSug.rationale.includes("3 unit") && teaSug.rationale.includes("8.5"), teaSug?.rationale);
    check("top seller (Rice) NOT flagged", !byProduct.has(cRice.product_id));
    check("average (Oil) NOT flagged", !byProduct.has(cOil.product_id));

    // ProductPerformance populated (this module is the first to write it).
    const perf = await prisma.productPerformance.findMany({ where: { retailer_id: C } });
    check("6 ProductPerformance rows persisted", perf.length === 6, String(perf.length));
    check("Rice tagged TOP_SELLER", perf.find((p) => p.product_id === cRice.product_id)?.performance_tag === "TOP_SELLER");
    check("Flour tagged UNDERPERFORMER", perf.find((p) => p.product_id === cFlour.product_id)?.performance_tag === "UNDERPERFORMER");
    check("Salt tagged AVERAGE", perf.find((p) => p.product_id === cSalt.product_id)?.performance_tag === "AVERAGE");

    // --- Applied-discount lifecycle + real price effect ----------------------
    const { matchMention } = await import("../src/modules/agent/matching.service.ts");
    const productService = await import("../src/modules/product/product.service.ts");

    const allSug = await promotionService.listSuggestions(C, {});
    check("listSuggestions returns 2 PENDING", allSug.suggestions.length === 2 && allSug.suggestions.every((s) => s.status === "PENDING"));

    // APPLY Tea (18% off 100) for a CUSTOM 5-day duration.
    const applied = await promotionService.applyPromotion(C, teaSug!.suggestion_id, { duration_days: 5 });
    check("apply -> status APPLIED", applied.status === "APPLIED");
    check("apply records duration_days = 5", applied.duration_days === 5);
    const teaExpMs = new Date(applied.discount_expires_at!).getTime() - Date.now();
    check("custom 5-day expiry computed", Math.abs(teaExpMs - 5 * 86400_000) < 60_000, String(teaExpMs));
    const teaProd = await prisma.product.findUnique({ where: { product_id: cTea.product_id } });
    check("product discount_percent = 18", Number(teaProd!.discount_percent) === 18);
    check("product discounted_price = 82 (18% off 100)", Number(teaProd!.discounted_price) === 82, String(teaProd!.discounted_price));
    check("product discount_expires_at set", teaProd!.discount_expires_at != null);

    // Effective (discounted) price shows up in the AGENT matcher.
    const mTea = await matchMention(C, "CTea", 1, null);
    check("agent match price = discounted 82", Number(mTea.product?.price) === 82, mTea.product?.price);
    check("agent match original_price = 100", Number(mTea.product?.original_price) === 100);
    check("agent match discount_percent = 18", mTea.product?.discount_percent === 18);
    // …and in the product read.
    const gTea = await productService.getProduct(C, cTea.product_id);
    check("product detail exposes discounted_price 82", Number((gTea as { discounted_price?: unknown }).discounted_price) === 82);

    // APPLY Flour (40% off 100) for a PRESET 30-day duration.
    const appliedFlour = await promotionService.applyPromotion(C, flourSug!.suggestion_id, { duration_days: 30 });
    const flourExpMs = new Date(appliedFlour.discount_expires_at!).getTime() - Date.now();
    check("preset 30-day expiry computed", Math.abs(flourExpMs - 30 * 86400_000) < 60_000, String(flourExpMs));
    const flourProd = await prisma.product.findUnique({ where: { product_id: cFlour.product_id } });
    check("flour discounted_price = 60 (40% off 100)", Number(flourProd!.discounted_price) === 60);

    // Part 2 — GET /promotions/active returns the two live ones.
    const active1 = await promotionService.listActivePromotions(C);
    check("listActive returns 2 applied", active1.promotions.length === 2 && active1.promotions.every((p) => p.status === "APPLIED"));

    // Cannot double-apply.
    check("re-apply an APPLIED promotion -> 409", await expectStatus(409, () => promotionService.applyPromotion(C, teaSug!.suggestion_id, { duration_days: 3 })));

    // AUTO-REVERT on expiry (lazy): backdate Tea's expiry, then a read reverts it.
    const past = new Date(Date.now() - 1000);
    await prisma.product.update({ where: { product_id: cTea.product_id }, data: { discount_expires_at: past } });
    await prisma.promotionSuggestion.update({ where: { suggestion_id: teaSug!.suggestion_id }, data: { discount_expires_at: past } });
    const listedAfter = await promotionService.listSuggestions(C, {});
    const teaAfter = listedAfter.suggestions.find((s) => s.suggestion_id === teaSug!.suggestion_id);
    check("expired discount -> suggestion auto-flips EXPIRED", teaAfter?.status === "EXPIRED", teaAfter?.status);
    const teaProdRev = await prisma.product.findUnique({ where: { product_id: cTea.product_id } });
    check("expired -> product discount fields cleared", teaProdRev!.discounted_price === null && teaProdRev!.discount_expires_at === null && teaProdRev!.discount_percent === null);
    const mTeaRev = await matchMention(C, "CTea", 1, null);
    check("agent price back to original 100 after expiry", Number(mTeaRev.product?.price) === 100 && mTeaRev.product?.discount_percent === null);
    check("listActive now only Flour (Tea expired)", (await promotionService.listActivePromotions(C)).promotions.length === 1);

    // MANUAL early END of Flour restores its price immediately.
    const ended = await promotionService.endPromotion(C, flourSug!.suggestion_id);
    check("end -> status EXPIRED", ended.status === "EXPIRED");
    const flourEnded = await prisma.product.findUnique({ where: { product_id: cFlour.product_id } });
    check("end -> product discount cleared (price restored)", flourEnded!.discounted_price === null && flourEnded!.discount_expires_at === null);
    check("end -> not in listActive", (await promotionService.listActivePromotions(C)).promotions.length === 0);
    check("ending a non-applied promotion -> 409", await expectStatus(409, () => promotionService.endPromotion(C, flourSug!.suggestion_id)));

    // Regenerate: preserves non-PENDING history, and won't re-suggest a live one.
    await promotionService.applyPromotion(C, flourSug!.suggestion_id, { duration_days: 7 }); // re-apply from EXPIRED
    const regen = await promotionService.generatePromotions(C, {});
    check("regenerate does NOT re-suggest an applied product (Flour)", !regen.suggestions.some((s) => s.product_id === cFlour.product_id));
    const flourRow = await prisma.promotionSuggestion.findUnique({ where: { suggestion_id: flourSug!.suggestion_id } });
    check("regenerate preserves the applied suggestion (history)", flourRow?.status === "APPLIED");

    // DISMISS a pending suggestion.
    const pend = (await promotionService.listSuggestions(C, { status: "PENDING" })).suggestions;
    check("there is at least one PENDING to dismiss", pend.length >= 1);
    const dismissed = await promotionService.dismissPromotion(C, pend[0].suggestion_id);
    check("dismiss -> DISMISSED", dismissed.status === "DISMISSED");
    check("cannot dismiss an APPLIED promotion -> 409", await expectStatus(409, () => promotionService.dismissPromotion(C, flourSug!.suggestion_id)));

    // Tenant isolation across the new endpoints.
    check("A applying C's promotion -> 404", await expect404(() => promotionService.applyPromotion(A, flourSug!.suggestion_id, { duration_days: 5 })));
    check("A ending C's promotion -> 404", await expect404(() => promotionService.endPromotion(A, flourSug!.suggestion_id)));
    check("A dismissing C's promotion -> 404", await expect404(() => promotionService.dismissPromotion(A, pend[0].suggestion_id)));
    check("listActive is tenant-scoped (A sees none of C's)", (await promotionService.listActivePromotions(A)).promotions.length === 0);

    // =====================================================================
    // [D] AI bundle suggestions (needs the ai-service)
    // =====================================================================
    if (!serviceUp) {
      skip("[D] AI bundle suggestion blocks", `ai-service not reachable at ${AI}`);
    } else {
      console.log("\n[D] AI bundle suggestions (Apriori co-purchase mining)");
      const ctxA = await makeContext(A, `a-cust-${stamp}`);
      const P = (p: { product_id: string; price: unknown }) => ({ pid: p.product_id, unit: Number(p.price) });
      // 10x Rice+Sugar, 4x Oil+Tea, 3x Rice+Sugar+Tea, + single-item noise. 21 orders.
      for (let i = 0; i < 10; i++) await seedOrder(A, ctxA, [{ ...P(rice), qty: 2 }, { ...P(sugar), qty: 2 }]);
      for (let i = 0; i < 4; i++) await seedOrder(A, ctxA, [{ ...P(oil), qty: 1 }, { ...P(tea), qty: 1 }]);
      for (let i = 0; i < 3; i++) await seedOrder(A, ctxA, [{ ...P(rice), qty: 1 }, { ...P(sugar), qty: 1 }, { ...P(tea), qty: 1 }]);
      await seedOrder(A, ctxA, [{ ...P(rice), qty: 1 }]);
      await seedOrder(A, ctxA, [{ ...P(oil), qty: 1 }]);
      await seedOrder(A, ctxA, [{ ...P(flour), qty: 1 }]);
      await seedOrder(A, ctxA, [{ ...P(salt), qty: 1 }]);

      const gen = await suggestionService.generateSuggestions(A, {});
      check("sufficient_data true", gen.sufficient_data === true, JSON.stringify(gen).slice(0, 120));
      const created = gen.sufficient_data ? gen.created : [];
      const keyOf = (b: { bundle_items: { product_id: string }[] }) => b.bundle_items.map((i) => i.product_id).sort().join(",");
      const want = (ids: string[]) => created.some((b) => keyOf(b as { bundle_items: { product_id: string }[] }) === ids.sort().join(","));
      check("Rice+Sugar bundle suggested", want([rice.product_id, sugar.product_id]));
      check("Oil+Tea bundle suggested", want([oil.product_id, tea.product_id]));

      // Inspect the Rice+Sugar suggestion.
      const rs = created.find((b) => keyOf(b as { bundle_items: { product_id: string }[] }) === [rice.product_id, sugar.product_id].sort().join(",")) as
        | { bundle_id: string; source: string; is_active: boolean; bundle_price: unknown; ai_metadata: Record<string, unknown> | null }
        | undefined;
      check("suggestion source=AI_GENERATED", rs?.source === "AI_GENERATED");
      check("suggestion is inactive (pending review)", rs?.is_active === false);
      check("suggestion price = sum*0.9 (750*0.9=675)", rs != null && Number(rs.bundle_price) === 675, String(rs?.bundle_price));
      check("ai_metadata carries support/confidence/lift", !!rs?.ai_metadata && typeof rs.ai_metadata.support === "number" && typeof rs.ai_metadata.confidence === "number" && typeof rs.ai_metadata.lift === "number", JSON.stringify(rs?.ai_metadata));
      check("ai_metadata records the discount used", rs?.ai_metadata?.discount_pct === 10, String(rs?.ai_metadata?.discount_pct));

      // Pending suggestions are excluded from the normal bundle list.
      const listWithPending = await bundleService.listBundles(A);
      check("pending AI suggestions NOT in GET /bundles", !listWithPending.bundles.some((b) => b.bundle_id === rs!.bundle_id));
      const suggList = await suggestionService.listSuggestions(A);
      check("pending suggestions listed by GET /bundles/suggestions", suggList.suggestions.some((b) => b.bundle_id === rs!.bundle_id));
      check("all suggested bundles reference only A's products", suggList.suggestions.every((b) => b.bundle_items.every((i) => [rice, sugar, tea, oil, flour, salt].some((p) => p.product_id === i.product_id))));

      // Approve Rice+Sugar -> becomes active and appears in GET /bundles.
      const approved = await suggestionService.approveSuggestion(A, rs!.bundle_id);
      check("approve sets is_active=true", approved.is_active === true);
      const listAfterApprove = await bundleService.listBundles(A);
      check("approved bundle now in GET /bundles", listAfterApprove.bundles.some((b) => b.bundle_id === rs!.bundle_id));
      const suggAfterApprove = await suggestionService.listSuggestions(A);
      check("approved bundle no longer a pending suggestion", !suggAfterApprove.suggestions.some((b) => b.bundle_id === rs!.bundle_id));

      // Reject Oil+Tea -> hard-deleted.
      const ot = created.find((b) => keyOf(b as { bundle_items: { product_id: string }[] }) === [oil.product_id, tea.product_id].sort().join(",")) as { bundle_id: string };
      await suggestionService.rejectSuggestion(A, ot.bundle_id);
      const gone = await prisma.bundle.findUnique({ where: { bundle_id: ot.bundle_id } });
      check("rejected suggestion is deleted", gone === null);

      // Isolation: B can't approve/reject A's (already-approved is 404 anyway; use a fresh pending one if present).
      const stillPending = suggAfterApprove.suggestions[0];
      if (stillPending) {
        check("B approve A's suggestion -> 404", await expect404(() => suggestionService.approveSuggestion(B, stillPending.bundle_id)));
        check("B reject A's suggestion -> 404", await expect404(() => suggestionService.rejectSuggestion(B, stillPending.bundle_id)));
      } else {
        skip("cross-tenant approve/reject", "no pending suggestion left to target");
      }

      // Re-run generation -> the approved Rice+Sugar is deduped (not re-created).
      const rerun = await suggestionService.generateSuggestions(A, {});
      const rerunCreated = rerun.sufficient_data ? rerun.created : [];
      check("re-run does NOT recreate the approved Rice+Sugar", !rerunCreated.some((b) => keyOf(b as { bundle_items: { product_id: string }[] }) === [rice.product_id, sugar.product_id].sort().join(",")));
      check("re-run reports skipped >= 1 (dedupe)", rerun.sufficient_data === true && rerun.skipped >= 1, JSON.stringify({ skipped: rerun.sufficient_data && rerun.skipped }));

      // Insufficient data: retailer B with only a few orders.
      const ctxB = await makeContext(B, `b-cust-${stamp}`);
      const bSugar = await mkProduct(B, "BSugar", 100);
      for (let i = 0; i < 3; i++) await seedOrder(B, ctxB, [{ pid: bProd.product_id, qty: 1, unit: 400 }, { pid: bSugar.product_id, qty: 1, unit: 100 }]);
      const bGen = await suggestionService.generateSuggestions(B, {});
      check("B (<15 orders) -> sufficient_data false", bGen.sufficient_data === false, JSON.stringify(bGen).slice(0, 120));
      check("insufficient result creates no bundles", bGen.created.length === 0);
      check("insufficient reason mentions the order floor", !bGen.sufficient_data && (bGen.reason ?? "").includes("15 orders"), bGen.sufficient_data ? "" : bGen.reason);
    }

    console.log(
      `\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}${skipped ? ` (${skipped} skipped)` : ""}`,
    );
  } finally {
    for (const r of retailers) {
      await prisma.marketingContent.deleteMany({ where: { retailer_id: r.id } });
      await prisma.marketingRequest.deleteMany({ where: { retailer_id: r.id } });
      await prisma.bundleItem.deleteMany({ where: { bundle: { retailer_id: r.id } } });
      await prisma.bundle.deleteMany({ where: { retailer_id: r.id } });
      await prisma.promotionSuggestion.deleteMany({ where: { retailer_id: r.id } });
      await prisma.productPerformance.deleteMany({ where: { retailer_id: r.id } });
      await prisma.orderItem.deleteMany({ where: { order: { retailer_id: r.id } } });
      await prisma.order.deleteMany({ where: { retailer_id: r.id } });
      await prisma.draftOrder.deleteMany({ where: { retailer_id: r.id } });
      await prisma.agentSession.deleteMany({ where: { retailer_id: r.id } });
      await prisma.customer.deleteMany({ where: { retailer_id: r.id } });
      await prisma.product.deleteMany({ where: { retailer_id: r.id } });
      await prisma.retailer.deleteMany({ where: { retailer_id: r.id } });
      await prisma.user.deleteMany({ where: { user_id: r.userId } });
    }
  }

  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
