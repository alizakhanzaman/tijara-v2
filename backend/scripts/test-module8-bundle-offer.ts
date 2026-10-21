/**
 * Module 8 × Agent (Touchpoint 2) — bundle offer on a single-product draft order.
 * Fully OFFLINE (no ai-service): the bundle lookup, offer composition, acceptance
 * detection, and fold-into-draft are all deterministic. Drives services directly.
 *
 * Covers:
 *   [A] findBundleOfferForProducts — best-saving active bundle containing a drafted
 *       product; ≥2 members + positive saving required; MANUAL + approved-AI count;
 *       tenant isolation.
 *   [B] routeOrderIntentToTurn (ORDER) — a fresh single-product draft whose product
 *       is a combo member gets the offer appended + pending_bundle_offer stashed;
 *       a product in no bundle gets none.
 *   [C] addBundleToExistingDraft — folds the anchor line, adds members at the
 *       distributed combo price summing EXACTLY to bundle_price; all-or-nothing on
 *       stock (an OOS member → ok:false, draft untouched).
 *   [D] isBundleOfferAcceptance — "add the bundle"/"add combo"/naming it/"yes to
 *       bundle" accept; a BARE "yes" does NOT (stays = confirm the original order).
 *   [E] processMessageEvent end-to-end: pending_bundle_offer + "add the bundle" →
 *       draftAction bundle_added, draft now the combo, offer cleared.
 *
 * Run from backend/:  npx tsx scripts/test-module8-bundle-offer.ts
 */
process.env.OUTBOUND_SEND_MODE = "stub";

import { MentionMatch } from "../src/modules/agent/matching.service.ts";

