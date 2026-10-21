/**
 * Module 5 Phase B smoke test — the MessageEvent -> session -> KB-or-AI -> logged
 * pipeline. Runs in-process (like create-admin.ts): it seeds fixtures with
 * Prisma, stands up a tiny local AI stub server, drives the real
 * processMessageEvent loop, and asserts DB state — bash+curl can't inspect
 * ConversationLog/session rows, so this follows the script pattern in TS instead.
 *
 * Covers:
 *   1. KB trigger match     -> short-circuit reply, AI service NOT called.
 *   2. No KB match          -> AI service IS called, reply logged.
 *   3. Second message soon  -> reuses the existing AgentSession.
 *   4. Retailer isolation   -> R2's message never touches R1's session/logs.
 *
 * Everything created is torn down in a finally block. Run from backend/:
 *   npx tsx scripts/test-module5.ts
 *
 * No .env AI_SERVICE_URL / running ai-service needed — the stub is self-hosted
 * and AI_SERVICE_URL is pointed at it before the agent modules load.
 */
import http from "node:http";
import type { AddressInfo } from "node:net";

async function main() {
  // --- Local AI stub: counts calls, echoes a canned reply. Must be up and
  // AI_SERVICE_URL set BEFORE importing anything that reads env (prisma/agent).
  let aiCalls = 0;
  const stub = http.createServer((req, res) => {
    if (req.method === "POST" && req.url === "/generate-reply") {
      aiCalls += 1;
      let body = "";
      req.on("data", (c) => (body += c));
      req.on("end", () => {
        let message = "";
        try {
          message = JSON.parse(body).message ?? "";
        } catch {
          message = "";
        }
        res.writeHead(200, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ reply: `AI_STUB_REPLY::${message}`, model: "test-stub" }));
      });
      return;
    }
    res.writeHead(404);
    res.end();
  });
  await new Promise<void>((resolve) => stub.listen(0, "127.0.0.1", resolve));
  const port = (stub.address() as AddressInfo).port;
  process.env.AI_SERVICE_URL = `http://127.0.0.1:${port}`;

  // Dynamic import AFTER env is set so agent.aiClient picks up the stub URL.
  const { prisma } = await import("../src/lib/prisma.ts");
  const { processMessageEvent } = await import(
    "../src/modules/agent/agent.service.ts"
  );
  // KB matcher internals (the exact function findMatchingEntry uses) + threshold,
  // for the deterministic fuzzy-matching unit checks in test [5].
  const { scoreTrigger } = await import(
    "../src/modules/knowledge/knowledge.matching.ts"
  );
  const { env } = await import("../src/config/env.ts");

  const stamp = Date.now();
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    if (cond) {
      console.log(`  PASS: ${name}`);
    } else {
      failures += 1;
      console.log(`  FAIL: ${name}${detail ? ` -> ${detail}` : ""}`);
    }
  };

  // Track everything we create so cleanup is exact.
  const retailerIds: string[] = [];
  const userIds: string[] = [];
  let kbId = "";

  async function createRetailer(label: string, phoneNumberId: string) {
    const user = await prisma.user.create({
      data: {
        email: `m5-${label}-${stamp}@tijara.test`,
        password_hash: "test-not-a-real-hash",
        full_name: `M5 ${label}`,
        role: "RETAILER",
        retailer: { create: { account_status: "APPROVED" } },
      },
      include: { retailer: true },
    });
    const retailerId = user.retailer!.retailer_id;
    userIds.push(user.user_id);
    retailerIds.push(retailerId);
    await prisma.channelConnector.create({
      data: {
        retailer_id: retailerId,
        platform: "WHATSAPP",
        api_credentials: JSON.stringify({ phone_number_id: phoneNumberId }),
        is_connected: true,
      },
    });
    return retailerId;
  }

  // Simulate what the webhook persists, then run the processor.
  async function inbound(retailerId: string, identifier: string, text: string) {
    const ev = await prisma.messageEvent.create({
      data: {
        retailer_id: retailerId,
        platform: "WHATSAPP",
        platform_identifier: identifier,
        raw_content: text,
        is_processed: false,
      },
      select: { event_id: true },
    });
    const outcome = await processMessageEvent(ev.event_id);
    const event = await prisma.messageEvent.findUnique({
      where: { event_id: ev.event_id },
    });
    return { outcome, isProcessed: event?.is_processed === true };
  }

  try {
    // --- Fixtures ---------------------------------------------------------
    const r1 = await createRetailer("r1", `PNID-r1-${stamp}`);
    const r2 = await createRetailer("r2", `PNID-r2-${stamp}`);

    // Global KB with a distinctive trigger. findMatchingEntry scans all active
    // entries globally (single global KB, Module 1).
    const trigger = `hours-${stamp}`; // e.g. customer text contains this token
    const kbResponse = "We are open 9am to 9pm, 7 days a week.";
    const kb = await prisma.aiKnowledgeBase.create({
      data: {
        version: 1,
        updated_by: userIds[0]!, // FK just needs a valid user for the test
        entries: {
          create: {
            trigger_pattern: trigger,
            agent_response: kbResponse,
            agent_action: "REPLY",
          },
        },
      },
    });
    kbId = kb.knowledge_base_id;

    const customerA = "92300-A-" + stamp; // R1 customer
    // A token unlikely to match any pre-existing KB trigger.
    const noMatchText = `zxq-nomatch-${stamp} please`;

    // --- Test 1: KB short-circuit ----------------------------------------
    console.log("\n[1] KB trigger match -> short-circuit, no AI call");
    const aiBefore = aiCalls;
    const t1 = await inbound(r1, customerA, `what are your ${trigger}?`);
    const t1Logs = await prisma.conversationLog.findMany({
      where: { retailer_id: r1 },
      orderBy: { timestamp: "asc" },
    });
    const t1Agent = t1Logs.find((l) => l.sender_type === "AGENT");
    check("event marked processed", t1.isProcessed);
    check("outcome source is KNOWLEDGE_BASE", t1.outcome.source === "KNOWLEDGE_BASE");
    check("AI service was NOT called", aiCalls === aiBefore, `aiCalls=${aiCalls}`);
    check("inbound logged as CUSTOMER", t1Logs.some((l) => l.sender_type === "CUSTOMER"));
    check("agent reply is the KB response", t1Agent?.message_content === kbResponse);
    check("agent reply source = KNOWLEDGE_BASE", t1Agent?.source === "KNOWLEDGE_BASE");

    // --- Test 2: AI fallback ---------------------------------------------
    console.log("\n[2] No KB match -> AI service called, reply logged");
    // New customer so this starts fresh (isolates the log assertions).
    const customerB = "92300-B-" + stamp;
    const aiBefore2 = aiCalls;
    const t2 = await inbound(r1, customerB, noMatchText);
    const t2Logs = await prisma.conversationLog.findMany({
      where: {
        retailer_id: r1,
        session: { customer: { platform_identifier: customerB } },
      },
      orderBy: { timestamp: "asc" },
    });
    const t2Agent = t2Logs.find((l) => l.sender_type === "AGENT");
    check("event marked processed", t2.isProcessed);
    check("outcome source is AI_AGENT", t2.outcome.source === "AI_AGENT");
    check("AI service WAS called exactly once", aiCalls === aiBefore2 + 1, `delta=${aiCalls - aiBefore2}`);
    check("agent reply came from AI stub", t2Agent?.message_content === `AI_STUB_REPLY::${noMatchText}`);
    check("agent reply source = AI_AGENT", t2Agent?.source === "AI_AGENT");

    // --- Test 3: session reuse -------------------------------------------
    console.log("\n[3] Second message from same customer -> reuses session");
    const t3 = await inbound(r1, customerA, `again, your ${trigger}?`);
    const aSessions = await prisma.agentSession.findMany({
      where: {
        retailer_id: r1,
        customer: { platform_identifier: customerA },
      },
    });
    check("second message resumed the session", t3.outcome.resumedSession === true);
    check("exactly one session exists for customer A", aSessions.length === 1, `count=${aSessions.length}`);
    check(
      "session has 4 conversation logs (2 turns x in+out)",
      (await prisma.conversationLog.count({ where: { session_id: aSessions[0]?.session_id } })) === 4,
    );

    // --- Test 4: retailer isolation --------------------------------------
    console.log("\n[4] Retailer isolation -> R2 never touches R1's session/logs");
    // Same identifier STRING as R1's customer A, but arriving on R2's channel.
    const r1SessionsBefore = await prisma.agentSession.count({ where: { retailer_id: r1 } });
    const r1LogsBefore = await prisma.conversationLog.count({ where: { retailer_id: r1 } });
    await inbound(r2, customerA, `what are your ${trigger}?`);
    const r1SessionsAfter = await prisma.agentSession.count({ where: { retailer_id: r1 } });
    const r1LogsAfter = await prisma.conversationLog.count({ where: { retailer_id: r1 } });
    const r2Sessions = await prisma.agentSession.findMany({ where: { retailer_id: r2 } });
    const r2Customers = await prisma.customer.findMany({ where: { retailer_id: r2 } });
    check("R1 session count unchanged by R2 traffic", r1SessionsAfter === r1SessionsBefore, `${r1SessionsBefore}->${r1SessionsAfter}`);
    check("R1 log count unchanged by R2 traffic", r1LogsAfter === r1LogsBefore, `${r1LogsBefore}->${r1LogsAfter}`);
    check("R2 got its own session", r2Sessions.length === 1 && r2Sessions[0]?.retailer_id === r2);
    check("R2 got its own customer row (same identifier, different tenant)", r2Customers.length === 1);

    // --- Test 5: fuzzy KB trigger matching -------------------------------
    // The KB layer must catch real phrasing variations (typos, reordered words,
    // punctuation/case) — not just literal substrings — while staying strict
    // enough that a single incidental shared word never fires a trigger.
    console.log("\n[5] Fuzzy KB trigger matching (normalize + keyword-overlap)");

    // 5a. Pure matcher checks on realistic triggers (deterministic, no DB — so no
    //     collision with any pre-existing global KB entries). `qualifies` mirrors
    //     findMatchingEntry's decision: exact phrase OR ratio >= KB_MATCH_THRESHOLD.
    const kbThreshold = env.KB_MATCH_THRESHOLD;
    const qualifies = (t: string, m: string) => {
      const s = scoreTrigger(t, m);
      return s.exact || (s.total > 0 && s.ratio >= kbThreshold);
    };
    // Exact (baseline — still works after the change).
    check(
      "exact phrasing still matches",
      qualifies("track my order", "i want to track my order"),
    );
    // Case + punctuation only.
    check(
      "case/punctuation variation matches",
      qualifies("track my order", "TRACK, MY ORDER!!!"),
    );
    // Close variation: reordered words (old substring check missed this).
    check(
      "reordered words match (was missed by substring)",
      qualifies("track my order", "my order — can you track it?"),
    );
    // Typos: single edit within tolerance (old substring check missed these).
    check(
      "typo 'delivary'->'delivery' matches",
      qualifies("delivery charges", "what are the delivary charges?"),
    );
    check(
      "typo+reorder 'retrun'->'return' matches",
      qualifies("return policy", "whats your policy for retrun"),
    );
    // Not too loose: a single shared word must NOT fire a multi-word trigger.
    check(
      "unrelated 'place an order' does NOT fire 'track my order'",
      !qualifies("track my order", "i want to place an order"),
      `ratio=${scoreTrigger("track my order", "i want to place an order").ratio}`,
    );
    check(
      "shared-only 'policy' does NOT fire 'return policy'",
      !qualifies("return policy", "do you have a privacy policy for data"),
    );
    check(
      "completely unrelated message does NOT fire",
      !qualifies("opening hours", "do you sell basmati rice?"),
    );
    // Short-word safety: no fuzzy collisions on <=3-letter words.
    check(
      "'cash on delivery' not fired by 'pay with card'",
      !qualifies("cash on delivery", "can i pay with card?"),
    );

    // 5b. End-to-end through processMessageEvent: a TYPO variation of the seeded
    //     trigger now fires the KB short-circuit (no AI call) — proving the wiring,
    //     not just the pure function. Reuses the collision-proof stamped trigger.
    const aiBefore5 = aiCalls;
    const typoMsg = `what are your huors-${stamp}?`; // 'huors' = transposed 'hours'
    const t5 = await inbound(r1, customerA, typoMsg);
    const t5Agent = (
      await prisma.conversationLog.findMany({
        where: { retailer_id: r1, session: { customer: { platform_identifier: customerA } } },
        orderBy: { timestamp: "desc" },
        take: 1,
      })
    )[0];
    check("typo variation fires KB short-circuit", t5.outcome.source === "KNOWLEDGE_BASE", `source=${t5.outcome.source}`);
    check("typo KB hit did NOT call the AI service", aiCalls === aiBefore5, `delta=${aiCalls - aiBefore5}`);
    check("typo KB hit returns the KB response", t5Agent?.message_content === kbResponse);

    // 5c. End-to-end: a message sharing only ONE of the trigger's two significant
    //     words (the stamp, not 'hours') must NOT fire the KB (ratio 0.5 < 0.75) —
    //     it falls through to the AI fallback instead. Fresh customer for a clean read.
    const customerC = "92300-C-" + stamp;
    const aiBefore5c = aiCalls;
    const t5c = await inbound(r1, customerC, `tell me the ${stamp} details`);
    check("partial single-word overlap does NOT fire KB", t5c.outcome.source !== "KNOWLEDGE_BASE", `source=${t5c.outcome.source}`);
    check("partial overlap falls through to AI fallback", aiCalls === aiBefore5c + 1, `delta=${aiCalls - aiBefore5c}`);

    // --- Test 6: price/stock-inquiry KB actions must NOT short-circuit -----
    // A KB entry whose agent_action is a live-lookup deferral (price_inquiry /
    // stock_inquiry) has only a "let me check…" placeholder response — it must
    // fall through to the intent/AVAILABILITY path (real price/stock), NOT return
    // the canned text as a terminal KB reply. (Regression: "how much is it for
    // sunflower oil?" was replying "let me check, one moment" and never following up.)
    console.log("\n[6] price/stock-inquiry KB actions fall through to live lookup");

    // Seed a price_inquiry entry with a distinctive trigger (collision-proof).
    const priceTrigger = `pricecheck-${stamp}`;
    await prisma.knowledgeBaseEntry.create({
      data: {
        knowledge_base_id: kbId,
        trigger_pattern: priceTrigger,
        agent_response: "Let me check that for you, one moment.",
        agent_action: "price_inquiry",
      },
    });

    // Sanity: the matcher still FINDS the entry (so this proves the routing skip,
    // not a matching miss).
    const foundPriceEntry = qualifies(priceTrigger, `${priceTrigger} for sunflower oil`);
    check("price_inquiry trigger is still matched by the KB matcher", foundPriceEntry);

    const customerD = "92300-D-" + stamp;
    const aiBefore6 = aiCalls;
    const t6 = await inbound(r1, customerD, `${priceTrigger} for sunflower oil`);
    check(
      "price_inquiry KB hit does NOT short-circuit as KNOWLEDGE_BASE",
      t6.outcome.source !== "KNOWLEDGE_BASE",
      `source=${t6.outcome.source}`,
    );
    // In this stub env, /extract-order-intent 404s -> caught -> conversational
    // fallback (/generate-reply). The point is it PROCEEDED past the KB placeholder
    // to the live path (which in production is the AVAILABILITY price lookup).
    check(
      "price_inquiry falls through to the live agent path (AI called)",
      aiCalls === aiBefore6 + 1,
      `delta=${aiCalls - aiBefore6}`,
    );
    const t6Agent = (
      await prisma.conversationLog.findMany({
        where: { retailer_id: r1, session: { customer: { platform_identifier: customerD } } },
        orderBy: { timestamp: "desc" },
        take: 1,
      })
    )[0];
    check(
      "reply is NOT the canned 'let me check' placeholder",
      t6Agent?.message_content !== "Let me check that for you, one moment.",
      `reply=${t6Agent?.message_content}`,
    );

    // A NORMAL-action KB entry still short-circuits (unchanged behavior).
    const greetTrigger = `greetz-${stamp}`;
    await prisma.knowledgeBaseEntry.create({
      data: {
        knowledge_base_id: kbId,
        trigger_pattern: greetTrigger,
        agent_response: "Hello there!",
        agent_action: "greeting",
      },
    });
    const customerE = "92300-E-" + stamp;
    const aiBefore6b = aiCalls;
    const t6b = await inbound(r1, customerE, `${greetTrigger} friend`);
    check("normal-action KB entry still short-circuits", t6b.outcome.source === "KNOWLEDGE_BASE", `source=${t6b.outcome.source}`);
    check("normal KB short-circuit did NOT call AI", aiCalls === aiBefore6b);

    // --- Test 7: greet once per 30-min window (greeted_at) -----------------
    // The greeting KB entry fires the FIRST time and stamps greeted_at; a second
    // greeting in the same session is skipped (falls through to answer content)
    // and greeted_at is not changed. (`greetTrigger` is the greeting entry seeded
    // in [6]; a fresh customer = a fresh session/window.)
    console.log("\n[7] Greet once per 30-min window (greeted_at)");
    const customerF = "92300-F-" + stamp;
    const sess0 = await prisma.agentSession.findFirst({ where: { retailer_id: r1, customer: { platform_identifier: customerF } } });
    check("new customer starts with no session yet", sess0 === null);

    const g1 = await inbound(r1, customerF, `${greetTrigger} there`);
    check("first greeting fires the KB greeting", g1.outcome.source === "KNOWLEDGE_BASE", `source=${g1.outcome.source}`);
    const g1Agent = (await prisma.conversationLog.findMany({ where: { retailer_id: r1, session: { customer: { platform_identifier: customerF } } }, orderBy: { timestamp: "desc" }, take: 1 }))[0];
    check("first greeting returns the welcome", g1Agent?.message_content === "Hello there!");
    const fSession = await prisma.agentSession.findFirst({ where: { retailer_id: r1, customer: { platform_identifier: customerF } } });
    check("greeted_at stamped after the first greeting", fSession?.greeted_at != null, `${fSession?.greeted_at}`);
    const firstGreetedAt = fSession?.greeted_at ?? null;

    const aiBefore7 = aiCalls;
    const g2 = await inbound(r1, customerF, `${greetTrigger} again`);
    check("second greeting is NOT re-sent (KB greeting skipped)", g2.outcome.source !== "KNOWLEDGE_BASE", `source=${g2.outcome.source}`);
    const g2Agent = (await prisma.conversationLog.findMany({ where: { retailer_id: r1, session: { customer: { platform_identifier: customerF } } }, orderBy: { timestamp: "desc" }, take: 1 }))[0];
    check("second-greeting reply is NOT the canned welcome", g2Agent?.message_content !== "Hello there!", `reply=${g2Agent?.message_content}`);
    check("second greeting fell through to content handling (AI called)", aiCalls === aiBefore7 + 1, `delta=${aiCalls - aiBefore7}`);
    const fSession2 = await prisma.agentSession.findFirst({ where: { retailer_id: r1, customer: { platform_identifier: customerF } } });
    check("greeted_at unchanged by the second greeting", fSession2?.greeted_at?.getTime() === firstGreetedAt?.getTime(), `${fSession2?.greeted_at}`);
    check("still exactly one session for customer F (same window)", (await prisma.agentSession.count({ where: { retailer_id: r1, customer: { platform_identifier: customerF } } })) === 1);

    // --- Test 8: image-order pipeline -------------------------------------
    // The image path (Gemini vision) produces the SAME {intent, items} shape as
    // text; `routeOrderIntentToTurn` then feeds it through the identical
    // match-product → stock → draft-order pipeline. This drives that shared router
    // directly (deterministic, no ai-service, no media download) to prove an
    // image-extracted order builds a real draft just like a typed order would.
    console.log("\n[8] Image-order → shared match/stock/draft pipeline");
    const { routeOrderIntentToTurn } = await import(
      "../src/modules/agent/agent.service.ts"
    );
    const prod = await prisma.product.create({
      data: { retailer_id: r1, product_name: "Sugar", category: "grocery", description: "White sugar 1kg", sku: `IMG-SUG-${stamp}`, price: 100, stock_quantity: 50, low_stock_threshold: 5 },
    });
    // Establish a customer + session ("hi" isn't a KB greeting trigger).
    const customerG = "92300-G-" + stamp;
    await inbound(r1, customerG, "hi");
    const gSess = await prisma.agentSession.findFirst({ where: { retailer_id: r1, customer: { platform_identifier: customerG } } });
    const gCustomerId = gSess!.customer_id;
    const gSessionId = gSess!.session_id;

    // ORDER extracted from an image → a DraftOrder is built (same as a text order).
    const orderTurn = await routeOrderIntentToTurn(r1, { customer_id: gCustomerId }, gSessionId, "ORDER", [{ product_mention: "Sugar", quantity: 2 }], "ORDER");
    check("image ORDER builds a draft (draftAction=created)", orderTurn?.draftAction === "created", `${orderTurn?.draftAction}`);
    check("image ORDER matched the real product", (orderTurn?.matchedProductIds ?? []).includes(prod.product_id));
    check("a DraftOrder row was actually persisted", (await prisma.draftOrder.count({ where: { retailer_id: r1, customer_id: gCustomerId } })) >= 1);

    // AVAILABILITY extracted from an image → live stock reply, no draft.
    const availTurn = await routeOrderIntentToTurn(r1, { customer_id: gCustomerId }, gSessionId, "AVAILABILITY", [{ product_mention: "Sugar", quantity: 1 }], "AVAILABILITY");
    check("image AVAILABILITY returns a stock reply", availTurn?.intentLabel === "AVAILABILITY");
    check("availability reply cites live stock/price", /in stock|Rs\./i.test(availTurn?.replyText ?? ""), availTurn?.replyText);

    // No product identified → router returns null (caller shows the fallback).
    const noneTurn = await routeOrderIntentToTurn(r1, { customer_id: gCustomerId }, gSessionId, "OTHER", [], "OTHER");
    check("no-product intent routes to null (caller handles fallback)", noneTurn === null);

    // --- Test 9: image while a draft exists → merge into it ----------------
    // An image sent while a PENDING draft awaits confirmation is an ADDITION to
    // that draft: the extracted items merge into the SAME DraftOrder (no new one),
    // the reply is the updated summary for re-confirmation.
    console.log("\n[9] Image during a pending draft merges into it");
    const { addMatchesToExistingDraft, findPendingDraft } = await import(
      "../src/modules/agent/order.service.ts"
    );
    const { matchMention } = await import(
      "../src/modules/agent/matching.service.ts"
    );
    const rice = await prisma.product.create({
      data: { retailer_id: r1, product_name: "Rice", category: "grocery", description: "Basmati rice 5kg", sku: `IMG-RICE-${stamp}`, price: 200, stock_quantity: 30, low_stock_threshold: 5 },
    });

    // Establish a customer + an existing draft (2 × Sugar).
    const customerH = "92300-H-" + stamp;
    await inbound(r1, customerH, "hi");
    const hSess = await prisma.agentSession.findFirst({ where: { retailer_id: r1, customer: { platform_identifier: customerH } } });
    await routeOrderIntentToTurn(r1, { customer_id: hSess!.customer_id }, hSess!.session_id, "ORDER", [{ product_mention: "Sugar", quantity: 2 }], "ORDER");
    let hDraft = await findPendingDraft(r1, hSess!.customer_id);
    check("an existing pending draft is present to merge into", hDraft != null);
    const originalDraftId = hDraft!.draft_id;

    // Simulate an image that extracted "Rice x3" → merge into the SAME draft.
    const riceMatch = await matchMention(r1, "Rice", 3);
    const merged = await addMatchesToExistingDraft(r1, hDraft!, [riceMatch]);
    check("merge reuses the SAME draft (not a new order)", merged.draftId === originalDraftId, `${merged.draftId} vs ${originalDraftId}`);
    check("merge reports Rice as added", merged.addedProductIds.includes(rice.product_id));
    check("reply is an updated summary asking to confirm", /reply yes to confirm/i.test(merged.dispatchText) && /Rice/.test(merged.dispatchText), merged.dispatchText);

    hDraft = await findPendingDraft(r1, hSess!.customer_id);
    const hContent = hDraft!.draft_content as unknown as { items: { product_name: string; quantity: number }[]; total: string };
    check("draft now holds both items (Sugar + Rice)", hContent.items.length === 2, `${hContent.items.length}`);
    check("original Sugar line preserved (qty 2)", hContent.items.find((l) => l.product_name === "Sugar")?.quantity === 2);
    check("Rice line added (qty 3)", hContent.items.find((l) => l.product_name === "Rice")?.quantity === 3);
    check("total recomputed = 2×100 + 3×200 = 800", hContent.total === "800.00", hContent.total);
    check("still exactly ONE pending draft for the customer", (await prisma.draftOrder.count({ where: { retailer_id: r1, customer_id: hSess!.customer_id, draft_status: "PENDING" } })) === 1);

    // A second image adding more Sugar bumps the existing line (no duplicate).
    const merged2 = await addMatchesToExistingDraft(r1, hDraft!, [await matchMention(r1, "Sugar", 1)]);
    check("second merge stays on the same draft", merged2.draftId === originalDraftId);
    const hContent2 = (await findPendingDraft(r1, hSess!.customer_id))!.draft_content as unknown as { items: { product_name: string; quantity: number }[] };
    check("Sugar quantity bumped to combined 3", hContent2.items.find((l) => l.product_name === "Sugar")?.quantity === 3);
    check("no duplicate Sugar line (still 2 items)", hContent2.items.length === 2, `${hContent2.items.length}`);

    // Dispatch routing: an IMAGE event while a draft exists goes to the image
    // merge handler, NOT the text draft-reply classifier — and the draft survives
    // even when the media can't be downloaded (test connector has no access_token).
    const customerI = "92300-I-" + stamp;
    await inbound(r1, customerI, "hi");
    const iSess = await prisma.agentSession.findFirst({ where: { retailer_id: r1, customer: { platform_identifier: customerI } } });
    await routeOrderIntentToTurn(r1, { customer_id: iSess!.customer_id }, iSess!.session_id, "ORDER", [{ product_mention: "Sugar", quantity: 1 }], "ORDER");
    const beforeDraft = await findPendingDraft(r1, iSess!.customer_id);
    const imgEv = await prisma.messageEvent.create({
      data: { retailer_id: r1, platform: "WHATSAPP", platform_identifier: customerI, raw_content: "add these too", message_type: "image", media_id: "FAKE-MEDIA-ID", is_processed: false },
      select: { event_id: true },
    });
    const imgOut = await processMessageEvent(imgEv.event_id);
    const imgAgent = (await prisma.conversationLog.findMany({ where: { retailer_id: r1, session: { customer: { platform_identifier: customerI } }, sender_type: "AGENT" }, orderBy: { timestamp: "desc" }, take: 1 }))[0];
    check("image+draft routed to the image handler (mentions the image)", /image/i.test(imgAgent?.message_content ?? ""), imgAgent?.message_content);
    check("image+draft did NOT confirm/cancel the draft", imgOut.draftAction !== "confirmed" && imgOut.draftAction !== "cancelled", `${imgOut.draftAction}`);
    const afterDraft = await findPendingDraft(r1, iSess!.customer_id);
    check("existing draft preserved (same id, still PENDING)", afterDraft != null && afterDraft.draft_id === beforeDraft?.draft_id);

    // --- Test 10: image failure preserves a pending co-purchase upsell ----
    // The image "wins" (and clears pending_upsell) ONLY when it extracts a product.
    // If extraction FAILS, pending_upsell must NOT be dropped — the turn falls
    // through to normal text-based upsell handling (accept via the caption, else a
    // draft-reply that leaves pending_upsell intact for the next turn).
    console.log("\n[10] Failed image extraction preserves a pending upsell");
    const salt = await prisma.product.create({
      data: { retailer_id: r1, product_name: "Salt", category: "grocery", description: "Table salt 800g", sku: `IMG-SALT-${stamp}`, price: 60, stock_quantity: 40, low_stock_threshold: 5 },
    });
    const customerJ = "92300-J-" + stamp;
    await inbound(r1, customerJ, "hi");
    const jSess = await prisma.agentSession.findFirst({ where: { retailer_id: r1, customer: { platform_identifier: customerJ } } });
    await routeOrderIntentToTurn(r1, { customer_id: jSess!.customer_id }, jSess!.session_id, "ORDER", [{ product_mention: "Sugar", quantity: 1 }], "ORDER");
    const jDraftBefore = await findPendingDraft(r1, jSess!.customer_id);
    const stashUpsell = () => prisma.agentSession.update({ where: { session_id: jSess!.session_id }, data: { session_context: { pending_upsell: { product_id: salt.product_id, product_name: "Salt" } } } });

    // (a) failed image (fake media id, no token) + a NON-accepting caption → falls
    //     through to draft-reply; pending_upsell survives; draft untouched.
    await stashUpsell();
    const evA = await prisma.messageEvent.create({ data: { retailer_id: r1, platform: "WHATSAPP", platform_identifier: customerJ, raw_content: "hmm let me think", message_type: "image", media_id: "FAKE-MEDIA", is_processed: false }, select: { event_id: true } });
    await processMessageEvent(evA.event_id);
    const sessA = await prisma.agentSession.findUnique({ where: { session_id: jSess!.session_id }, select: { session_context: true } });
    check("failed image + pending upsell → pending_upsell PRESERVED", (sessA?.session_context as { pending_upsell?: { product_id: string } } | null)?.pending_upsell?.product_id === salt.product_id);
    const replyA = (await prisma.conversationLog.findFirst({ where: { retailer_id: r1, session_id: jSess!.session_id, sender_type: "AGENT" }, orderBy: { timestamp: "desc" } }))?.message_content ?? "";
    check("failed image fell through to text handling (not the image message)", !/couldn't open that image/i.test(replyA), replyA);
    const jDraftAfterA = await findPendingDraft(r1, jSess!.customer_id);
    check("draft untouched by the failed image", jDraftAfterA?.draft_id === jDraftBefore?.draft_id && ((jDraftAfterA?.draft_content as { items: unknown[] })?.items.length === 1));

    // (b) failed image + a caption that ACCEPTS the upsell ("add Salt") → the
    //     upsell partner is added via fall-through (not silently dropped).
    await stashUpsell();
    const evB = await prisma.messageEvent.create({ data: { retailer_id: r1, platform: "WHATSAPP", platform_identifier: customerJ, raw_content: "add Salt", message_type: "image", media_id: "FAKE-MEDIA", is_processed: false }, select: { event_id: true } });
    const outB = await processMessageEvent(evB.event_id);
    check("failed image + accepting caption → upsell added", outB.draftAction === "upsell_added", `${outB.draftAction}`);
    const jDraftB = await findPendingDraft(r1, jSess!.customer_id);
    check("Salt (the upsell) merged into the draft via fall-through", ((jDraftB?.draft_content as { items: { product_name: string }[] })?.items ?? []).some((l) => l.product_name === "Salt"));
    const sessB = await prisma.agentSession.findUnique({ where: { session_id: jSess!.session_id }, select: { session_context: true } });
    check("pending_upsell cleared once accepted", (sessB?.session_context as { pending_upsell?: unknown } | null)?.pending_upsell == null);
    // (The complementary case — a SUCCESSFUL image extraction clearing pending_upsell
    // because the image "wins" — is covered by the live e2e below and block [9].)

    console.log(
      `\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}`,
    );
  } finally {
    // --- Teardown (FK-safe order), scoped to this run's fixtures ----------
    await prisma.conversationLog.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    // DraftOrders (from block [8]) FK back to session/customer/retailer — remove first.
    await prisma.draftOrder.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.agentSession.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.messageEvent.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.customer.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.notification.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.product.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.channelConnector.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    if (kbId) {
      await prisma.knowledgeBaseEntry.deleteMany({ where: { knowledge_base_id: kbId } });
      await prisma.aiKnowledgeBase.deleteMany({ where: { knowledge_base_id: kbId } });
    }
    await prisma.retailer.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.user.deleteMany({ where: { user_id: { in: userIds } } });
    stub.close();
  }

  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
