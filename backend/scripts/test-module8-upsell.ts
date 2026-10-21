/**
 * Module 8 — real-time co-purchase UPSELL on out-of-stock (agent integration).
 * Fully OFFLINE (no ai-service): the upsell lookup, reply composition, and
 * acceptance path are all deterministic. Drives the services directly.
 *
 * Covers:
 *   [A] findCopurchasePartners — AI_GENERATED bundles (approved + pending) are the
 *       source, ranked by lift; MANUAL bundles excluded; anchors/excludes honored.
 *   [B] createDraftForMatches: a single OOS item → no draft, out-of-stock reply +
 *       upsell line, and an `upsell` payload.
 *   [C] Partial order (in-stock + OOS) → draft created for the in-stock line, the
 *       reply carries the note AND the upsell.
 *   [D] No pairing → plain out-of-stock reply, no forced upsell.
 *   [E] In-stock filter: a partner that's itself out of stock is never suggested.
 *   [F] addProductToExistingDraft appends the line + recomputes the total.
 *   [G] isUpsellAcceptance: "add <name>" / "add it" accept; a bare "yes" does NOT
 *       (stays = confirm).
 *   [H] processMessageEvent end-to-end acceptance: with a pending_upsell in the
 *       session, "add <name>" creates/extends the draft (draftAction upsell_added).
 *
 * Run from backend/:  npx tsx scripts/test-module8-upsell.ts
 */
process.env.OUTBOUND_SEND_MODE = "stub"; // don't attempt real WhatsApp sends in tests

import { MentionMatch } from "../src/modules/agent/matching.service.ts";