async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const { createDraftForMatches, addBundleToExistingDraft, findPendingDraft } =
    await import("../src/modules/agent/order.service.ts");
  const { findBundleOfferForProducts, getBundleOfferById } = await import(
    "../src/modules/bundle/offers.service.ts"
  );
  const { processMessageEvent, isBundleOfferAcceptance, routeOrderIntentToTurn } =
    await import("../src/modules/agent/agent.service.ts");

  const stamp = Date.now();
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };

  const retailers: { id: string; userId: string }[] = [];
  async function seedRetailer(tag: string) {
    const u = await prisma.user.create({
      data: {
        email: `m8bo-${tag}-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: `M8BO ${tag}`,
        role: "RETAILER",
        retailer: { create: { account_status: "APPROVED" } },
      },
      include: { retailer: true },
    });
    retailers.push({ id: u.retailer!.retailer_id, userId: u.user_id });
    return u.retailer!.retailer_id;
  }
  const mkProduct = (retailerId: string, name: string, price: number, stock: number) =>
    prisma.product.create({
      data: {
        retailer_id: retailerId,
        product_name: name,
        category: "grocery",
        description: name,
        sku: `M8BO-${name}-${retailerId.slice(0, 6)}-${stamp}`,
        price,
        stock_quantity: stock,
        low_stock_threshold: 2,
      },
    });
  const mkBundle = (
    retailerId: string,
    name: string,
    source: "AI_GENERATED" | "MANUAL",
    isActive: boolean,
    price: number,
    productIds: string[],
  ) =>
    prisma.bundle.create({
      data: {
        retailer_id: retailerId,
        bundle_name: name,
        bundle_price: price,
        source,
        is_active: isActive,
        bundle_items: { create: productIds.map((pid) => ({ product_id: pid, quantity: 1 })) },
      },
    });

  const matchFor = (
    p: { product_id: string; product_name: string; price: number; stock_quantity: number },
    qty: number,
  ): MentionMatch => ({
    mention: p.product_name,
    quantity: qty,
    status: "matched",
    tier: 1,
    score: null,
    product: {
      product_id: p.product_id,
      product_name: p.product_name,
      price: `${p.price}`,
      original_price: `${p.price}`,
      discount_percent: null,
      stock_quantity: p.stock_quantity,
      unit: "unit",
      pack_size: 1,
    },
  });

  try {
    const R = await seedRetailer("a");
    const B = await seedRetailer("b");
    const rice = await mkProduct(R, "Rice", 100, 20);
    const oil = await mkProduct(R, "Oil", 60, 20);
    const sugar = await mkProduct(R, "Sugar", 40, 20); // in no combo
    const ghee = await mkProduct(R, "Ghee", 500, 0); // OOS combo member

    // Combos: a good-saving one (offered), a no-saving one (excluded), a 1-member
    // one (excluded), a MANUAL one (counts), an OOS-member one (all-or-nothing).
    const combo = await mkBundle(R, "Rice+Oil Combo", "AI_GENERATED", true, 128, [rice.product_id, oil.product_id]); // list 160 → save 20%
    await mkBundle(R, "NoSave", "MANUAL", true, 160, [rice.product_id, oil.product_id]); // 0% saving → excluded
    await mkBundle(R, "SoloRice", "MANUAL", true, 90, [rice.product_id]); // 1 member → excluded
    await mkBundle(R, "Rice+Ghee", "MANUAL", true, 500, [rice.product_id, ghee.product_id]); // save but Ghee OOS

    const cust = await prisma.customer.create({
      data: { retailer_id: R, platform_identifier: `m8bo-${stamp}`, platform: "WHATSAPP", display_name: "T" },
    });
    const sess = await prisma.agentSession.create({
      data: { retailer_id: R, customer_id: cust.customer_id, session_status: "ACTIVE", context_prompt: "t", expires_at: new Date(Date.now() + 30 * 60 * 1000) },
    });

    // ---- [A] findBundleOfferForProducts ----------------------------------
    console.log("\n[A] findBundleOfferForProducts (best-saving active combo, ≥2 members, positive saving)");
    const offer = await findBundleOfferForProducts(R, [rice.product_id]);
    check("returns an offer for Rice", offer != null, JSON.stringify(offer));
    check("picks the saving combo (Rice+Oil)", offer?.bundle_id === combo.bundle_id, offer?.bundle_name);
    check("saving_percent = 20", offer?.saving_percent === 20, String(offer?.saving_percent));
    check("has both members", (offer?.members.length ?? 0) === 2);
    check("anchor is Rice", offer?.anchor_product_ids.includes(rice.product_id) === true);
    check("Sugar (in no combo) → null", (await findBundleOfferForProducts(R, [sugar.product_id])) === null);
    // Tenant isolation: another retailer's product id resolves to nothing here.
    check("tenant isolation: foreign product id → null", (await findBundleOfferForProducts(B, [rice.product_id])) === null);
    check("getBundleOfferById cross-tenant → null", (await getBundleOfferById(B, combo.bundle_id)) === null);

    // ---- [B] routeOrderIntentToTurn appends the offer + stashes it --------
    console.log("\n[B] ORDER for a combo member → offer appended + pending_bundle_offer stashed");
    const routed = await routeOrderIntentToTurn(
      R, { customer_id: cust.customer_id }, sess.session_id,
      "ORDER", [{ product_mention: "Rice", quantity: 1, unit: null }], "ORDER",
    );
    check("a draft was created", routed?.draftId != null);
    check("reply appends the combo offer", /Rice\+Oil Combo/.test(routed?.replyText ?? "") && /add the bundle/i.test(routed?.replyText ?? ""), routed?.replyText);
    const rctx = routed?.sessionContext as { pending_bundle_offer?: { bundle_id: string } } | undefined;
    check("pending_bundle_offer stashed", rctx?.pending_bundle_offer?.bundle_id === combo.bundle_id, JSON.stringify(rctx?.pending_bundle_offer));
    if (routed?.draftId) await prisma.draftOrder.deleteMany({ where: { draft_id: routed.draftId } });
    // A product in no combo → no offer.
    const routed2 = await routeOrderIntentToTurn(
      R, { customer_id: cust.customer_id }, sess.session_id,
      "ORDER", [{ product_mention: "Sugar", quantity: 1, unit: null }], "ORDER",
    );
    check("no offer for a non-combo product", !/add the bundle/i.test(routed2?.replyText ?? ""));
    check("no pending_bundle_offer for a non-combo product", (routed2?.sessionContext as { pending_bundle_offer?: unknown })?.pending_bundle_offer === undefined);
    if (routed2?.draftId) await prisma.draftOrder.deleteMany({ where: { draft_id: routed2.draftId } });

    // ---- [C] addBundleToExistingDraft folds + combo-prices ---------------
    console.log("\n[C] addBundleToExistingDraft folds the anchor + prices to bundle_price exactly");
    const seed = await createDraftForMatches({ retailerId: R, customerId: cust.customer_id, sessionId: sess.session_id, matches: [matchFor({ product_id: rice.product_id, product_name: "Rice", price: 100, stock_quantity: 20 }, 1)] });
    const draftRow = await prisma.draftOrder.findUnique({ where: { draft_id: seed.draftId! } });
    const full = await getBundleOfferById(R, combo.bundle_id);
    const folded = await addBundleToExistingDraft(R, draftRow!, full!);
    check("fold ok", folded.ok === true);
    const foldedDraft = await prisma.draftOrder.findUnique({ where: { draft_id: seed.draftId! } });
    const fc = foldedDraft!.draft_content as { items: { product_id: string; line_total: string }[]; total: string };
    check("combo has exactly 2 lines (Rice folded in, not duplicated)", fc.items.length === 2, String(fc.items.length));
    check("Oil added", fc.items.some((l) => l.product_id === oil.product_id));
    check("total = bundle_price 128.00", fc.total === "128.00", fc.total);
    check("reply confirms the combo add", /Added the Rice\+Oil Combo!/.test(folded.dispatchText), folded.dispatchText);
    await prisma.draftOrder.deleteMany({ where: { draft_id: seed.draftId! } });
    // All-or-nothing: Ghee OOS → offer for the Rice+Ghee bundle can't be folded.
    const seed2 = await createDraftForMatches({ retailerId: R, customerId: cust.customer_id, sessionId: sess.session_id, matches: [matchFor({ product_id: rice.product_id, product_name: "Rice", price: 100, stock_quantity: 20 }, 1)] });
    const draftRow2 = await prisma.draftOrder.findUnique({ where: { draft_id: seed2.draftId! } });
    const gheeBundle = await prisma.bundle.findFirst({ where: { retailer_id: R, bundle_name: "Rice+Ghee" } });
    const gheeOffer = await getBundleOfferById(R, gheeBundle!.bundle_id);
    const foldFail = await addBundleToExistingDraft(R, draftRow2!, gheeOffer!);
    check("OOS member → ok:false", foldFail.ok === false);
    check("OOS member → draft untouched (still just Rice)", (await prisma.draftOrder.findUnique({ where: { draft_id: seed2.draftId! } }).then((d) => (d!.draft_content as { items: unknown[] }).items.length)) === 1);
    check("OOS reply names the missing member", /Ghee/.test(foldFail.dispatchText), foldFail.dispatchText);
    await prisma.draftOrder.deleteMany({ where: { draft_id: seed2.draftId! } });

    // ---- [D] Acceptance disambiguation (bare 'yes' != accept) ------------
    console.log("\n[D] isBundleOfferAcceptance: explicit phrases accept; a bare 'yes' does NOT");
    const off = { bundle_name: "Rice+Oil Combo" };
    check("'add the bundle' accepts", isBundleOfferAcceptance("add the bundle", off));
    check("'add combo' accepts", isBundleOfferAcceptance("ok add combo", off));
    check("'ok i will buy this bundle' accepts (the reported bug)", isBundleOfferAcceptance("ok i will buy this bundle", off));
    check("'i'll take the bundle' accepts", isBundleOfferAcceptance("i'll take the bundle", off));
    check("'get me that deal' accepts", isBundleOfferAcceptance("get me that deal", off));
    check("'yes to bundle' accepts", isBundleOfferAcceptance("yes to the bundle", off));
    check("naming the combo accepts", isBundleOfferAcceptance("give me the Rice+Oil Combo", off));
    check("'le lo bundle' accepts (roman urdu)", isBundleOfferAcceptance("bundle le lo", off));
    check("'combo chahiye' accepts (roman urdu)", isBundleOfferAcceptance("mujhe combo chahiye", off));
    check("bare 'yes' does NOT accept (stays = confirm original)", !isBundleOfferAcceptance("yes", off));
    check("'ok' does NOT accept (no bundle word → confirm original)", !isBundleOfferAcceptance("ok", off));
    check("'no thanks' does NOT accept", !isBundleOfferAcceptance("no thanks", off));
    check("'i don't want the bundle' does NOT accept (rejection)", !isBundleOfferAcceptance("i don't want the bundle", off));
    check("'do you have a combo?' does NOT accept (question)", !isBundleOfferAcceptance("do you have a combo?", off));
    check("'what's in the bundle?' does NOT accept (question)", !isBundleOfferAcceptance("what's in the bundle?", off));

    // ---- [E] processMessageEvent end-to-end acceptance (offline) ---------
    console.log("\n[E] processMessageEvent: pending bundle offer + 'add the bundle' → combo folded in");
    const draftForE = await createDraftForMatches({ retailerId: R, customerId: cust.customer_id, sessionId: sess.session_id, matches: [matchFor({ product_id: rice.product_id, product_name: "Rice", price: 100, stock_quantity: 20 }, 1)] });
    await prisma.agentSession.updateMany({
      where: { session_id: sess.session_id },
      data: { session_context: { last_intent: "ORDER_DRAFT", draft_id: draftForE.draftId, pending_bundle_offer: { bundle_id: combo.bundle_id, bundle_name: "Rice+Oil Combo" } } },
    });
    const ev = await prisma.messageEvent.create({
      data: { retailer_id: R, platform: "WHATSAPP", platform_identifier: cust.platform_identifier, raw_content: "add the bundle", is_processed: false },
      select: { event_id: true },
    });
    const outcome = await processMessageEvent(ev.event_id);
    check("'add the bundle' → draftAction bundle_added", outcome.draftAction === "bundle_added", String(outcome.draftAction));
    const finalDraft = await findPendingDraft(R, cust.customer_id);
    const fdc = finalDraft?.draft_content as { items: { product_id: string }[] } | undefined;
    check("draft is now the combo (Rice + Oil)", !!fdc && fdc.items.length === 2 && fdc.items.some((l) => l.product_id === oil.product_id), JSON.stringify(fdc));
    const sctx = (await prisma.agentSession.findFirst({ where: { retailer_id: R, customer_id: cust.customer_id, session_status: "ACTIVE" }, orderBy: { last_activity_at: "desc" } }))?.session_context as { pending_bundle_offer?: unknown } | null;
    check("pending_bundle_offer cleared after acceptance", !sctx?.pending_bundle_offer, JSON.stringify(sctx));

    console.log(`\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}`);
  } finally {
    for (const r of retailers) {
      await prisma.bundleItem.deleteMany({ where: { bundle: { retailer_id: r.id } } });
      await prisma.bundle.deleteMany({ where: { retailer_id: r.id } });
      await prisma.orderItem.deleteMany({ where: { order: { retailer_id: r.id } } });
      await prisma.order.deleteMany({ where: { retailer_id: r.id } });
      await prisma.draftOrder.deleteMany({ where: { retailer_id: r.id } });
      await prisma.conversationLog.deleteMany({ where: { retailer_id: r.id } });
      await prisma.agentSession.deleteMany({ where: { retailer_id: r.id } });
      await prisma.messageEvent.deleteMany({ where: { retailer_id: r.id } });
      await prisma.customer.deleteMany({ where: { retailer_id: r.id } });
      await prisma.productKeywordMapping.deleteMany({ where: { retailer_id: r.id } });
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
