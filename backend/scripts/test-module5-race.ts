/**
 * Module 5 — last-unit race (SRS v1.2 FR-48 / Algorithm 4 / BR-23).
 *
 * Two customers confirm the LAST unit of a product at the same moment. Asserts:
 *   - exactly ONE Order is created (no overselling),
 *   - stock ends at 0 (never -1),
 *   - the losing finalize rolls back: its draft is NOT confirmed (stays PENDING)
 *     and finalizeDraft reports `restock_needed`,
 *   - the loser's fallback (supersedeAndRedraftAvailable — what the agent runs on
 *     restock_needed) tells the customer the item is gone and re-offers the
 *     still-available items,
 *   - the same guarantee holds for manual orders (POST /orders/manual).
 *
 * Each scenario is repeated ROUNDS times because a race is timing-dependent.
 * Fully OFFLINE — no ai-service. Run from backend/:
 *   npx tsx scripts/test-module5-race.ts
 */
const ROUNDS = Number(process.env.RACE_ROUNDS ?? 10);

async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const order = await import("../src/modules/agent/order.service.ts");
  const { createManualOrder } = await import("../src/modules/order/order.write.service.ts");
  type MentionMatch = import("../src/modules/agent/matching.service.ts").MentionMatch;

  const stamp = Date.now();
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };

  const u = await prisma.user.create({
    data: {
      email: `m5race-${stamp}@tijara.test`,
      password_hash: "x",
      full_name: "M5 Race",
      role: "RETAILER",
      retailer: { create: { account_status: "APPROVED" } },
    },
    include: { retailer: true },
  });
  const R = u.retailer!.retailer_id;

  let n = 0;
  const mkProduct = (name: string, price: number, stock: number) =>
    prisma.product.create({
      data: {
        retailer_id: R, product_name: name, category: "grocery", description: name,
        sku: `RACE-${name}-${stamp}-${n++}`, price, stock_quantity: stock, low_stock_threshold: 0,
      },
    });
  const mkSessionFor = async (ident: string) => {
    const cust = await prisma.customer.create({
      data: { retailer_id: R, platform_identifier: ident, platform: "WHATSAPP", display_name: ident },
    });
    const sess = await prisma.agentSession.create({
      data: {
        retailer_id: R, customer_id: cust.customer_id, session_status: "ACTIVE", context_prompt: "test",
        expires_at: new Date(Date.now() + 30 * 60 * 1000),
      },
    });
    return { cust, sess };
  };
  const mm = (
    p: { product_id: string; product_name: string; price: { toString(): string }; stock_quantity: number },
    quantity: number,
  ): MentionMatch => ({
    mention: p.product_name, quantity, status: "matched", tier: 1, score: null,
    product: { product_id: p.product_id, product_name: p.product_name, price: p.price.toString(), stock_quantity: p.stock_quantity },
  });
  const draftFor = async (ident: string, matches: MentionMatch[]) => {
    const { cust, sess } = await mkSessionFor(ident);
    const built = await order.createDraftForMatches({
      retailerId: R, customerId: cust.customer_id, sessionId: sess.session_id, matches,
    });
    return built.draftId!;
  };

  try {
    // ---- [A] Agent drafts: two customers confirm the last unit simultaneously ----
    console.log(`\n[A] Two PENDING drafts, stock 1, finalize both with Promise.all (${ROUNDS} rounds)`);
    let oneOrder = 0, stockZero = 0, loserPending = 0, loserRestock = 0, loserReply = 0, remainingOffered = 0;
    for (let i = 0; i < ROUNDS; i++) {
      const sugar = await mkProduct(`Sugar${i}`, 250, 1); // the LAST unit
      const rice = await mkProduct(`Rice${i}`, 400, 50); // plenty — the "remaining item"
      // Customer A wants just the last sugar; customer B wants sugar + 2 rice.
      const dA = await draftFor(`a-${stamp}-${i}`, [mm(sugar, 1)]);
      const dB = await draftFor(`b-${stamp}-${i}`, [mm(sugar, 1), mm(rice, 2)]);

      // A thrown error (e.g. a P2034 deadlock) is recorded as status "error" so it
      // fails the checks below instead of aborting the run.
      const fin = (id: string) =>
        order.finalizeDraft(R, id).catch((e: unknown) => {
          console.log(`   round ${i}: finalize threw ${(e as { code?: string })?.code ?? ""} ${String((e as Error)?.message ?? e).split("\n").filter(Boolean).pop()}`);
          return { status: "error" as const };
        });
      const [rA, rB] = await Promise.all([fin(dA), fin(dB)]);

      const orders = await prisma.order.count({ where: { retailer_id: R, draft_id: { in: [dA, dB] } } });
      const sugarNow = await prisma.product.findUnique({ where: { product_id: sugar.product_id } });
      if (orders === 1) oneOrder++;
      if (sugarNow?.stock_quantity === 0) stockZero++;
      if (i === 0 || orders !== 1 || sugarNow?.stock_quantity !== 0) {
        console.log(`   round ${i}: A=${rA.status} B=${rB.status} orders=${orders} sugar_stock=${sugarNow?.stock_quantity}`);
      }

      const loser = rA.status === "finalized" ? { id: dB, res: rB, wantsRice: true } : { id: dA, res: rA, wantsRice: false };
      const loserDraft = await prisma.draftOrder.findUnique({ where: { draft_id: loser.id } });
      if (loserDraft?.draft_status === "PENDING") loserPending++;
      if (loser.res.status === "restock_needed") loserRestock++;

      // The agent's restock_needed fallback (handlePendingDraftReply → supersedeAndRedraftAvailable).
      if (loserDraft && loser.res.status === "restock_needed") {
        const rd = await order.supersedeAndRedraftAvailable(R, loserDraft);
        if (i === 0) console.log(`   loser reply (round 0):\n${rd.dispatchText.split("\n").map((l) => "     | " + l).join("\n")}`);
        if (/no longer available|none of your items/i.test(rd.dispatchText) && rd.dispatchText.includes(sugar.product_name)) loserReply++;
        if (loser.wantsRice) {
          const nd = rd.newDraftId ? await prisma.draftOrder.findUnique({ where: { draft_id: rd.newDraftId } }) : null;
          const items = (nd?.draft_content as { items: { product_id: string }[] } | undefined)?.items ?? [];
          if (items.length === 1 && items[0].product_id === rice.product_id) remainingOffered++;
        } else if (rd.newDraftId === null) {
          remainingOffered++; // nothing else was on the order → correctly nothing to re-offer
        }
      }
    }
    check(`exactly one Order created (${oneOrder}/${ROUNDS} rounds)`, oneOrder === ROUNDS);
    check(`stock ends at 0, never -1 (${stockZero}/${ROUNDS})`, stockZero === ROUNDS);
    check(`losing finalize rolled back — draft still PENDING (${loserPending}/${ROUNDS})`, loserPending === ROUNDS);
    check(`losing finalize reports restock_needed (${loserRestock}/${ROUNDS})`, loserRestock === ROUNDS);
    check(`loser told the item is no longer available (${loserReply}/${ROUNDS})`, loserReply === ROUNDS);
    check(`loser re-offered the remaining items only (${remainingOffered}/${ROUNDS})`, remainingOffered === ROUNDS);

    // ---- [B] Manual orders (POST /orders/manual) racing for the last unit ----
    console.log(`\n[B] Two manual orders for the last unit with Promise.all (${ROUNDS} rounds)`);
    let mOne = 0, mZero = 0, mClean = 0;
    for (let i = 0; i < ROUNDS; i++) {
      const p = await mkProduct(`Atta${i}`, 900, 1);
      const settled = await Promise.allSettled([
        createManualOrder(R, { items: [{ product_id: p.product_id, quantity: 1 }] }),
        createManualOrder(R, { items: [{ product_id: p.product_id, quantity: 1 }] }),
      ]);
      const orders = await prisma.orderItem.count({ where: { product_id: p.product_id } });
      const now = await prisma.product.findUnique({ where: { product_id: p.product_id } });
      const rejected = settled.filter((s) => s.status === "rejected") as PromiseRejectedResult[];
      const codes = rejected.map((r) => (r.reason as { statusCode?: number })?.statusCode);
      if (orders === 1) mOne++;
      if (now?.stock_quantity === 0) mZero++;
      if (rejected.length === 1 && (codes[0] === 409 || codes[0] === 400)) mClean++;
      if (i === 0 || orders !== 1 || now?.stock_quantity !== 0) {
        console.log(`   round ${i}: ${settled.map((s) => s.status).join("/")} codes=${codes.join(",") || "-"} orders=${orders} stock=${now?.stock_quantity}`);
      }
    }
    check(`exactly one manual order created (${mOne}/${ROUNDS})`, mOne === ROUNDS);
    check(`stock ends at 0, never -1 (${mZero}/${ROUNDS})`, mZero === ROUNDS);
    check(`loser rejected with a clean 409/400 (${mClean}/${ROUNDS})`, mClean === ROUNDS);

    console.log(`\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}`);
  } finally {
    await prisma.orderItem.deleteMany({ where: { order: { retailer_id: R } } });
    await prisma.order.deleteMany({ where: { retailer_id: R } });
    await prisma.draftOrder.deleteMany({ where: { retailer_id: R } });
    await prisma.stockLedger.deleteMany({ where: { retailer_id: R } });
    await prisma.notification.deleteMany({ where: { retailer_id: R } });
    await prisma.agentSession.deleteMany({ where: { retailer_id: R } });
    await prisma.customer.deleteMany({ where: { retailer_id: R } });
    await prisma.productKeywordMapping.deleteMany({ where: { retailer_id: R } });
    await prisma.product.deleteMany({ where: { retailer_id: R } });
    await prisma.retailer.deleteMany({ where: { retailer_id: R } });
    await prisma.user.deleteMany({ where: { user_id: u.user_id } });
  }
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
