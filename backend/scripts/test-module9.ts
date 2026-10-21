/**
 * Module 9 (Demand Forecasting) smoke test.
 *
 * Two layers:
 *   OFFLINE (no ai-service) — drive the service directly:
 *     [A] Insufficient-data gate: a product with <10 confirmed sales does NOT
 *         train (no ai-service call, no ForecastModel persisted).
 *     [B] Staleness: the 7-day / 20-sale retrain rule, evaluated lazily by
 *         getForecast, incl. the lazy is_stale persist + the never-trained path.
 *     [C] Best-vendor selection (Module 3 composite_score) + the deterministic
 *         reorder math (computeRestock).
 *     [D] Tenant isolation across every endpoint.
 *     [G] Proactive FORECAST_ALERT notification: a cached model whose forecast
 *         implies near-term stock-out fires a de-duplicated, natural-language
 *         alert on read (getForecast), re-fires after read, reuses the AI
 *         restocking justification, and stays silent when well stocked.
 *
 *   GENERATION (needs the ai-service at AI_SERVICE_URL) — the ARIMA fit needs NO
 *   Gemini key (pure stats); the restock justification uses AI_STUB_MODE:
 *     [E] Seed realistic sales -> train -> ForecastModel + ForecastResults
 *         persisted, plausible forecast, getForecast fresh.
 *     [F] Recommend -> RestockingRecommendation persisted (best vendor, sane
 *         quantity/timing, justification cites the real figures), list + isolation.
 *   These blocks SKIP if the service is down.
 *
 * Run from backend/ (start the ai-service first, AI_STUB_MODE=true — no key needed):
 *   AI_SERVICE_URL=http://127.0.0.1:8000 npx tsx scripts/test-module9.ts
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
  const svc = await import("../src/modules/forecasting/forecasting.service.ts");
  const notif = await import("../src/modules/notification/notification.service.ts");
  const { env } = await import("../src/config/env.ts");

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

  const retailers: { id: string; userId: string }[] = [];
  async function seedRetailer(tag: string) {
    const u = await prisma.user.create({
      data: {
        email: `m9-${tag}-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: `M9 ${tag}`,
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
  ) =>
    prisma.product.create({
      data: {
        retailer_id: retailerId,
        product_name: name,
        category: "grocery",
        description: `${name} desc`,
        sku: `M9-${name}-${retailerId.slice(0, 6)}-${stamp}`,
        price,
        stock_quantity: stock,
        low_stock_threshold: 5,
      },
    });

  async function makeContext(retailerId: string, ident: string) {
    const customer = await prisma.customer.create({
      data: { retailer_id: retailerId, platform_identifier: ident, platform: "WHATSAPP", display_name: ident },
    });
    const s = await prisma.agentSession.create({
      data: { retailer_id: retailerId, customer_id: customer.customer_id, session_status: "COMPLETED", context_prompt: "t", expires_at: new Date() },
    });
    return { customer_id: customer.customer_id, session_id: s.session_id };
  }
  // Seed one CONFIRMED single-line order for a product, dated `when`.
  async function seedSale(
    retailerId: string,
    ctx: { customer_id: string; session_id: string },
    pid: string,
    qty: number,
    unit: number,
    when: Date,
  ) {
    const draft = await prisma.draftOrder.create({
      data: { retailer_id: retailerId, customer_id: ctx.customer_id, session_id: ctx.session_id, draft_status: "CONFIRMED", draft_content: {}, expires_at: when },
      select: { draft_id: true },
    });
    await prisma.order.create({
      data: {
        retailer_id: retailerId,
        customer_id: ctx.customer_id,
        session_id: ctx.session_id,
        draft_id: draft.draft_id,
        order_status: "CONFIRMED",
        origin_channel: "WHATSAPP",
        total_amount: qty * unit,
        created_at: when,
        order_items: { create: [{ product_id: pid, quantity: qty, unit_price: unit, line_total: qty * unit }] },
      },
    });
  }
  const day = 86400_000;

  try {
    const A = await seedRetailer("a");
    const B = await seedRetailer("b");
    const ctxA = await makeContext(A, `a-cust-${stamp}`);

    // =====================================================================
    // [A] Insufficient-data gate (offline — no ai-service call needed)
    // =====================================================================
    console.log("\n[A] Insufficient-data gate (<10 sale records -> no model)");
    const sparse = await mkProduct(A, "Sparse", 100, 50);
    for (let i = 0; i < 6; i++)
      await seedSale(A, ctxA, sparse.product_id, 2, 100, new Date(Date.now() - i * 7 * day));
    const sparseTrain = await svc.trainModel(A, sparse.product_id, {});
    check("6 records -> trained false", sparseTrain.trained === false);
    check("6 records -> sufficient_data false", sparseTrain.sufficient_data === false);
    check("reports data_points_used = 6", sparseTrain.data_points_used === 6, String(sparseTrain.data_points_used));
    check("reason cites the >=10 rule", (sparseTrain.reason ?? "").includes("10"), sparseTrain.reason);
    const noModel = await prisma.forecastModel.findFirst({ where: { product_id: sparse.product_id } });
    check("no ForecastModel persisted for sparse product", noModel === null);
    const getSparse = await svc.getForecast(A, sparse.product_id);
    check("getForecast on never-trained -> trained false", getSparse.trained === false);
    check("never-trained -> is_stale true (signals first train)", getSparse.is_stale === true);
    check("never-trained -> trained_at null", getSparse.trained_at === null);
    check("never-trained -> stockout_risk null (nothing to assess)", getSparse.stockout_risk === null);

    // =====================================================================
    // [B] Staleness: 7-day / 20-sale rule (offline — models created directly)
    // =====================================================================
    console.log("\n[B] Staleness — 7-day age + 20-sale triggers (lazy check)");
    const mkModel = async (pid: string, trainedAt: Date, isStale = false) =>
      prisma.forecastModel.create({
        data: {
          retailer_id: A,
          product_id: pid,
          model_parameters: { granularity: "weekly", horizon: 4 },
          trained_at: trainedAt,
          data_points_used: 20,
          is_stale: isStale,
          model_file_path: "(test)",
        },
      });

    // Fresh model, no new sales -> not stale.
    const freshP = await mkProduct(A, "Fresh", 100, 100);
    await mkModel(freshP.product_id, new Date());
    const freshGet = await svc.getForecast(A, freshP.product_id);
    check("fresh model (0d, 0 new sales) -> is_stale false", freshGet.is_stale === false, JSON.stringify(freshGet.staleness));

    // Old model (8 days) -> stale by age, and lazily persisted.
    const oldP = await mkProduct(A, "Old", 100, 100);
    await mkModel(oldP.product_id, new Date(Date.now() - 8 * day));
    const oldGet = await svc.getForecast(A, oldP.product_id);
    check("8-day-old model -> is_stale true (age)", oldGet.is_stale === true, JSON.stringify(oldGet.staleness));
    check("staleness reason mentions age", (oldGet.staleness.reason ?? "").includes("day(s) old"), oldGet.staleness.reason ?? "");
    check("trained_at exposed for the client", oldGet.trained_at instanceof Date);
    const oldRow = await prisma.forecastModel.findFirst({ where: { product_id: oldP.product_id } });
    check("is_stale lazily PERSISTED to the DB", oldRow?.is_stale === true);

    // Recent model but 20 new confirmed sales since -> stale by volume.
    const busyP = await mkProduct(A, "Busy", 100, 100);
    await mkModel(busyP.product_id, new Date(Date.now() - 60_000)); // trained 1 min ago
    for (let i = 0; i < 20; i++)
      await seedSale(A, ctxA, busyP.product_id, 1, 100, new Date()); // 20 sales AFTER training
    const busyGet = await svc.getForecast(A, busyP.product_id);
    check("20 new sales since training -> is_stale true", busyGet.is_stale === true, JSON.stringify(busyGet.staleness));
    check("staleness counts the new sales", busyGet.staleness.new_sales_since_training === 20, String(busyGet.staleness.new_sales_since_training));
    check("staleness reason mentions new sales", (busyGet.staleness.reason ?? "").includes("new sale"), busyGet.staleness.reason ?? "");

    // 19 new sales (just under) -> NOT stale by volume.
    const almostP = await mkProduct(A, "Almost", 100, 100);
    await mkModel(almostP.product_id, new Date(Date.now() - 60_000));
    for (let i = 0; i < 19; i++)
      await seedSale(A, ctxA, almostP.product_id, 1, 100, new Date());
    const almostGet = await svc.getForecast(A, almostP.product_id);
    check("19 new sales (recent model) -> is_stale false", almostGet.is_stale === false, JSON.stringify(almostGet.staleness));

    // =====================================================================
    // [C] Best-vendor selection + reorder math (offline, pure)
    // =====================================================================
    console.log("\n[C] Best-vendor selection + deterministic reorder math");
    const vp = await mkProduct(A, "Vend", 500, 20);
    const vBest = await prisma.vendor.create({
      data: { retailer_id: A, vendor_name: "BestVendor", contact_email: "b@t.test", contact_phone: "1", product_categories: "grocery", composite_score: 90 },
    });
    const vMid = await prisma.vendor.create({
      data: { retailer_id: A, vendor_name: "MidVendor", contact_email: "m@t.test", contact_phone: "2", product_categories: "grocery", composite_score: 60 },
    });
    const vInactive = await prisma.vendor.create({
      data: { retailer_id: A, vendor_name: "DeadVendor", contact_email: "d@t.test", contact_phone: "3", product_categories: "grocery", composite_score: 99, is_active: false },
    });
    await prisma.vendorProduct.create({ data: { vendor_id: vBest.vendor_id, product_id: vp.product_id, unit_price: 350, quality_rating: 4.5, delivery_days: 5 } });
    await prisma.vendorProduct.create({ data: { vendor_id: vMid.vendor_id, product_id: vp.product_id, unit_price: 340, quality_rating: 4.0, delivery_days: 2 } });
    await prisma.vendorProduct.create({ data: { vendor_id: vInactive.vendor_id, product_id: vp.product_id, unit_price: 300, quality_rating: 5, delivery_days: 1 } });

    const best = await svc.pickBestVendor(A, vp.product_id);
    check("best vendor = highest composite_score (BestVendor)", best?.vendor_id === vBest.vendor_id, JSON.stringify(best));
    check("inactive higher-scored vendor is ignored", best?.vendor_id !== vInactive.vendor_id);
    check("best vendor carries its lead time", best?.lead_time_days === 5, String(best?.lead_time_days));
    const noVend = await mkProduct(A, "NoVend", 100, 10);
    check("product with no vendor -> null", (await svc.pickBestVendor(A, noVend.product_id)) === null);

    // computeRestock math.
    const wk = (n: number) => Array.from({ length: 4 }, () => ({ period: "p", predicted_demand: n }));
    const lowStock = svc.computeRestock(wk(12), 5, "weekly", 3); // heavy demand, tiny stock
    check("low stock + high demand -> order now", lowStock.suggested_timing.startsWith("Order now"), lowStock.suggested_timing);
    check("low stock -> positive suggested quantity", lowStock.suggested_quantity > 0, String(lowStock.suggested_quantity));
    const flat = svc.computeRestock(wk(0), 50, "weekly", 3); // zero demand
    check("zero demand -> no restock needed", flat.suggested_timing.includes("No restock needed"), flat.suggested_timing);
    check("zero demand -> suggested quantity 0", flat.suggested_quantity === 0, String(flat.suggested_quantity));
    const well = svc.computeRestock(wk(2), 500, "weekly", 3); // tiny demand, huge stock
    check("well stocked -> defer ('order in about N days')", well.suggested_timing.startsWith("Order in about"), well.suggested_timing);

    // assessStockoutRisk (FE-4) — the binary "will I run out before restock?"
    // verdict, distinct from the reorder math above (no safety-stock padding).
    const riskLow = svc.assessStockoutRisk(wk(12), 5, "weekly", 7, null); // heavy demand, tiny stock
    check("low stock + high demand -> at_risk true", riskLow.at_risk === true, JSON.stringify(riskLow));
    check("at_risk -> positive projected_shortfall", riskLow.projected_shortfall > 0, String(riskLow.projected_shortfall));
    check("at_risk -> message flags stock-out", riskLow.message.toLowerCase().includes("risk of stock-out"), riskLow.message);
    const riskOk = svc.assessStockoutRisk(wk(2), 500, "weekly", 3, null); // tiny demand, huge stock
    check("well stocked -> at_risk false", riskOk.at_risk === false, JSON.stringify(riskOk));
    check("well stocked -> zero shortfall", riskOk.projected_shortfall === 0, String(riskOk.projected_shortfall));
    const riskFlat = svc.assessStockoutRisk(wk(0), 0, "weekly", 7, null); // zero demand, zero stock
    check("zero demand -> at_risk false (can't run out of unsold stock)", riskFlat.at_risk === false, JSON.stringify(riskFlat));
    check("zero demand -> days_of_cover null", riskFlat.days_of_cover === null, String(riskFlat.days_of_cover));
    const riskVendor = svc.assessStockoutRisk(wk(12), 5, "weekly", 7, { vendor_id: "v1", vendor_name: "Acme" });
    check("risk carries the vendor used for the lead time", riskVendor.vendor_id === "v1" && riskVendor.message.includes("Acme"), riskVendor.message);

    // =====================================================================
    // [D] Tenant isolation (offline)
    // =====================================================================
    console.log("\n[D] Tenant isolation");
    check("B getForecast on A's product -> 404", await expect404(() => svc.getForecast(B, freshP.product_id)));
    check("B trainModel on A's product -> 404", await expect404(() => svc.trainModel(B, freshP.product_id, {})));
    check("B recommendRestock on A's product -> 404", await expect404(() => svc.recommendRestock(B, freshP.product_id, {})));
    const bRecs = await svc.listRecommendations(B);
    check("B recommendations list is empty (scoped)", bRecs.recommendations.length === 0);

    // =====================================================================
    // [G] Proactive forecast-alert notification (offline — cached model read)
    // =====================================================================
    console.log("\n[G] Forecast-alert notification (near-term stock-out)");
    // Seed a fresh cached model whose forecast implies stock-out well within the
    // alert window: weekly, 4 buckets of 14 units => ~2 units/day; 3 in stock =>
    // ~1.5 days of cover (<= FORECAST_ALERT_WINDOW_DAYS). getForecast reads this
    // cached model and calls NO ai-service, so the whole path stays offline.
    const seedCachedModel = async (pid: string, perBucket: number) => {
      const m = await prisma.forecastModel.create({
        data: {
          retailer_id: A,
          product_id: pid,
          model_parameters: { granularity: "weekly", horizon: 4 },
          trained_at: new Date(),
          data_points_used: 20,
          is_stale: false,
          model_file_path: "(test)",
        },
      });
      await prisma.forecastResult.createMany({
        data: Array.from({ length: 4 }, (_, i) => ({
          model_id: m.model_id,
          retailer_id: A,
          product_id: pid,
          forecast_period: `w${i + 1}`,
          predicted_demand: perBucket,
        })),
      });
    };
    const unreadAlerts = (pid: string) =>
      prisma.notification.count({
        where: { retailer_id: A, product_id: pid, notification_type: "FORECAST_ALERT", is_read: false },
      });
    const allAlerts = (pid: string) =>
      prisma.notification.findMany({
        where: { retailer_id: A, product_id: pid, notification_type: "FORECAST_ALERT" },
        orderBy: { created_at: "desc" },
      });

    const soonOut = await mkProduct(A, "SoonOut", 100, 3); // 3 in stock
    await seedCachedModel(soonOut.product_id, 14); // ~2/day -> ~1.5 days of cover

    const g1 = await svc.getForecast(A, soonOut.product_id);
    check(
      "near-term product has days_of_cover <= window",
      g1.trained === true && (g1.stockout_risk?.days_of_cover ?? 99) <= env.FORECAST_ALERT_WINDOW_DAYS,
      JSON.stringify(g1.trained === true ? g1.stockout_risk : null),
    );
    check("getForecast fired ONE FORECAST_ALERT", (await unreadAlerts(soonOut.product_id)) === 1);
    const first = (await allAlerts(soonOut.product_id))[0];
    check("alert message is natural language ('run out')", (first?.message ?? "").includes("run out"), first?.message);
    check("alert names the product", (first?.message ?? "").includes("SoonOut"), first?.message);
    check("alert (no rec yet) falls back to 'restock now'", (first?.message ?? "").includes("restock now"), first?.message);

    // De-dup: a second read must NOT create another unread alert.
    await svc.getForecast(A, soonOut.product_id);
    check("second read does NOT duplicate the unread alert", (await unreadAlerts(soonOut.product_id)) === 1);

    // Re-fire after read: mark read, read again -> a fresh alert appears.
    await notif.markRead(A, first.notification_id);
    await svc.getForecast(A, soonOut.product_id);
    check("after marking read, a new alert re-fires", (await allAlerts(soonOut.product_id)).length === 2, String((await allAlerts(soonOut.product_id)).length));
    check("exactly one alert is unread again", (await unreadAlerts(soonOut.product_id)) === 1);

    // Justification reuse: clear alerts, seed a restocking rec, read again ->
    // the new alert reuses the AI justification text for its tail.
    for (const a of await allAlerts(soonOut.product_id))
      await prisma.notification.update({ where: { notification_id: a.notification_id }, data: { is_read: true } });
    const jVendor = await prisma.vendor.create({
      data: { retailer_id: A, vendor_name: "JustVend", contact_email: "j@t.test", contact_phone: "7", product_categories: "grocery", composite_score: 80 },
    });
    await prisma.restockingRecommendation.create({
      data: {
        retailer_id: A,
        product_id: soonOut.product_id,
        vendor_id: jVendor.vendor_id,
        suggested_quantity: 40,
        suggested_timing: "Order now",
        justification: "Order 40 units of SoonOut now from JustVend to avoid a stockout.",
      },
    });
    await svc.getForecast(A, soonOut.product_id);
    const withJust = (await allAlerts(soonOut.product_id)).find((a) => a.is_read === false);
    check("new alert reuses the AI restocking justification", (withJust?.message ?? "").includes("Order 40 units"), withJust?.message);

    // Well-stocked product -> plenty of cover -> NO alert.
    const wellOut = await mkProduct(A, "WellStocked", 100, 500);
    await seedCachedModel(wellOut.product_id, 2); // ~0.3/day -> ~1700 days of cover
    await svc.getForecast(A, wellOut.product_id);
    check("well-stocked product fires NO forecast alert", (await allAlerts(wellOut.product_id)).length === 0);

    // =====================================================================
    // [E] Train against realistic sales (needs the ai-service)
    // =====================================================================
    if (!serviceUp) {
      skip("[E]/[F] ARIMA train + recommend blocks", `ai-service not reachable at ${AI}`);
    } else {
      console.log("\n[E] Train a real ARIMA model over seeded sales");
      // Rising weekly demand over 20 weeks, one order/week (20 records).
      const rice = await mkProduct(A, "DemandRice", 1000, 8); // low stock -> order now
      for (let w = 0; w < 20; w++) {
        const units = Math.max(1, Math.round(6 + w * 0.5));
        await seedSale(A, ctxA, rice.product_id, units, 1000, new Date(Date.now() - (19 - w) * 7 * day));
      }
      const trained = await svc.trainModel(A, rice.product_id, {});
      check("training succeeds (sufficient_data)", trained.trained === true && trained.sufficient_data === true, JSON.stringify(trained).slice(0, 160));
      check("data_points_used = 20", trained.sufficient_data && trained.data_points_used === 20, String(trained.sufficient_data && trained.data_points_used));
      const model = await prisma.forecastModel.findFirst({ where: { product_id: rice.product_id } });
      check("ForecastModel persisted (product_id @unique)", model != null);
      check("model_parameters stored", !!model && typeof model.model_parameters === "object");
      check("model not stale right after training", model?.is_stale === false);
      const results = await prisma.forecastResult.findMany({ where: { product_id: rice.product_id } });
      check("ForecastResults persisted = horizon (4)", results.length === 4, String(results.length));
      check("all predicted_demand >= 0", results.every((r) => Number(r.predicted_demand) >= 0));
      check("forecast is non-trivial (some demand predicted)", results.some((r) => Number(r.predicted_demand) > 0), JSON.stringify(results.map((r) => Number(r.predicted_demand))));
      const getFresh = await svc.getForecast(A, rice.product_id);
      check("getForecast returns fresh model (is_stale false)", getFresh.trained === true && getFresh.is_stale === false);
      check("getForecast exposes trained_at", getFresh.trained_at instanceof Date);

      // FE-4 stock-out risk on the read + train paths (rice: stock 8, rising demand).
      check("train response carries stockout_risk", trained.trained === true && trained.stockout_risk != null);
      check("getForecast exposes stockout_risk", getFresh.trained === true && getFresh.stockout_risk != null);
      check("low-stock rising-demand rice flagged at_risk", getFresh.trained === true && getFresh.stockout_risk?.at_risk === true, JSON.stringify(getFresh.trained === true ? getFresh.stockout_risk : null));
      check("no vendor yet -> risk uses the default lead (vendor_id null)", getFresh.trained === true && getFresh.stockout_risk?.vendor_id === null);

      // =====================================================================
      // [F] Restocking recommendation (needs ai-service; stub for the text)
      // =====================================================================
      console.log("\n[F] AI-interpreted restocking recommendation");
      // Give it a vendor so a preferred supplier can be named.
      const recVendor = await prisma.vendor.create({
        data: { retailer_id: A, vendor_name: "Metro Wholesale", contact_email: "m@w.test", contact_phone: "9", product_categories: "grocery", composite_score: 88 },
      });
      await prisma.vendorProduct.create({ data: { vendor_id: recVendor.vendor_id, product_id: rice.product_id, unit_price: 700, quality_rating: 4.6, delivery_days: 3 } });

      const rec = await svc.recommendRestock(A, rice.product_id, {});
      check("recommendation generated", rec.generated === true, JSON.stringify(rec).slice(0, 160));
      if (rec.generated) {
        check("recommendation links the best vendor", rec.recommendation.vendor_id === recVendor.vendor_id, rec.recommendation.vendor_id);
        check("suggested_quantity >= 0", rec.recommendation.suggested_quantity >= 0, String(rec.recommendation.suggested_quantity));
        check("low stock (8) -> a positive restock qty", rec.recommendation.suggested_quantity > 0, String(rec.recommendation.suggested_quantity));
        check("justification references the product", rec.recommendation.justification.includes("DemandRice"), rec.recommendation.justification);
        check("justification references the current stock (8)", rec.recommendation.justification.includes("8 unit"), rec.recommendation.justification);
        check("justification names the vendor", rec.recommendation.justification.includes("Metro Wholesale"), rec.recommendation.justification);

        const persisted = await prisma.restockingRecommendation.findMany({ where: { product_id: rice.product_id } });
        check("RestockingRecommendation persisted", persisted.length === 1, String(persisted.length));

        const list = await svc.listRecommendations(A);
        check("listRecommendations includes it", list.recommendations.some((r) => r.product_id === rice.product_id));
        check("list includes product + vendor detail", list.recommendations.every((r) => !!r.product && !!r.vendor));

        // Now that rice has a scored vendor, the stock-out risk uses ITS lead time.
        const afterVendor = await svc.getForecast(A, rice.product_id);
        check("stockout_risk attributes the best vendor once one exists", afterVendor.trained === true && afterVendor.stockout_risk?.vendor_id === recVendor.vendor_id, JSON.stringify(afterVendor.trained === true ? afterVendor.stockout_risk : null));

        // Re-run replaces (current snapshot, not append).
        await svc.recommendRestock(A, rice.product_id, {});
        const afterRerun = await prisma.restockingRecommendation.findMany({ where: { product_id: rice.product_id } });
        check("re-run replaces prior rec (still 1 row)", afterRerun.length === 1, String(afterRerun.length));

        // Isolation on the persisted rec.
        check("B recommendRestock on A's rice -> 404", await expect404(() => svc.recommendRestock(B, rice.product_id, {})));
        const bList = await svc.listRecommendations(B);
        check("B's rec list still excludes A's rec", !bList.recommendations.some((r) => r.product_id === rice.product_id));
      }

      // Recommend with no vendor -> generated false, clean reason.
      const noVendRice = await mkProduct(A, "NoVendRice", 1000, 8);
      for (let w = 0; w < 20; w++)
        await seedSale(A, ctxA, noVendRice.product_id, 5, 1000, new Date(Date.now() - (19 - w) * 7 * day));
      const noVendRec = await svc.recommendRestock(A, noVendRice.product_id, {});
      check("recommend with no vendor -> generated false", noVendRec.generated === false);
      check("no-vendor reason is explained", !noVendRec.generated && (noVendRec.reason ?? "").includes("No active vendor"), noVendRec.generated ? "" : noVendRec.reason);
    }

    console.log(
      `\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}${skipped ? ` (${skipped} skipped)` : ""}`,
    );
  } finally {
    for (const r of retailers) {
      await prisma.notification.deleteMany({ where: { retailer_id: r.id } });
      await prisma.restockingRecommendation.deleteMany({ where: { retailer_id: r.id } });
      await prisma.forecastResult.deleteMany({ where: { retailer_id: r.id } });
      await prisma.forecastModel.deleteMany({ where: { retailer_id: r.id } });
      await prisma.vendorProduct.deleteMany({ where: { vendor: { retailer_id: r.id } } });
      await prisma.vendor.deleteMany({ where: { retailer_id: r.id } });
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
