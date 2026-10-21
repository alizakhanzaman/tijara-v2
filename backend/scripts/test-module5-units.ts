/**
 * Module 5 — unit-aware ordering (NER unit/quantity → pack-size reconciliation).
 *
 * FULLY OFFLINE (no ai-service): products are matched via tier-1 name match, so
 * this drives the deterministic Node side — resolveFulfillment + matchMention +
 * createDraftForMatches + buildStockInquiryTurn — with unit-configured products.
 * (Unit EXTRACTION lives in the ai-service/Gemini; that's asserted separately.)
 *
 * Run from backend/:  npx tsx scripts/test-module5-units.ts
 */
async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const units = await import("../src/modules/agent/units.ts");
  const { matchMention } = await import("../src/modules/agent/matching.service.ts");
  const { createDraftForMatches, addMatchesToExistingDraft, removeLinesFromDraft } = await import("../src/modules/agent/order.service.ts");
  const { buildStockInquiryTurn, bindFollowUpReferences, lastReferencedProduct, isBareAffirmation, parseLeadingQuantity, hasAdditiveMarker, hasReplacementMarker, hasRemovalMarker } =
    await import("../src/modules/agent/agent.service.ts");
  const { getActiveOffersForReply } = await import("../src/modules/bundle/offers.service.ts");

  const stamp = Date.now();
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };

  let retailerId = "";
  let userId = "";
  async function makeProduct(name: string, unit: string, packSize: number, stock: number, price = 100) {
    return prisma.product.create({
      data: {
        retailer_id: retailerId,
        product_name: name,
        category: "general",
        description: `${name}`,
        sku: `U-${name}-${stamp}`,
        price,
        stock_quantity: stock,
        low_stock_threshold: 1,
        unit,
        pack_size: packSize,
      },
    });
  }

  // A customer + session so createDraftForMatches has valid FKs. Unique identifier
  // per call (the (retailer, identifier, platform) unique constraint).
  let ctxN = 0;
  async function context() {
    const c = await prisma.customer.create({ data: { retailer_id: retailerId, platform_identifier: `u-${stamp}-${ctxN++}`, platform: "WHATSAPP", display_name: "u" } });
    const s = await prisma.agentSession.create({ data: { retailer_id: retailerId, customer_id: c.customer_id, session_status: "ACTIVE", context_prompt: "t", expires_at: new Date(Date.now() + 3600_000) } });
    return { customerId: c.customer_id, sessionId: s.session_id };
  }

  try {
    const u = await prisma.user.create({
      data: { email: `m5u-${stamp}@tijara.test`, password_hash: "x", full_name: "M5U", role: "RETAILER", retailer: { create: { account_status: "APPROVED" } } },
      include: { retailer: true },
    });
    retailerId = u.retailer!.retailer_id;
    userId = u.user_id;

    // =====================================================================
    // [A] resolveFulfillment (pure) — the core reconciliation rules
    // =====================================================================
    console.log("\n[A] resolveFulfillment (pure)");
    const rice = { unit: "kg", pack_size: 5 };       // sold only in 5kg bags
    const oil = { unit: "l", pack_size: 1 };          // loose, per 1L
    const soap = { unit: "unit", pack_size: 1 };      // plain countable item
    const eggs = { unit: "piece", pack_size: 6 };     // 6-piece cartons

    check("2kg of a 5kg-pack product → not fulfillable (amount_not_in_packs)", units.resolveFulfillment(rice, 2, "kg").issue === "amount_not_in_packs");
    check("10kg of a 5kg-pack product → 2 packs, ok", (() => { const f = units.resolveFulfillment(rice, 10, "kg"); return f.ok && f.packs === 2; })());
    check("5kg → 1 pack, ok", (() => { const f = units.resolveFulfillment(rice, 5, "kg"); return f.ok && f.packs === 1; })());
    check("5000g → 1 pack (unit conversion g→kg)", (() => { const f = units.resolveFulfillment(rice, 5000, "g"); return f.ok && f.packs === 1; })());
    check("2000g → not in 5kg packs", units.resolveFulfillment(rice, 2000, "g").issue === "amount_not_in_packs");
    check("bare '2' on a packaged product → 2 packs", (() => { const f = units.resolveFulfillment(rice, 2, null); return f.ok && f.packs === 2; })());
    check("2 litres of a kg product → incompatible_unit", units.resolveFulfillment(rice, 2, "l").issue === "incompatible_unit");
    check("2L of a per-litre product → 2 packs ok", (() => { const f = units.resolveFulfillment(oil, 2, "l"); return f.ok && f.packs === 2; })());
    check("500ml of a per-1L product → not in packs", units.resolveFulfillment(oil, 500, "ml").issue === "amount_not_in_packs");
    check("plain count item ignores a stray unit (2kg soap → 2 items)", (() => { const f = units.resolveFulfillment(soap, 2, "kg"); return f.ok && f.packs === 2; })());
    check("6 pieces of a 6-piece carton → 1 pack", (() => { const f = units.resolveFulfillment(eggs, 6, "piece"); return f.ok && f.packs === 1; })());
    check("2 pieces of a 6-piece carton → not in packs", units.resolveFulfillment(eggs, 2, "piece").issue === "amount_not_in_packs");
    // Container/whole-item words = N stock items, never an incompatible-unit reject
    // (the reported bug: "add 1 pack of atta" was rejected).
    check("'1 pack' of a 5kg-bag product → 1 stock item (ok, no issue)", (() => { const f = units.resolveFulfillment(rice, 1, "pack"); return f.ok && f.packs === 1 && !f.issue; })());
    check("'2 packs' → 2 stock items", (() => { const f = units.resolveFulfillment(rice, 2, "packs"); return f.ok && f.packs === 2; })());
    check("'1 bag' → 1 stock item", (() => { const f = units.resolveFulfillment(rice, 1, "bag"); return f.ok && f.packs === 1 && !f.issue; })());
    check("'1 piece' of a measured product → 1 stock item (not rejected)", (() => { const f = units.resolveFulfillment(rice, 1, "piece"); return f.ok && f.packs === 1 && !f.issue; })());
    check("'1 pack' of a 6-piece carton product → 1 carton", (() => { const f = units.resolveFulfillment(eggs, 1, "pack"); return f.ok && f.packs === 1 && !f.issue; })());
    check("packLabel(kg,5) = '5kg'", units.packLabel("kg", 5) === "5kg", units.packLabel("kg", 5));
    check("amountLabel(2,'kg') = '2kg'", units.amountLabel(2, "kg") === "2kg", units.amountLabel(2, "kg"));

    // =====================================================================
    // [B] matchMention carries the fulfillment onto the match
    // =====================================================================
    console.log("\n[B] matchMention resolves units against the catalog");
    const pRice = await makeProduct("Rice", "kg", 5, 10, 1450);
    await makeProduct("Oil", "l", 1, 8, 600);
    await makeProduct("Soap", "unit", 1, 20, 90);

    const m2kg = await matchMention(retailerId, "Rice", 2, "kg");
    check("Rice 2kg → matched with unit_issue amount_not_in_packs", m2kg.status === "matched" && m2kg.unit_issue === "amount_not_in_packs");
    check("Rice 2kg → quantity (packs) resolves to 0 (nothing addable)", m2kg.quantity === 0, String(m2kg.quantity));
    const m10kg = await matchMention(retailerId, "Rice", 10, "kg");
    check("Rice 10kg → 2 packs, no issue", m10kg.quantity === 2 && !m10kg.unit_issue);
    const mSoap = await matchMention(retailerId, "Soap", 3, null);
    check("Soap 3 → 3 items (count item, no issue)", mSoap.quantity === 3 && !mSoap.unit_issue);

    // =====================================================================
    // [C] Order draft — mismatch is reported, not rejected outright
    // =====================================================================
    console.log("\n[C] Draft: unit mismatch replies with what IS available");
    const ctx = await context();
    const badBuild = await createDraftForMatches({ retailerId, customerId: ctx.customerId, sessionId: ctx.sessionId, matches: [await matchMention(retailerId, "Rice", 2, "kg")] });
    check("2kg request creates NO draft line", badBuild.draftId === null);
    check("reply names the available pack size (5kg)", /we do have 5kg packs available/i.test(badBuild.dispatchText), badBuild.dispatchText);
    check("reply names the requested 2kg", /don't have 2kg packs of Rice/i.test(badBuild.dispatchText), badBuild.dispatchText);

    const okBuild = await createDraftForMatches({ retailerId, customerId: ctx.customerId, sessionId: ctx.sessionId, matches: [await matchMention(retailerId, "Rice", 10, "kg")] });
    check("10kg request DOES draft (2 packs)", okBuild.draftId !== null && okBuild.draftedLineCount === 1);
    check("draft line shows the pack descriptor (5kg each)", /2 × Rice \(5kg each\)/.test(okBuild.dispatchText), okBuild.dispatchText);

    // =====================================================================
    // [D] Availability inquiry — same unit-aware answer, no draft
    // =====================================================================
    console.log("\n[D] Availability: 'do you have 2kg rice?' → what IS available");
    const avail = await buildStockInquiryTurn(retailerId, [{ product_mention: "Rice", quantity: 2, unit: "kg" }]);
    check("availability reply offers the 5kg pack + live stock", /5kg packs \(10 in stock/i.test(avail.replyText), avail.replyText);
    void pRice;

    // =====================================================================
    // [E] enrichUnitsFromText — recover a unit the NER dropped
    // =====================================================================
    console.log("\n[E] Deterministic unit recovery from raw text");
    const it1 = [{ product_mention: "atta", quantity: 2, unit: "" }];
    units.enrichUnitsFromText(it1, "do you have 2kg atta?");
    check("'2kg' in text recovers unit=kg when NER omitted it", it1[0].unit === "kg", `${it1[0].unit}`);
    const it2 = [{ product_mention: "soap", quantity: 3, unit: "" }];
    units.enrichUnitsFromText(it2, "3 soap please");
    check("no unit in text → stays empty", (it2[0].unit ?? "") === "");
    const it3 = [{ product_mention: "tea", quantity: 500, unit: "" }];
    units.enrichUnitsFromText(it3, "500g tea");
    check("'500g' recovers unit=g", it3[0].unit === "g", `${it3[0].unit}`);

    // =====================================================================
    // [F] "add 1 pack of atta" end-to-end → drafts 1 stock item (the bug)
    // =====================================================================
    console.log("\n[F] 'add 1 pack' drafts one stock item (regression)");
    const ctx2 = await context();
    const packBuild = await createDraftForMatches({ retailerId, customerId: ctx2.customerId, sessionId: ctx2.sessionId, matches: [await matchMention(retailerId, "Rice", 1, "pack")] });
    check("'1 pack of rice' creates a draft (not rejected)", packBuild.draftId !== null && packBuild.draftedLineCount === 1, packBuild.dispatchText);
    check("draft has 1 × Rice (5kg each)", /1 × Rice \(5kg each\)/.test(packBuild.dispatchText), packBuild.dispatchText);
    check("no 'isn't sold by pack' rejection", !/isn't sold/i.test(packBuild.dispatchText), packBuild.dispatchText);

    // =====================================================================
    // [G] Typo-tolerant product-name matching (tier-1 fuzzy, offline)
    // =====================================================================
    // These typos resolve in tier-1 fuzzy (no ai-service). A genuine non-match
    // would fall through to tier-2 FAISS, which needs the ai-service, so it's
    // covered by the live spot-check instead.
    console.log("\n[G] Typo-tolerant product matching");
    const exact = await matchMention(retailerId, "Soap", 1, null);
    check("exact 'Soap' still matches (regression)", exact.product?.product_name === "Soap");
    const soep = await matchMention(retailerId, "soep", 1, null);
    check("'soep' → Soap (1-char typo)", soep.status === "matched" && soep.product?.product_name === "Soap", `${soep.product?.product_name}`);
    const rise = await matchMention(retailerId, "rise", 2, "kg");
    check("'rise' → Rice (typo)", rise.product?.product_name === "Rice", `${rise.product?.product_name}`);
    check("fuzzy match STILL does unit reconciliation ('2kg rise' → 5kg-pack mismatch)", rise.unit_issue === "amount_not_in_packs");
    const oill = await matchMention(retailerId, "oill", 1, "l");
    check("'oill' → Oil (typo)", oill.product?.product_name === "Oil", `${oill.product?.product_name}`);

    // =====================================================================
    // [H] Baked-in pack size in the name is not repeated in replies
    // =====================================================================
    // When a retailer names a product "Atta 5kg" (size in the name) AND we append
    // the pack descriptor separately, the size must NOT read twice ("packs of Atta
    // 5kg, but we do have 5kg packs"). displayProductName strips the trailing size.
    console.log("\n[H] Baked-in pack size not doubled in the reply");
    check("displayProductName strips a trailing pack size", units.displayProductName("Atta 5kg", "kg", 5) === "Atta", units.displayProductName("Atta 5kg", "kg", 5));
    check("displayProductName leaves a plain name alone", units.displayProductName("Atta", "kg", 5) === "Atta");
    check("displayProductName leaves a non-trailing size alone", units.displayProductName("Rice 5kg Basmati", "kg", 5) === "Rice 5kg Basmati");
    await makeProduct("Atta 5kg", "kg", 5, 12, 1100);
    const ctxH = await context();
    const bakedMismatch = await createDraftForMatches({ retailerId, customerId: ctxH.customerId, sessionId: ctxH.sessionId, matches: [await matchMention(retailerId, "Atta 5kg", 4, "kg")] });
    check("mismatch reply says 'packs of Atta' (not 'Atta 5kg')", /don't have 4kg packs of Atta,/i.test(bakedMismatch.dispatchText), bakedMismatch.dispatchText);
    check("mismatch reply does NOT repeat the size in the name", !/of Atta 5kg/i.test(bakedMismatch.dispatchText), bakedMismatch.dispatchText);
    const bakedOk = await createDraftForMatches({ retailerId, customerId: ctxH.customerId, sessionId: ctxH.sessionId, matches: [await matchMention(retailerId, "Atta 5kg", 10, "kg")] });
    check("draft line reads '2 × Atta (5kg each)' (no doubled size)", /2 × Atta \(5kg each\)/.test(bakedOk.dispatchText) && !/Atta 5kg \(/.test(bakedOk.dispatchText), bakedOk.dispatchText);

    // =====================================================================
    // [I] Follow-up reference — "ok do 1 pack" binds to the last product
    // =====================================================================
    console.log("\n[I] Follow-up 'ok do 1 pack' resolves to the discussed product");
    const remembered = { product_id: "p1", product_name: "Atta 5kg" };
    check("bare 'pack' mention rebinds to the remembered product", bindFollowUpReferences([{ product_mention: "pack", quantity: 1, unit: "pack" }], remembered)[0].product_mention === "Atta 5kg");
    check("'1' (bare number) rebinds too", bindFollowUpReferences([{ product_mention: "1", quantity: 1 }], remembered)[0].product_mention === "Atta 5kg");
    check("a real product mention is left untouched", bindFollowUpReferences([{ product_mention: "sugar", quantity: 2, unit: "kg" }], remembered)[0].product_mention === "sugar");
    check("no remembered product → mention unchanged", bindFollowUpReferences([{ product_mention: "pack", quantity: 1 }], null)[0].product_mention === "pack");
    check("lastReferencedProduct pulls the last matched item", lastReferencedProduct({ items: [{ product_id: "a", product_name: "Atta 5kg" }, { product_id: null, product_name: null }] })?.product_id === "a");
    check("lastReferencedProduct is null when nothing matched", lastReferencedProduct({ items: [{ product_id: null, product_name: null }] }) === null);
    // End-to-end: after discussing Atta, "ok do 1 pack" drafts 1 × Atta.
    const attaTurn = await matchMention(retailerId, "Atta 5kg", 4, "kg"); // the mismatch turn that "remembers" Atta
    const rememberedAtta = { product_id: attaTurn.product!.product_id, product_name: attaTurn.product!.product_name };
    const followItem = bindFollowUpReferences([{ product_mention: "pack", quantity: 1, unit: "pack" }], rememberedAtta)[0];
    const ctxI = await context();
    const followBuild = await createDraftForMatches({ retailerId, customerId: ctxI.customerId, sessionId: ctxI.sessionId, matches: [await matchMention(retailerId, followItem.product_mention, followItem.quantity, followItem.unit)] });
    check("'ok do 1 pack' drafts 1 × Atta (not 'we don't stock pack')", followBuild.draftId !== null && /1 × Atta \(5kg each\)/.test(followBuild.dispatchText), followBuild.dispatchText);
    check("follow-up reply never says 'we don't stock that'", !/don't stock/i.test(followBuild.dispatchText), followBuild.dispatchText);

    // =====================================================================
    // [J] Bare affirmation → accept a just-offered product (not an LLM guess)
    // =====================================================================
    // After an AVAILABILITY / unit-mismatch offer ("we have 5kg packs"), a bare
    // "ok do it" / "haan" must be recognised as accepting the offer so the agent
    // drafts it — instead of the LLM inventing an "Order confirmed" reply.
    console.log("\n[J] Bare affirmation detection");
    for (const yes of ["ok do it", "haan", "theek hai", "ok", "yes", "kar do", "haan kardo", "ji", "acha"]) {
      check(`'${yes}' is a bare affirmation`, isBareAffirmation(yes), yes);
    }
    for (const no of ["yes list it", "do you have rice", "where my order summary", "1kg atta", "cancel it", "add sugar"]) {
      check(`'${no}' is NOT a bare affirmation`, !isBareAffirmation(no), no);
    }
    // Quantity parsing (the answer to "how many packs?").
    check("'2' parses to 2", parseLeadingQuantity("2") === 2);
    check("'2 packs' parses to 2", parseLeadingQuantity("2 packs") === 2);
    check("'give me 3' parses to 3", parseLeadingQuantity("give me 3") === 3);
    check("'teen' (Urdu 3) parses to 3", parseLeadingQuantity("teen") === 3);
    check("'ek pack' (Urdu 1) parses to 1", parseLeadingQuantity("ek pack") === 1);
    check("'haan' has no quantity (→ null)", parseLeadingQuantity("haan") === null);
    check("'do you have rice' has no quantity", parseLeadingQuantity("do you have rice") === null);

    // End-to-end (two-step): availability offer remembers Atta → "ok do it" would ask
    // "how many packs?" (session flagged AWAITING_ORDER_QTY) → the answer "2" drafts 2.
    const availTurn = await buildStockInquiryTurn(retailerId, [{ product_mention: "Atta 5kg", quantity: 1, unit: "kg" }]);
    const rememberedFromAvail = lastReferencedProduct(availTurn.sessionContext);
    check("availability turn remembers the offered product", rememberedFromAvail?.product_name === "Atta 5kg", `${rememberedFromAvail?.product_name}`);
    const ctxJ = await context();
    const qty = parseLeadingQuantity("2 packs")!;
    const acceptBuild = await createDraftForMatches({ retailerId, customerId: ctxJ.customerId, sessionId: ctxJ.sessionId, matches: [await matchMention(retailerId, rememberedFromAvail!.product_name, qty, null)] });
    check("answering '2 packs' drafts 2 × Atta (5kg each)", acceptBuild.draftId !== null && /2 × Atta \(5kg each\)/.test(acceptBuild.dispatchText), acceptBuild.dispatchText);

    // =====================================================================
    // [K] Follow-up "aur X bhi" ADDS to the pending draft (not a new one)
    // =====================================================================
    console.log("\n[K] Naming more items merges into the SAME draft");
    check("'Or 5kg atta bhi' reads as additive", hasAdditiveMarker("Or 5kg atta bhi"));
    check("'add rice' is additive", hasAdditiveMarker("add rice"));
    check("'2kg sugar' is NOT additive", !hasAdditiveMarker("2kg sugar"));
    check("'instead give me rice' is a replacement", hasReplacementMarker("instead give me rice"));
    check("'only atta' is a replacement", hasReplacementMarker("only atta"));
    check("'aur atta bhi' is NOT a replacement", !hasReplacementMarker("aur atta bhi"));

    const ctxK = await context();
    const soapDraft = await createDraftForMatches({ retailerId, customerId: ctxK.customerId, sessionId: ctxK.sessionId, matches: [await matchMention(retailerId, "Soap", 2, null)] });
    check("base draft created (2 × Soap)", soapDraft.draftId !== null && /2 × Soap/.test(soapDraft.dispatchText), soapDraft.dispatchText);
    const draftRow = await prisma.draftOrder.findUnique({ where: { draft_id: soapDraft.draftId! } });
    // "aur 5kg atta bhi" → merge atta into the SAME draft.
    const merged = await addMatchesToExistingDraft(retailerId, draftRow!, [await matchMention(retailerId, "Atta 5kg", 1, null)]);
    check("merge reuses the SAME draft id (no new draft)", merged.draftId === soapDraft.draftId);
    check("merged order shows BOTH Soap and Atta", /Soap/.test(merged.dispatchText) && /Atta/.test(merged.dispatchText), merged.dispatchText);
    check("merged reply re-asks to confirm", /Reply YES to confirm/i.test(merged.dispatchText));
    const pendingCount = await prisma.draftOrder.count({ where: { customer_id: ctxK.customerId, draft_status: "PENDING" } });
    check("still exactly ONE pending draft (not two)", pendingCount === 1, `pending=${pendingCount}`);

    // existingQtyMode: 'add' bumps a product already on the draft; 'set' replaces it.
    const dr2 = await prisma.draftOrder.findUnique({ where: { draft_id: soapDraft.draftId! } });
    const addMode = await addMatchesToExistingDraft(retailerId, dr2!, [await matchMention(retailerId, "Soap", 1, null)], { existingQtyMode: "add" });
    check("existingQtyMode 'add' bumps Soap 2 → 3", /3 × Soap/.test(addMode.dispatchText), addMode.dispatchText);
    const dr3 = await prisma.draftOrder.findUnique({ where: { draft_id: soapDraft.draftId! } });
    const setMode = await addMatchesToExistingDraft(retailerId, dr3!, [await matchMention(retailerId, "Soap", 2, null)], { existingQtyMode: "set" });
    check("existingQtyMode 'set' replaces Soap qty → 2", /2 × Soap/.test(setMode.dispatchText), setMode.dispatchText);

    // =====================================================================
    // [L] Single-line removal ("remove sugar" / "sugar hata do")
    // =====================================================================
    console.log("\n[L] Removing a line from the pending draft");
    check("'remove sugar' has a removal marker", hasRemovalMarker("remove sugar"));
    check("'sugar hata do' has a removal marker", hasRemovalMarker("sugar hata do"));
    check("'nikaal do atta' has a removal marker", hasRemovalMarker("nikaal do atta"));
    check("'cancel' has NO removal marker (→ whole-order cancel)", !hasRemovalMarker("cancel"));
    check("'aur atta bhi' has NO removal marker", !hasRemovalMarker("aur atta bhi"));

    // Draft: 2 × Soap + 1 × Atta → remove Soap → leaves 1 × Atta, SAME draft.
    const ctxL = await context();
    const twoLine = await createDraftForMatches({ retailerId, customerId: ctxL.customerId, sessionId: ctxL.sessionId, matches: [await matchMention(retailerId, "Soap", 2, null), await matchMention(retailerId, "Atta 5kg", 1, null)] });
    check("two-line draft created (Soap + Atta)", twoLine.draftId !== null && /Soap/.test(twoLine.dispatchText) && /Atta/.test(twoLine.dispatchText), twoLine.dispatchText);
    const soapId = (await prisma.product.findFirst({ where: { retailer_id: retailerId, product_name: "Soap" } }))!.product_id;
    const drL = await prisma.draftOrder.findUnique({ where: { draft_id: twoLine.draftId! } });
    const removed = await removeLinesFromDraft(retailerId, drL!, [soapId]);
    check("removal reuses the SAME draft id", removed.draftId === twoLine.draftId && !removed.emptied);
    check("order lines drop Soap, keep Atta", !/× Soap/.test(removed.dispatchText) && /1 × Atta/.test(removed.dispatchText), removed.dispatchText);
    check("removed reply notes 'Removed Soap.'", /Removed Soap\./.test(removed.dispatchText), removed.dispatchText);
    const stillPending = await prisma.draftOrder.findUnique({ where: { draft_id: twoLine.draftId! } });
    check("draft still PENDING after partial removal", stillPending!.draft_status === "PENDING");

    // Removing the LAST remaining line empties + cancels the draft.
    const attaId = (await prisma.product.findFirst({ where: { retailer_id: retailerId, product_name: "Atta 5kg" } }))!.product_id;
    const drL2 = await prisma.draftOrder.findUnique({ where: { draft_id: twoLine.draftId! } });
    const emptied = await removeLinesFromDraft(retailerId, drL2!, [attaId]);
    check("removing the last line reports emptied", emptied.emptied === true);
    const cancelledDraft = await prisma.draftOrder.findUnique({ where: { draft_id: twoLine.draftId! } });
    check("emptied draft is CANCELLED", cancelledDraft!.draft_status === "CANCELLED");

    // =====================================================================
    // [M] Active bundle offers surfaced alongside a QUESTION answer
    // =====================================================================
    console.log("\n[M] Live bundle offers for a general QUESTION");
    const riceId = (await prisma.product.findFirst({ where: { retailer_id: retailerId, product_name: "Rice" } }))!.product_id;
    const oilId = (await prisma.product.findFirst({ where: { retailer_id: retailerId, product_name: "Oil" } }))!.product_id;
    const soapId2 = (await prisma.product.findFirst({ where: { retailer_id: retailerId, product_name: "Soap" } }))!.product_id;
    await prisma.bundle.create({ data: { retailer_id: retailerId, bundle_name: "Combo Pack", bundle_price: "1900", source: "MANUAL", is_active: true, bundle_items: { create: [{ product_id: riceId, quantity: 1 }, { product_id: oilId, quantity: 1 }] } } });
    await prisma.bundle.create({ data: { retailer_id: retailerId, bundle_name: "Clean Combo", bundle_price: "150", source: "MANUAL", is_active: true, bundle_items: { create: [{ product_id: soapId2, quantity: 2 }] } } });
    await prisma.bundle.create({ data: { retailer_id: retailerId, bundle_name: "Dead Combo", bundle_price: "999", source: "MANUAL", is_active: false, bundle_items: { create: [{ product_id: riceId, quantity: 1 }] } } });

    const generalOffers = await getActiveOffersForReply(retailerId, "do you deliver?", 2);
    check("a general question returns up to 2 active offers", generalOffers.length === 2, `${generalOffers.length}`);
    check("inactive bundle is never surfaced", !generalOffers.some((o) => /Dead Combo/.test(o)), generalOffers.join(" | "));
    check("offer line shows name + price", /🎁 .+ Rs\. /.test(generalOffers[0]), generalOffers[0]);
    const soapOffers = await getActiveOffersForReply(retailerId, "is soap good for hands?", 2);
    check("a question naming Soap ranks the Soap bundle first", /Clean Combo/.test(soapOffers[0]), soapOffers[0]);
    const oneOffer = await getActiveOffersForReply(retailerId, "hello", 1);
    check("max=1 returns a single offer", oneOffer.length === 1, `${oneOffer.length}`);

    // Applied promotions are ALSO surfaced as live offers (Touchpoint 1 extension).
    const promotionService = await import("../src/modules/promotion/promotion.service.ts");
    const attaPromoId = (await prisma.product.findFirst({ where: { retailer_id: retailerId, product_name: "Atta 5kg" } }))!.product_id;
    const sug = await prisma.promotionSuggestion.create({ data: { retailer_id: retailerId, product_id: attaPromoId, suggestion_type: "DISCOUNT", suggested_discount: 25, rationale: "test" } });
    await promotionService.applyPromotion(retailerId, sug.suggestion_id, { duration_days: 7 });
    const withPromo = await getActiveOffersForReply(retailerId, "do you deliver?", 3);
    check("applied promotion surfaced as a 🏷️ offer", withPromo.some((o) => /🏷️ 25% OFF Atta/.test(o)), withPromo.join(" | "));
    const attaOffers = await getActiveOffersForReply(retailerId, "do you have atta?", 3);
    check("a question naming Atta ranks the Atta promotion first", /🏷️ 25% OFF Atta/.test(attaOffers[0]), attaOffers[0]);

    console.log(`\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}`);
  } finally {
    if (retailerId) {
      await prisma.draftOrder.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.agentSession.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.customer.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.notification.deleteMany({ where: { retailer_id: retailerId } });
      // Bundles (block [M]) reference products via BundleItem — clear before products.
      await prisma.bundleItem.deleteMany({ where: { bundle: { retailer_id: retailerId } } });
      await prisma.bundle.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.promotionSuggestion.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.product.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.retailer.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.user.deleteMany({ where: { user_id: userId } });
    }
  }

  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