async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const {
    createDraftForMatches,
    addProductToExistingDraft,
    findPendingDraft,
  } = await import("../src/modules/agent/order.service.ts");
  const { findCopurchasePartners } = await import(
    "../src/modules/bundle/copurchase.service.ts"
  );
  const { processMessageEvent, isUpsellAcceptance } = await import(
    "../src/modules/agent/agent.service.ts"
  );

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
        email: `m8up-${tag}-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: `M8UP ${tag}`,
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
        sku: `M8UP-${name}-${retailerId.slice(0, 6)}-${stamp}`,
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
    lift: number | null,
    productIds: string[],
  ) =>
    prisma.bundle.create({
      data: {
        retailer_id: retailerId,
        bundle_name: name,
        bundle_price: 100,
        source,
        is_active: isActive,
        ai_metadata:
          lift == null
            ? undefined
            : { method: "apriori", lift, support: 0.3, confidence: 0.8, order_count: 5, member_product_ids: productIds },
        bundle_items: { create: productIds.map((pid) => ({ product_id: pid, quantity: 1 })) },
      },
    });

  const matchFor = (
    p: { product_id: string; product_name: string; price: unknown; stock_quantity: number },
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
      stock_quantity: p.stock_quantity,
    },
  });

  try {
    const R = await seedRetailer("a");
    // Catalog: Naan is out of stock; Chai/Lassi/Anda are in stock.
    const naan = await mkProduct(R, "Naan", 30, 0); // OOS anchor
    const chai = await mkProduct(R, "Chai", 50, 20); // best partner (high lift)
    const lassi = await mkProduct(R, "Lassi", 80, 20); // weaker partner
    const anda = await mkProduct(R, "Anda", 25, 20); // manual-bundle partner (excluded)
    const roti = await mkProduct(R, "Roti", 20, 0); // OOS, partner also OOS
    const butter = await mkProduct(R, "Butter", 200, 0); // OOS partner
    const kulcha = await mkProduct(R, "Kulcha", 40, 0); // OOS, no bundle at all

    // Co-purchase source: AI_GENERATED bundles (one pending, one approved) +
    // a MANUAL bundle that must NOT count.
    await mkBundle(R, "Naan+Chai", "AI_GENERATED", false, 3.0, [naan.product_id, chai.product_id]); // pending AI, high lift
    await mkBundle(R, "Naan+Lassi", "AI_GENERATED", true, 1.5, [naan.product_id, lassi.product_id]); // approved AI, low lift
    await mkBundle(R, "Naan+Anda", "MANUAL", true, null, [naan.product_id, anda.product_id]); // MANUAL — excluded
    await mkBundle(R, "Roti+Butter", "AI_GENERATED", true, 4.0, [roti.product_id, butter.product_id]);

    const ctxCustomer = await prisma.customer.create({
      data: { retailer_id: R, platform_identifier: `m8up-${stamp}`, platform: "WHATSAPP", display_name: "Tester" },
    });
    const ctxSession = await prisma.agentSession.create({
      data: { retailer_id: R, customer_id: ctxCustomer.customer_id, session_status: "COMPLETED", context_prompt: "t", expires_at: new Date() },
    });

    // ---- [A] findCopurchasePartners ---------------------------------------
    console.log("\n[A] Co-purchase partner lookup (AI approved+pending, lift-ranked, MANUAL excluded)");
    const partners = await findCopurchasePartners(R, [naan.product_id]);
    check("returns some partners", partners.length > 0, String(partners.length));
    check("top partner is Chai (highest lift)", partners[0]?.product_id === chai.product_id, partners[0]?.product_name);
    check("Chai lift = 3.0", partners[0]?.lift === 3.0, String(partners[0]?.lift));
    check("Lassi included (approved AI)", partners.some((p) => p.product_id === lassi.product_id));
    check("Anda EXCLUDED (manual bundle)", !partners.some((p) => p.product_id === anda.product_id));
    check("anchor (Naan) not in partners", !partners.some((p) => p.product_id === naan.product_id));
    const excl = await findCopurchasePartners(R, [naan.product_id], { excludeProductIds: [chai.product_id] });
    check("excludeProductIds drops Chai", !excl.some((p) => p.product_id === chai.product_id) && excl.some((p) => p.product_id === lassi.product_id));

    // ---- [B] Single OOS item -> upsell, no draft --------------------------
    console.log("\n[B] Out-of-stock item alone -> OOS reply + upsell, no draft");
    const b = await createDraftForMatches({ retailerId: R, customerId: ctxCustomer.customer_id, sessionId: ctxSession.session_id, matches: [matchFor(naan, 1)] });
    check("no draft created", b.draftId === null);
    check("reply says out of stock", b.dispatchText.includes("out of stock"), b.dispatchText);
    check("reply upsells Chai", b.dispatchText.includes("Chai") && b.dispatchText.toLowerCase().includes("add chai"), b.dispatchText);
    check("upsell payload = Chai", b.upsell?.product_id === chai.product_id, JSON.stringify(b.upsell));

    // ---- [C] Partial order -> draft for in-stock + note + upsell ----------
    console.log("\n[C] In-stock + OOS -> draft for in-stock line, note + upsell");
    const c = await createDraftForMatches({ retailerId: R, customerId: ctxCustomer.customer_id, sessionId: ctxSession.session_id, matches: [matchFor(anda, 2), matchFor(naan, 1)] });
    check("draft created (Anda line)", c.draftId !== null);
    check("reply has order + Anda", c.dispatchText.includes("Your order") && c.dispatchText.includes("Anda"));
    check("reply notes Naan out of stock", c.dispatchText.includes("Naan") && c.dispatchText.includes("out of stock"));
    check("reply still upsells Chai", c.dispatchText.includes("Chai"), c.dispatchText);
    check("upsell payload = Chai", c.upsell?.product_id === chai.product_id);
    // cleanup this draft so it doesn't interfere with [H]'s pending-draft state
    if (c.draftId) await prisma.draftOrder.deleteMany({ where: { draft_id: c.draftId } });

    // ---- [D] No pairing -> plain OOS reply, no upsell ---------------------
    console.log("\n[D] OOS item with no co-purchase pairing -> no forced upsell");
    const d = await createDraftForMatches({ retailerId: R, customerId: ctxCustomer.customer_id, sessionId: ctxSession.session_id, matches: [matchFor(kulcha, 1)] });
    check("no draft", d.draftId === null);
    check("no upsell payload", d.upsell === undefined);
    check("reply is plain OOS (no 'customers often')", !d.dispatchText.includes("customers often"), d.dispatchText);

    // ---- [E] Partner out of stock is never suggested ----------------------
    console.log("\n[E] In-stock filter: an out-of-stock partner is not suggested");
    const ePartners = await findCopurchasePartners(R, [roti.product_id], { inStockOnly: true });
    check("Roti's only partner (Butter) filtered out (OOS)", ePartners.length === 0, JSON.stringify(ePartners));
    const e = await createDraftForMatches({ retailerId: R, customerId: ctxCustomer.customer_id, sessionId: ctxSession.session_id, matches: [matchFor(roti, 1)] });
    check("no upsell when the only partner is OOS", e.upsell === undefined);

    // ---- [F] addProductToExistingDraft ------------------------------------
    console.log("\n[F] addProductToExistingDraft appends + recomputes total");
    const seedDraft = await createDraftForMatches({ retailerId: R, customerId: ctxCustomer.customer_id, sessionId: ctxSession.session_id, matches: [matchFor(anda, 1)] });
    const draftRow = await prisma.draftOrder.findUnique({ where: { draft_id: seedDraft.draftId! } });
    const added = await addProductToExistingDraft(R, draftRow!, matchFor(chai, 1).product!, 1);
    const updated = await prisma.draftOrder.findUnique({ where: { draft_id: added.draftId } });
    const uc = updated!.draft_content as { items: { product_id: string }[]; total: string };
    check("draft now has 2 lines", uc.items.length === 2, String(uc.items.length));
    check("Chai line present", uc.items.some((l) => l.product_id === chai.product_id));
    check("total = 25 + 50 = 75.00", uc.total === "75.00", uc.total);
    check("reply confirms the add", added.dispatchText.includes("Added Chai"));
    await prisma.draftOrder.deleteMany({ where: { draft_id: added.draftId } });

    // ---- [G] Acceptance disambiguation (bare 'yes' != accept) -------------
    console.log("\n[G] isUpsellAcceptance: names item / 'add it' accept; a bare 'yes' does not");
    const chaiUpsell = { product_name: "Chai" };
    check("'add Chai' accepts", isUpsellAcceptance("add Chai", chaiUpsell));
    check("'Chai please' accepts (names it)", isUpsellAcceptance("Chai please", chaiUpsell));
    check("'add it' accepts", isUpsellAcceptance("ok add it", chaiUpsell));
    check("'add karo' accepts (roman urdu)", isUpsellAcceptance("haan add karo", chaiUpsell));
    check("bare 'yes' does NOT accept (stays = confirm)", !isUpsellAcceptance("yes", chaiUpsell));
    check("'no thanks' does NOT accept", !isUpsellAcceptance("no thanks", chaiUpsell));

    // ---- [H] processMessageEvent end-to-end acceptance (offline) ----------
    console.log("\n[H] processMessageEvent: pending upsell + 'add Chai' -> draft with Chai");
    // Fresh ACTIVE session carrying a pending upsell for Chai (as if offered last
    // turn). The acceptance path is deterministic — it never calls the ai-service.
    await prisma.agentSession.create({
      data: {
        retailer_id: R,
        customer_id: ctxCustomer.customer_id,
        session_status: "ACTIVE",
        context_prompt: "t",
        last_activity_at: new Date(),
        expires_at: new Date(Date.now() + 30 * 60 * 1000),
        session_context: { last_intent: "ORDER_NO_STOCK", pending_upsell: { product_id: chai.product_id, product_name: "Chai" } },
      },
    });
    const ev = await prisma.messageEvent.create({
      data: {
        retailer_id: R,
        platform: "WHATSAPP",
        platform_identifier: ctxCustomer.platform_identifier,
        raw_content: "add Chai",
        is_processed: false,
      },
      select: { event_id: true },
    });
    const addOutcome = await processMessageEvent(ev.event_id);
    check("'add Chai' -> draftAction upsell_added", addOutcome.draftAction === "upsell_added", String(addOutcome.draftAction));
    const draft = await findPendingDraft(R, ctxCustomer.customer_id);
    check("a PENDING draft now exists", !!draft);
    const dc = draft?.draft_content as { items: { product_id: string }[] } | undefined;
    check("draft contains Chai", !!dc?.items.some((l) => l.product_id === chai.product_id), JSON.stringify(dc));
    const agentLog = await prisma.conversationLog.findFirst({
      where: { retailer_id: R, sender_type: "AGENT" },
      orderBy: { timestamp: "desc" },
    });
    // No draft existed (nothing-in-stock case) → acceptance CREATES a draft, so
    // the reply is the standard order confirmation featuring Chai (the "Added X"
    // wording is the append path, covered by [F]).
    check("reply is a Chai order confirmation", !!agentLog && agentLog.message_content.includes("Chai") && agentLog.message_content.includes("Reply YES"), agentLog?.message_content);
    // pending_upsell was cleared by the acceptance turn's fresh session_context.
    const sess = await prisma.agentSession.findFirst({
      where: { retailer_id: R, customer_id: ctxCustomer.customer_id, session_status: "ACTIVE" },
      orderBy: { last_activity_at: "desc" },
    });
    const scx = sess?.session_context as { pending_upsell?: unknown } | null;
    check("pending_upsell cleared after acceptance", !scx?.pending_upsell, JSON.stringify(scx));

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
      // processMessageEvent [H] may auto-generate keyword mappings (FE-2 self-heal)
      // when the ai-service is up; OOS drafts fire FE-10 notifications — clear both
      // (and any stock ledger) before the products they FK to.
      await prisma.productKeywordMapping.deleteMany({ where: { retailer_id: r.id } });
      await prisma.productVectorIndex.deleteMany({ where: { retailer_id: r.id } });
      await prisma.notification.deleteMany({ where: { retailer_id: r.id } });
      await prisma.stockLedger.deleteMany({ where: { retailer_id: r.id } });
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
