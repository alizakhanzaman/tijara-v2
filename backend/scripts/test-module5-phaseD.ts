/**
 * Module 5 Phase D smoke test — order creation, inventory deduction, confirmation.
 *
 * Two layers:
 *   CORE (no ai-service / no Gemini) — drives order.service.ts directly, so the
 *   finalization/deduction/atomicity/idempotency/isolation wiring is proven fully
 *   offline: [A] draft creation, [B] partial-stock draft, [C] confirm→Order+
 *   deduction+ledger, [D] idempotent double-confirm, [E] atomic rollback,
 *   [F] reject, [G] retailer isolation, plus a low-stock-notification crossing.
 *
 *   LOOP + MULTILINGUAL (needs the ai-service at AI_SERVICE_URL) — drives
 *   processMessageEvent end-to-end: [H] confirm, [I] reject, [J] modify (merge / explicit replace),
 *   [K] expiry, [L] confirm/reject/modify across English/Urdu/Roman-Urdu. These
 *   are deterministic when the ai-service runs with AI_STUB_MODE=true; against
 *   real Gemini they SKIP (not fail) on 403/429. Skipped entirely if the
 *   ai-service is unreachable.
 *
 * Run from backend/ (fully offline):
 *   AI_STUB_MODE=true on the ai-service, then: npx tsx scripts/test-module5-phaseD.ts
 */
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
  const order = await import("../src/modules/agent/order.service.ts");
  const { processMessageEvent } = await import("../src/modules/agent/agent.service.ts");
  const { extractOrderIntent } = await import("../src/modules/agent/agent.aiClient.ts");
  const { DraftStatus } = await import("../generated/prisma/enums.ts");
  type MentionMatch = import("../src/modules/agent/matching.service.ts").MentionMatch;

  const stamp = Date.now();
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };
  const isGeminiUnavailable = (err: unknown) =>
    /429|RESOURCE_EXHAUSTED|quota|503|UNAVAILABLE|high demand|403|401|PERMISSION_DENIED|API key not valid|API_KEY_INVALID/i.test(
      String((err as Error)?.message ?? err),
    );

  // Two isolated retailers for the isolation test.
  const retailers: { id: string; userId: string }[] = [];

  async function seedRetailer(tag: string) {
    const u = await prisma.user.create({
      data: {
        email: `m5d-${tag}-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: `M5D ${tag}`,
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
    stock: number,
    threshold = 5,
  ) =>
    prisma.product.create({
      data: {
        retailer_id: retailerId,
        product_name: name,
        category: "grocery",
        description: `${name} desc`,
        sku: `M5D-${name}-${retailerId.slice(0, 6)}-${stamp}`,
        price,
        stock_quantity: stock,
        low_stock_threshold: threshold,
      },
    });
  const mkCustomer = (retailerId: string, ident: string) =>
    prisma.customer.create({
      data: { retailer_id: retailerId, platform_identifier: ident, platform: "WHATSAPP", display_name: ident },
    });
  const mkSession = (retailerId: string, customerId: string) =>
    prisma.agentSession.create({
      data: {
        retailer_id: retailerId,
        customer_id: customerId,
        session_status: "ACTIVE",
        context_prompt: "test",
        expires_at: new Date(Date.now() + 30 * 60 * 1000),
      },
    });
  const mm = (
    p: { product_id: string; product_name: string; price: { toString(): string }; stock_quantity: number },
    quantity: number,
  ): MentionMatch => ({
    mention: p.product_name,
    quantity,
    status: "matched",
    tier: 1,
    score: null,
    product: {
      product_id: p.product_id,
      product_name: p.product_name,
      price: p.price.toString(),
      stock_quantity: p.stock_quantity,
    },
  });

  try {
    const R1 = await seedRetailer("r1");
    const R2 = await seedRetailer("r2");
    const sugar = await mkProduct(R1, "Sugar", 250, 100);
    const oil = await mkProduct(R1, "Sunflower Oil", 600, 5);
    const rice = await mkProduct(R1, "Basmati Rice", 400, 0);
    const milk = await mkProduct(R1, "Milk", 200, 6, 5); // will cross low-stock threshold
    const cust1 = await mkCustomer(R1, `c1-${stamp}`);
    const sess1 = await mkSession(R1, cust1.customer_id);

    // ---- [A] Draft creation -------------------------------------------------
    console.log("\n[A] Draft creation");
    const a = await order.createDraftForMatches({
      retailerId: R1,
      customerId: cust1.customer_id,
      sessionId: sess1.session_id,
      matches: [mm(sugar, 2)],
    });
    check("draft created (draftId present)", !!a.draftId);
    const aDraft = a.draftId
      ? await prisma.draftOrder.findUnique({ where: { draft_id: a.draftId } })
      : null;
    const aContent = aDraft?.draft_content as { items: { line_total: string }[]; total: string } | undefined;
    check("draft is PENDING", aDraft?.draft_status === "PENDING");
    check("total = 500.00", aContent?.total === "500.00", aContent?.total);
    check("line_total = 500.00", aContent?.items[0]?.line_total === "500.00");
    const mins = aDraft ? (aDraft.expires_at.getTime() - Date.now()) / 60000 : 0;
    check("expires_at ≈ now+30m", mins > 28 && mins <= 30, `${mins.toFixed(1)}m`);
    check("dispatch asks to confirm", /confirm/i.test(a.dispatchText));

    // ---- [B] Partial stock at draft (FR-44) --------------------------------
    console.log("\n[B] Partial-stock draft (in-stock subset drafted, rest flagged)");
    const b = await order.createDraftForMatches({
      retailerId: R1,
      customerId: cust1.customer_id,
      sessionId: sess1.session_id,
      matches: [mm(sugar, 2), mm(rice, 1), mm(oil, 10)], // rice OOS, oil insufficient
    });
    const bDraft = b.draftId ? await prisma.draftOrder.findUnique({ where: { draft_id: b.draftId } }) : null;
    const bItems = (bDraft?.draft_content as { items: { product_id: string }[] })?.items ?? [];
    check("only the in-stock line drafted", b.draftedLineCount === 1 && bItems.length === 1);
    check("drafted line is Sugar", bItems[0]?.product_id === sugar.product_id);
    check("rice + oil flagged in reply", /Rice/i.test(b.dispatchText) && /Oil/i.test(b.dispatchText));

    // ---- [C] Confirm → Order + deduction + ledger --------------------------
    console.log("\n[C] Finalize: Order + OrderItems + deduction + SALE ledger + low-stock notif");
    const c = await order.createDraftForMatches({
      retailerId: R1,
      customerId: cust1.customer_id,
      sessionId: sess1.session_id,
      matches: [mm(sugar, 2), mm(milk, 2)], // milk 6->4 crosses threshold 5
    });
    const cRes = await order.finalizeDraft(R1, c.draftId!);
    check("finalize status = finalized", cRes.status === "finalized");
    const orderId = cRes.status === "finalized" ? cRes.orderId : "";
    const createdOrder = await prisma.order.findFirst({ where: { order_id: orderId }, include: { order_items: true } });
    check("Order CONFIRMED, origin WHATSAPP", createdOrder?.order_status === "CONFIRMED" && createdOrder?.origin_channel === "WHATSAPP");
    // Sugar 2×250 + Milk 2×200 = 900. Compare numerically (Decimal toString drops trailing zeros).
    check("total_amount = 900", Number(createdOrder?.total_amount) === 900, createdOrder?.total_amount.toString());
    check("2 OrderItems", createdOrder?.order_items.length === 2);
    const sugarAfter = await prisma.product.findUnique({ where: { product_id: sugar.product_id } });
    const milkAfter = await prisma.product.findUnique({ where: { product_id: milk.product_id } });
    check("Sugar stock 100 → 98", sugarAfter?.stock_quantity === 98, String(sugarAfter?.stock_quantity));
    check("Milk stock 6 → 4", milkAfter?.stock_quantity === 4, String(milkAfter?.stock_quantity));
    const saleLedger = await prisma.stockLedger.findMany({ where: { reference_id: orderId, reference_type: "ORDER" } });
    check("2 SALE ledger rows, negative qty", saleLedger.length === 2 && saleLedger.every((l) => l.change_type === "SALE" && l.quantity_changed < 0));
    const draftC = await prisma.draftOrder.findUnique({ where: { draft_id: c.draftId! } });
    check("draft now CONFIRMED", draftC?.draft_status === "CONFIRMED");
    const lowNotif = await prisma.notification.findFirst({ where: { product_id: milk.product_id, notification_type: "LOW_STOCK" } });
    check("low-stock notification fired for Milk (reused Module 4 path)", !!lowNotif);

    // ---- [D] Idempotent double-confirm -------------------------------------
    console.log("\n[D] Double-confirm is a no-op");
    const dRes = await order.finalizeDraft(R1, c.draftId!);
    check("second finalize = noop", dRes.status === "noop");
    const orderCount = await prisma.order.count({ where: { draft_id: c.draftId! } });
    const sugarStill = await prisma.product.findUnique({ where: { product_id: sugar.product_id } });
    check("no 2nd order, stock not deducted again", orderCount === 1 && sugarStill?.stock_quantity === 98);

    // ---- [E] Atomic rollback ------------------------------------------------
    console.log("\n[E] Atomicity: a mid-tx failure rolls back (no partial order/deduction)");
    const e = await order.createDraftForMatches({
      retailerId: R1,
      customerId: cust1.customer_id,
      sessionId: sess1.session_id,
      matches: [mm({ ...sugar, stock_quantity: 98 }, 3)],
    });
    // Simulate a concurrent finalize having already created the Order for this draft:
    // the finalize tx will flip the draft, then hit the unique draft_id on order.create
    // and roll everything back — draft stays PENDING, no stock moves.
    await prisma.order.create({
      data: {
        retailer_id: R1,
        customer_id: cust1.customer_id,
        session_id: sess1.session_id,
        draft_id: e.draftId!,
        order_status: "CONFIRMED",
        origin_channel: "WHATSAPP",
        total_amount: "750.00",
      },
    });
    const eRes = await order.finalizeDraft(R1, e.draftId!);
    const eDraft = await prisma.draftOrder.findUnique({ where: { draft_id: e.draftId! } });
    const sugarAfterE = await prisma.product.findUnique({ where: { product_id: sugar.product_id } });
    check("finalize = noop (unique violation caught)", eRes.status === "noop");
    check("draft rolled back to PENDING (not CONFIRMED)", eDraft?.draft_status === "PENDING", eDraft?.draft_status);
    check("no phantom deduction (Sugar still 98)", sugarAfterE?.stock_quantity === 98, String(sugarAfterE?.stock_quantity));

    // ---- [F] Reject (direct) ------------------------------------------------
    console.log("\n[F] Reject cancels the draft, no order/stock change");
    const f = await order.createDraftForMatches({
      retailerId: R1,
      customerId: cust1.customer_id,
      sessionId: sess1.session_id,
      matches: [mm({ ...sugar, stock_quantity: 98 }, 1)],
    });
    await order.setDraftStatus(R1, f.draftId!, DraftStatus.CANCELLED);
    const fDraft = await prisma.draftOrder.findUnique({ where: { draft_id: f.draftId! } });
    const sugarAfterF = await prisma.product.findUnique({ where: { product_id: sugar.product_id } });
    check("draft CANCELLED", fDraft?.draft_status === "CANCELLED");
    check("no order for it, stock unchanged", (await prisma.order.count({ where: { draft_id: f.draftId! } })) === 0 && sugarAfterF?.stock_quantity === 98);

    // ---- [G] Retailer isolation (FR-54) ------------------------------------
    console.log("\n[G] Retailer isolation");
    const g = await order.createDraftForMatches({
      retailerId: R1,
      customerId: cust1.customer_id,
      sessionId: sess1.session_id,
      matches: [mm({ ...sugar, stock_quantity: 98 }, 1)],
    });
    const crossFinalize = await order.finalizeDraft(R2, g.draftId!); // R2 tries to finalize R1's draft
    check("R2 cannot finalize R1's draft (noop)", crossFinalize.status === "noop");
    const crossFind = await order.findPendingDraft(R2, cust1.customer_id);
    check("R2 cannot see R1's pending draft", crossFind === null);
    const gDraftStill = await prisma.draftOrder.findUnique({ where: { draft_id: g.draftId! } });
    check("R1's draft still PENDING after R2's attempt", gDraftStill?.draft_status === "PENDING");
    await order.setDraftStatus(R1, g.draftId!, DraftStatus.CANCELLED); // clean up this pending draft

    // ---- LOOP + MULTILINGUAL (need the ai-service) -------------------------
    if (!serviceUp) {
      console.log(`\n[H–L] SKIPPED — ai-service not reachable at ${AI} (run it, ideally AI_STUB_MODE=true)`);
    } else {
      await runLoopTests();
    }

    async function fireMessage(retailerId: string, customerId: string, ident: string, text: string) {
      const ev = await prisma.messageEvent.create({
        data: { retailer_id: retailerId, platform: "WHATSAPP", platform_identifier: ident, raw_content: text, is_processed: false },
        select: { event_id: true },
      });
      return processMessageEvent(ev.event_id);
    }
    // A pending draft tied to a fresh session for the loop customer.
    async function seedPendingDraft(ident: string, qty: number, expiresInMs = 30 * 60 * 1000) {
      const cust = await prisma.customer.upsert({
        where: { retailer_id_platform_identifier_platform: { retailer_id: R1, platform_identifier: ident, platform: "WHATSAPP" } },
        update: {},
        create: { retailer_id: R1, platform_identifier: ident, platform: "WHATSAPP", display_name: ident },
      });
      const sess = await mkSession(R1, cust.customer_id);
      const built = await order.createDraftForMatches({
        retailerId: R1, customerId: cust.customer_id, sessionId: sess.session_id, matches: [mm({ ...sugar, stock_quantity: 98 }, qty)],
      });
      if (expiresInMs !== 30 * 60 * 1000) {
        await prisma.draftOrder.update({ where: { draft_id: built.draftId! }, data: { expires_at: new Date(Date.now() + expiresInMs) } });
      }
      return { cust, sess, draftId: built.draftId! };
    }

    async function runLoopTests() {
      try {
        // [H] Confirm through the loop
        console.log("\n[H] Loop: confirm → order + session COMPLETED + confirmation logged");
        const h = await seedPendingDraft(`loop-confirm-${stamp}`, 1);
        const hOut = await fireMessage(R1, h.cust.customer_id, `loop-confirm-${stamp}`, "yes");
        const hDraft = await prisma.draftOrder.findUnique({ where: { draft_id: h.draftId } });
        const hSess = await prisma.agentSession.findUnique({ where: { session_id: h.sess.session_id } });
        const hAgentLog = await prisma.conversationLog.findFirst({ where: { session_id: h.sess.session_id, sender_type: "AGENT" }, orderBy: { timestamp: "desc" } });
        check("confirm → draftAction=confirmed", hOut.draftAction === "confirmed", String(hOut.draftAction));
        check("order created + draft CONFIRMED", !!hOut.orderId && hDraft?.draft_status === "CONFIRMED");
        check("session COMPLETED", hSess?.session_status === "COMPLETED");
        check("confirmation message logged", !!hAgentLog && /confirmed/i.test(hAgentLog.message_content));

        // [I] Reject through the loop
        console.log("\n[I] Loop: reject → draft CANCELLED, session COMPLETED, no order");
        const i = await seedPendingDraft(`loop-reject-${stamp}`, 1);
        const iOut = await fireMessage(R1, i.cust.customer_id, `loop-reject-${stamp}`, "nahi");
        const iDraft = await prisma.draftOrder.findUnique({ where: { draft_id: i.draftId } });
        check("reject → draftAction=cancelled", iOut.draftAction === "cancelled", String(iOut.draftAction));
        check("draft CANCELLED, no order", iDraft?.draft_status === "CANCELLED" && (await prisma.order.count({ where: { draft_id: i.draftId } })) === 0);

        // [J] Modify through the loop. Context-aware policy (2026-08-03): naming an
        // item while a draft is PENDING MERGES into the SAME draft (a non-additive
        // quantity SETS the line); only an explicit replace ("instead"/"only"/
        // "sirf"/"start over") supersedes the old draft and re-drafts from scratch.
        console.log("\n[J] Loop: modify → merge into same draft; explicit replace → supersede");
        const sugarQty = async (draftId: string) => {
          const d = await prisma.draftOrder.findUnique({ where: { draft_id: draftId } });
          const items = (d?.draft_content as { items: { product_id: string; quantity: number }[] } | undefined)?.items ?? [];
          return { status: d?.draft_status, qty: items.find((i) => i.product_id === sugar.product_id)?.quantity, lines: items.length };
        };
        // J1: plain quantity change → same draft, quantity set (1 → 3), still PENDING
        const j = await seedPendingDraft(`loop-modify-${stamp}`, 1);
        const jOut = await fireMessage(R1, j.cust.customer_id, `loop-modify-${stamp}`, "3 kg sugar");
        const jSame = await sugarQty(j.draftId);
        check("modify → merged into the SAME draft (draftAction=added)", jOut.draftAction === "added" && jOut.draftId === j.draftId, `${jOut.draftAction} ${jOut.draftId === j.draftId ? "same" : "different"} draft`);
        check("modify → draft still PENDING, one line", jSame.status === "PENDING" && jSame.lines === 1, `${jSame.status} lines=${jSame.lines}`);
        check("modify → sugar quantity SET to 3 (not bumped to 4)", jSame.qty === 3, String(jSame.qty));
        // J2: explicit replace → old draft CANCELLED, a new draft created
        const j2 = await seedPendingDraft(`loop-replace-${stamp}`, 1);
        const j2Out = await fireMessage(R1, j2.cust.customer_id, `loop-replace-${stamp}`, "5 kg sugar instead");
        const j2Old = await sugarQty(j2.draftId);
        check("replace → old draft superseded (CANCELLED)", j2Old.status === "CANCELLED", String(j2Old.status));
        check("replace → a new draft exists", j2Out.draftAction === "modified" && !!j2Out.draftId && j2Out.draftId !== j2.draftId, String(j2Out.draftAction));
        if (j2Out.draftId) check("replace → new draft has sugar × 5", (await sugarQty(j2Out.draftId)).qty === 5, String((await sugarQty(j2Out.draftId)).qty));

        // [K] Expiry through the loop
        console.log("\n[K] Loop: expired draft → EXPIRED, session closed, restart prompt");
        const k = await seedPendingDraft(`loop-expire-${stamp}`, 1, -60 * 1000); // already expired
        const kOut = await fireMessage(R1, k.cust.customer_id, `loop-expire-${stamp}`, "yes");
        const kDraft = await prisma.draftOrder.findUnique({ where: { draft_id: k.draftId } });
        const kSess = await prisma.agentSession.findUnique({ where: { session_id: k.sess.session_id } });
        check("expired → draftAction=expired", kOut.draftAction === "expired", String(kOut.draftAction));
        check("draft EXPIRED (retained for audit)", kDraft?.draft_status === "EXPIRED");
        check("draft's session closed (EXPIRED)", kSess?.session_status === "EXPIRED");
        check("no order created from expired draft", (await prisma.order.count({ where: { draft_id: k.draftId } })) === 0);

        // [L] Multilingual draft-reply classification
        console.log("\n[L] Multilingual confirm/reject/modify classification");
        const cases: { msg: string; lang: string; expect: string[] }[] = [
          { msg: "yes please", lang: "EN", expect: ["CONFIRM"] },
          { msg: "no cancel it", lang: "EN", expect: ["REJECT", "CANCEL"] },
          { msg: "make it 3 kg sugar", lang: "EN", expect: ["MODIFY"] },
          { msg: "جی ہاں", lang: "UR", expect: ["CONFIRM"] },
          { msg: "نہیں رہنے دو", lang: "UR", expect: ["REJECT", "CANCEL"] },
          { msg: "haan theek hai", lang: "RU", expect: ["CONFIRM"] },
          { msg: "nahi cancel karo", lang: "RU", expect: ["REJECT", "CANCEL"] },
          { msg: "2 kg oil add karo", lang: "RU", expect: ["MODIFY"] },
        ];
        let ok = 0;
        for (const c of cases) {
          const r = await extractOrderIntent(c.msg, true);
          const pass = c.expect.includes(r.intent);
          if (pass) ok += 1;
          console.log(`   [${c.lang}] "${c.msg}" -> ${r.intent} ${pass ? "✓" : "✗ expected " + c.expect.join("/")}`);
        }
        check("multilingual draft-reply intents (>=7/8)", ok >= 7, `${ok}/${cases.length}`);
      } catch (err) {
        if (isGeminiUnavailable(err)) console.log("  SKIP: loop/multilingual (Gemini 403/429/503) — re-run later or use AI_STUB_MODE=true");
        else throw err;
      }
    }

    console.log(`\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}`);
  } finally {
    // Teardown: delete all Phase D rows for both retailers, children first.
    for (const r of retailers) {
      await prisma.orderItem.deleteMany({ where: { order: { retailer_id: r.id } } });
      await prisma.order.deleteMany({ where: { retailer_id: r.id } });
      await prisma.draftOrder.deleteMany({ where: { retailer_id: r.id } });
      await prisma.stockLedger.deleteMany({ where: { retailer_id: r.id } });
      await prisma.notification.deleteMany({ where: { retailer_id: r.id } });
      await prisma.conversationLog.deleteMany({ where: { retailer_id: r.id } });
      await prisma.agentSession.deleteMany({ where: { retailer_id: r.id } });
      await prisma.messageEvent.deleteMany({ where: { retailer_id: r.id } });
      await prisma.customer.deleteMany({ where: { retailer_id: r.id } });
      // The agent's keyword self-heal (ensureKeywordsBackfilled) creates mappings
      // during the loop blocks; they FK to Product, so clear them first.
      await prisma.productKeywordMapping.deleteMany({ where: { retailer_id: r.id } });
      await prisma.productVectorIndex.deleteMany({ where: { retailer_id: r.id } });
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
