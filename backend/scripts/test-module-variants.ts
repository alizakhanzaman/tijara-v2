/**
 * Module 4 — product variants (base product + per-variant SKU/price/stock) and the
 * Module 5 agent variant-resolution flow ("I want a blue medium T-shirt").
 *
 * FULLY OFFLINE (no ai-service): variant resolution is deterministic (it scans the
 * customer's text against the parent's declared attribute vocabulary), so this
 * drives the real Node side directly — the product CRUD service, matchMention /
 * resolveVariant, the order path (routeOrderIntentToTurn), createDraftForMatches
 * and finalizeDraft. NER attribute_terms are a bonus signal tested via the mention
 * text itself.
 *
 * Run from backend/:  npx tsx scripts/test-module-variants.ts
 */
async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const productService = await import("../src/modules/product/product.service.ts");
  const stockService = await import("../src/modules/product/stock.service.ts");
  const { createProductSchema } = await import(
    "../src/modules/product/product.validators.ts"
  );
  const { matchMention, resolveVariant } = await import(
    "../src/modules/agent/matching.service.ts"
  );
  const { createDraftForMatches, finalizeDraft } = await import(
    "../src/modules/agent/order.service.ts"
  );
  const { routeOrderIntentToTurn, buildStockInquiryTurn } = await import(
    "../src/modules/agent/agent.service.ts"
  );

  const stamp = Date.now();
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };
  const errCode = (fn: () => Promise<unknown>) =>
    fn().then(
      () => 0,
      (e: unknown) => (e as { statusCode?: number })?.statusCode ?? -1,
    );

  const retailerIds: string[] = [];
  const userIds: string[] = [];
  async function makeRetailer(tag: string) {
    const u = await prisma.user.create({
      data: {
        email: `${tag}-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: tag,
        role: "RETAILER",
        retailer: { create: { account_status: "APPROVED" } },
      },
      include: { retailer: true },
    });
    retailerIds.push(u.retailer!.retailer_id);
    userIds.push(u.user_id);
    return u.retailer!.retailer_id;
  }

  let ctxN = 0;
  async function context(retailerId: string) {
    const c = await prisma.customer.create({
      data: {
        retailer_id: retailerId,
        platform_identifier: `v-${stamp}-${ctxN++}`,
        platform: "WHATSAPP",
        display_name: "v",
      },
    });
    const s = await prisma.agentSession.create({
      data: {
        retailer_id: retailerId,
        customer_id: c.customer_id,
        session_status: "ACTIVE",
        context_prompt: "t",
        expires_at: new Date(Date.now() + 3600_000),
      },
    });
    return { customerId: c.customer_id, sessionId: s.session_id };
  }
  const childId = async (retailerId: string, values: Record<string, string>) => {
    const kids = await prisma.product.findMany({
      where: { retailer_id: retailerId, parent_product_id: { not: null }, is_active: true },
      select: { product_id: true, variant_values: true },
    });
    // Compare field-by-field — MySQL JSON does not preserve object key order.
    const hit = kids.find((k) => {
      const v = (k.variant_values ?? {}) as Record<string, string>;
      return Object.entries(values).every(([key, val]) => v[key] === val);
    });
    return hit?.product_id ?? null;
  };
  const stockOf = async (productId: string) =>
    (await prisma.product.findUnique({ where: { product_id: productId } }))!.stock_quantity;

  try {
    const A = await makeRetailer("mvA");
    const B = await makeRetailer("mvB");

    // =====================================================================
    // [A] CRUD — create a variant parent + children in one call
    // =====================================================================
    console.log("\n[A] Variant parent + children CRUD");
    const parent = await productService.createProduct(A, {
      product_name: "T-Shirt",
      category: "apparel",
      description: "Cotton tee",
      sku: `TSHIRT-${stamp}`,
      price: 0,
      stock_quantity: 0,
      low_stock_threshold: 0,
      variant_attributes: [
        { name: "Color", values: ["Blue", "Red", "Green"] },
        { name: "Size", values: ["S", "M", "L"] },
      ],
      variants: [
        { sku: `TS-BL-S-${stamp}`, price: 800, stock_quantity: 5, low_stock_threshold: 1, variant_values: { Color: "Blue", Size: "S" } },
        { sku: `TS-BL-M-${stamp}`, price: 800, stock_quantity: 10, low_stock_threshold: 1, variant_values: { Color: "Blue", Size: "M" } },
        { sku: `TS-RD-S-${stamp}`, price: 850, stock_quantity: 7, low_stock_threshold: 1, variant_values: { Color: "Red", Size: "S" } },
        { sku: `TS-RD-M-${stamp}`, price: 850, stock_quantity: 8, low_stock_threshold: 1, variant_values: { Color: "Red", Size: "M" } },
      ],
    } as Parameters<typeof productService.createProduct>[1]);
    const parentId = (parent as { product_id: string }).product_id;
    check("parent is flagged is_variant_parent", (parent as { is_variant_parent: boolean }).is_variant_parent === true);
    check("parent returns its 4 variants", ((parent as { variants?: unknown[] }).variants?.length ?? 0) === 4);
    const blueM = await childId(A, { Color: "Blue", Size: "M" });
    check("Blue/M child exists with its own stock (10)", blueM != null && (await stockOf(blueM!)) === 10);
    const blueMRow = await prisma.product.findUnique({ where: { product_id: blueM! } });
    check("child name is composed 'T-Shirt (Blue / M)'", blueMRow!.product_name === "T-Shirt (Blue / M)");
    check("child carries its own SKU", blueMRow!.sku === `TS-BL-M-${stamp}`);
    const blueMLedger = await prisma.stockLedger.count({ where: { product_id: blueM! } });
    check("child got an opening-stock ledger row", blueMLedger === 1);

    // Simple product still works unchanged (backward compat).
    await productService.createProduct(A, {
      product_name: "Socks",
      category: "apparel",
      description: "Ankle socks",
      sku: `SOCKS-${stamp}`,
      price: 200,
      stock_quantity: 20,
      low_stock_threshold: 2,
    } as Parameters<typeof productService.createProduct>[1]);

    // =====================================================================
    // [B] Validation + list + getProduct + adjust-stock guard
    // =====================================================================
    console.log("\n[B] Validation, listing, guards");
    const dupCombo = createProductSchema.safeParse({
      product_name: "Cap", category: "apparel", description: "x", sku: `CAP-${stamp}`,
      price: 0, stock_quantity: 0, low_stock_threshold: 0,
      variant_attributes: [{ name: "Size", values: ["S", "M"] }],
      variants: [
        { sku: `CAP-S1-${stamp}`, price: 100, stock_quantity: 1, low_stock_threshold: 0, variant_values: { Size: "S" } },
        { sku: `CAP-S2-${stamp}`, price: 100, stock_quantity: 1, low_stock_threshold: 0, variant_values: { Size: "S" } },
      ],
    });
    check("create rejects a duplicate variant combination", dupCombo.success === false);
    const badValue = createProductSchema.safeParse({
      product_name: "Cap", category: "apparel", description: "x", sku: `CAP2-${stamp}`,
      price: 0, stock_quantity: 0, low_stock_threshold: 0,
      variant_attributes: [{ name: "Size", values: ["S", "M"] }],
      variants: [{ sku: `CAP-XL-${stamp}`, price: 100, stock_quantity: 1, low_stock_threshold: 0, variant_values: { Size: "XL" } }],
    });
    check("create rejects an out-of-vocabulary variant value", badValue.success === false);

    const list = await productService.listProducts(A, {});
    const listIds = new Set(list.map((p) => p.product_id));
    check("list includes the parent + simple product only", listIds.has(parentId) && list.length === 2, `${list.length}`);
    check("list excludes variant children", !listIds.has(blueM!));
    const parentRow = list.find((p) => p.product_id === parentId)!;
    check("parent row reports variant_count = 4", (parentRow as { variant_count?: number }).variant_count === 4);

    const gotChild = await productService.getProduct(A, blueM!);
    check("getProduct on a child includes its parent ref", (gotChild as { parent?: { product_id: string } }).parent?.product_id === parentId);

    const parentStockGuard = await errCode(() =>
      stockService.adjustStock(A, parentId, { change_type: "RESTOCK", quantity_changed: 5 }),
    );
    check("adjust-stock on a parent is rejected (400)", parentStockGuard === 400);

    // addVariant: valid, duplicate, invalid value
    const addOk = await productService.addVariant(A, parentId, {
      sku: `TS-GR-L-${stamp}`, price: 900, stock_quantity: 4, low_stock_threshold: 1, variant_values: { Color: "Green", Size: "L" },
    });
    check("addVariant creates a new Green/L child", (addOk as { product_id: string }).product_id != null);
    const addDup = await errCode(() =>
      productService.addVariant(A, parentId, {
        sku: `TS-BL-M2-${stamp}`, price: 800, stock_quantity: 1, low_stock_threshold: 0, variant_values: { Color: "Blue", Size: "M" },
      }),
    );
    check("addVariant rejects a duplicate combination (409)", addDup === 409);
    const addBad = await errCode(() =>
      productService.addVariant(A, parentId, {
        sku: `TS-PP-${stamp}`, price: 800, stock_quantity: 1, low_stock_threshold: 0, variant_values: { Color: "Purple", Size: "S" },
      }),
    );
    check("addVariant rejects an undeclared value (400)", addBad === 400);

    // =====================================================================
    // [C] Matching — base noun resolves to parent, then to the right variant
    // =====================================================================
    console.log("\n[C] matchMention variant resolution");
    const mBlueM = await matchMention(A, "blue medium t-shirt", 1);
    check("'blue medium t-shirt' → matched", mBlueM.status === "matched");
    check("... resolves to the Blue/M child", mBlueM.product?.product_id === blueM);

    const mBare = await matchMention(A, "t-shirt", 1);
    check("'t-shirt' alone → needs_variant", mBare.status === "needs_variant");
    check("... asks for both Color and Size", (mBare.variant_context?.missing_axes ?? []).length === 2);

    const mBlue = await matchMention(A, "blue t-shirt", 1);
    check("'blue t-shirt' → needs_variant (size missing)", mBlue.status === "needs_variant");
    check("... detected Color=Blue", mBlue.variant_context?.detected_values.Color === "Blue");
    check("... offers only the sizes Blue actually has (S, M)", JSON.stringify((mBlue.variant_context?.options.Size ?? []).sort()) === JSON.stringify(["M", "S"]));

    const mUnknownColor = await matchMention(A, "purple t-shirt", 1);
    check("'purple t-shirt' (undeclared color) → needs_variant", mUnknownColor.status === "needs_variant");
    check("... lists available colors", (mUnknownColor.variant_context?.options.Color ?? []).includes("Blue"));

    const mBadCombo = await matchMention(A, "blue large t-shirt", 1);
    check("'blue large t-shirt' (nonexistent combo) → needs_variant, candidate_count 0", mBadCombo.status === "needs_variant" && mBadCombo.variant_context?.candidate_count === 0);

    const mGreenL = await matchMention(A, "green large t-shirt", 1);
    check("'green large t-shirt' → matched (added variant)", mGreenL.status === "matched" && mGreenL.product?.product_id === (await childId(A, { Color: "Green", Size: "L" })));

    const mSocks = await matchMention(A, "socks", 1);
    check("simple product 'socks' still matches normally (backward compat)", mSocks.status === "matched");

    // =====================================================================
    // [D] Order path via routeOrderIntentToTurn (offline tier-1 matching)
    // =====================================================================
    console.log("\n[D] Order path — draft the resolved variant");
    const ctx1 = await context(A);
    const orderTurn = await routeOrderIntentToTurn(A, { customer_id: ctx1.customerId }, ctx1.sessionId, "ORDER", [{ product_mention: "red small t-shirt", quantity: 2 }], "ORDER");
    check("ORDER of a fully-specified variant creates a draft", orderTurn?.draftAction === "created");
    const redS = await childId(A, { Color: "Red", Size: "S" });
    const draftRow = await prisma.draftOrder.findFirst({ where: { retailer_id: A, draft_status: "PENDING" }, orderBy: { created_at: "desc" } });
    const draftItems = (draftRow!.draft_content as unknown as { items: { product_id: string; quantity: number }[] }).items;
    check("draft line is the Red/S child (qty 2)", draftItems.length === 1 && draftItems[0]!.product_id === redS && draftItems[0]!.quantity === 2);

    const ctx2 = await context(A);
    const askTurn = await routeOrderIntentToTurn(A, { customer_id: ctx2.customerId }, ctx2.sessionId, "ORDER", [{ product_mention: "t-shirt", quantity: 1 }], "ORDER");
    check("ORDER of an underspecified variant does NOT draft", askTurn?.draftAction !== "created");
    const pv = (askTurn?.sessionContext as { pending_variant_selection?: { parent_product_id: string } })?.pending_variant_selection;
    check("... stashes pending_variant_selection with the parent", pv?.parent_product_id === parentId);
    check("... reply asks which variant", /which/i.test(askTurn?.replyText ?? ""));

    // =====================================================================
    // [E] Pending resume — accumulate attributes across turns, then draft
    // =====================================================================
    console.log("\n[E] Multi-turn variant resolution + correct-variant stock deduction");
    // Turn 2: customer answers "medium" (size only) → still needs the color.
    const r2 = await resolveVariant({ retailerId: A, parentId, mention: "T-Shirt", quantity: 1, text: "medium", priorValues: {} });
    check("answering 'medium' pins Size=M but still needs Color", r2.status === "needs_variant" && r2.variant_context?.detected_values.Size === "M");
    // Turn 3: "blue" with Size already pinned → resolves to Blue/M.
    const r3 = await resolveVariant({ retailerId: A, parentId, mention: "T-Shirt", quantity: 1, text: "blue", priorValues: { Size: "M" } });
    check("then 'blue' resolves to Blue/M", r3.status === "matched" && r3.product?.product_id === blueM);

    const beforeBlueM = await stockOf(blueM!);
    const beforeRedM = await stockOf((await childId(A, { Color: "Red", Size: "M" }))!);
    const beforeBlueS = await stockOf((await childId(A, { Color: "Blue", Size: "S" }))!);
    const ctx3 = await context(A);
    const build = await createDraftForMatches({ retailerId: A, customerId: ctx3.customerId, sessionId: ctx3.sessionId, matches: [r3] });
    const fin = await finalizeDraft(A, build.draftId!);
    check("finalize succeeds", fin.status === "finalized");
    check("Blue/M stock deducted by 1", (await stockOf(blueM!)) === beforeBlueM - 1);
    check("sibling Red/M stock untouched", (await stockOf((await childId(A, { Color: "Red", Size: "M" }))!)) === beforeRedM);
    check("sibling Blue/S stock untouched", (await stockOf((await childId(A, { Color: "Blue", Size: "S" }))!)) === beforeBlueS);
    const oi = await prisma.orderItem.findFirst({ where: { order: { retailer_id: A } }, orderBy: { order: { created_at: "desc" } } });
    check("OrderItem references the Blue/M variant product_id", oi?.product_id === blueM);

    // =====================================================================
    // [F] Availability path + tenant isolation
    // =====================================================================
    console.log("\n[F] Availability + tenant isolation");
    const avail = await buildStockInquiryTurn(A, [{ product_mention: "t-shirt", quantity: 1 }]);
    check("availability on a parent lists variant options (no draft)", /comes in/i.test(avail.replyText));

    const crossTenant = await errCode(() => productService.getProduct(B, parentId));
    check("retailer B cannot read retailer A's parent (404)", crossTenant === 404);
    // B has an empty catalog, so tier-1 can't match; tier-2 (FAISS) is retailer-
    // scoped and never contains A's rows. If the ai-service is down offline the
    // tier-2 call throws — either way B must never resolve to A's variant parent.
    let bStatus = "none";
    try {
      bStatus = (await matchMention(B, "t-shirt", 1)).status;
    } catch {
      /* tier-2 unreachable offline — tier-1 already couldn't reach A's catalog */
    }
    check("retailer B's matcher never resolves A's parent", bStatus !== "matched" && bStatus !== "needs_variant");

    console.log(`\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}`);
  } finally {
    for (const rid of retailerIds) {
      await prisma.orderItem.deleteMany({ where: { order: { retailer_id: rid } } });
      await prisma.order.deleteMany({ where: { retailer_id: rid } });
      await prisma.stockLedger.deleteMany({ where: { retailer_id: rid } });
      await prisma.draftOrder.deleteMany({ where: { retailer_id: rid } });
      await prisma.agentSession.deleteMany({ where: { retailer_id: rid } });
      await prisma.customer.deleteMany({ where: { retailer_id: rid } });
      await prisma.notification.deleteMany({ where: { retailer_id: rid } });
      await prisma.productKeywordMapping.deleteMany({ where: { retailer_id: rid } });
      await prisma.productVectorIndex.deleteMany({ where: { retailer_id: rid } });
      // Children reference the parent (ON DELETE SET NULL), so delete children first.
      await prisma.product.deleteMany({ where: { retailer_id: rid, parent_product_id: { not: null } } });
      await prisma.product.deleteMany({ where: { retailer_id: rid } });
      await prisma.retailer.deleteMany({ where: { retailer_id: rid } });
    }
    if (userIds.length) await prisma.user.deleteMany({ where: { user_id: { in: userIds } } });
  }

  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
