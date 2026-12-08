/**
 * Module 5 Phase C smoke test — real product understanding.
 *
 * Covers:
 *   [A] Tier-1 keyword/name match (deterministic, no ai-service Gemini call).
 *   [B] Tier-2 semantic fallback ("cooking oil" -> "Sunflower Oil" product).
 *   [C] Intent classification across English / Urdu / Roman-Urdu, including one
 *       deliberately misspelled or ambiguous message per language (REL-1).
 *   [D] Full loop: inbound -> intent -> match -> stock -> reply, logged correctly.
 *
 * REQUIRES a running ai-service with the Phase C deps (sentence-transformers,
 * faiss) and a valid GEMINI_API_KEY, reachable at AI_SERVICE_URL (default :8000).
 * [A]/[B] use real embeddings (deterministic); [C]/[D] call real Gemini and are
 * tolerant of its nondeterminism (and skip, not fail, on 429/network errors).
 *
 * Run from backend/ (with the ai-service up):
 *   npx tsx scripts/test-module5-phaseC.ts
 */
import fs from "node:fs";

async function main() {
  if (!process.env.AI_SERVICE_URL) {
    process.env.AI_SERVICE_URL = "http://127.0.0.1:8000";
  }
  const AI = process.env.AI_SERVICE_URL;

  // Preflight: ai-service must be up.
  try {
    const h = await fetch(`${AI}/health`);
    if (!h.ok) throw new Error(`health ${h.status}`);
  } catch (err) {
    console.error(
      `ai-service not reachable at ${AI} — start it first (uvicorn main:app --port 8000). ${(err as Error).message}`,
    );
    process.exit(1);
  }

  const { prisma } = await import("../src/lib/prisma.ts");
  const { matchMention, rebuildIndexForRetailer } = await import(
    "../src/modules/agent/matching.service.ts"
  );
  const { extractOrderIntent } = await import(
    "../src/modules/agent/agent.aiClient.ts"
  );
  const { processMessageEvent } = await import(
    "../src/modules/agent/agent.service.ts"
  );

  const stamp = Date.now();
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    if (cond) console.log(`  PASS: ${name}`);
    else {
      failures += 1;
      console.log(`  FAIL: ${name}${detail ? ` -> ${detail}` : ""}`);
    }
  };
  // Skip (don't fail) the Gemini-dependent blocks when Gemini is rate-limited
  // OR the project/key is unavailable (403/401) — those are external account issues.
  const isGeminiUnavailable = (err: unknown) =>
    /429|RESOURCE_EXHAUSTED|quota|403|401|PERMISSION_DENIED|API key not valid|API_KEY_INVALID|500 INTERNAL|503|UNAVAILABLE|high demand/i.test(
      String((err as Error)?.message ?? err),
    );
  // Per-minute limits and Google-side 500/503s are transient: retry a live call
  // a few times (20/40/60 s) before treating Gemini as unavailable.
  const withRetry = async <T>(fn: () => Promise<T>): Promise<T> => {
    for (const wait of [20, 40, 60, 0]) {
      try {
        return await fn();
      } catch (err) {
        const msg = String((err as Error)?.message ?? err);
        if (!wait || /PerDay|401|403|API_KEY/i.test(msg) || !isGeminiUnavailable(err)) throw err;
        console.log(`   [Gemini transient error, retrying in ${wait}s]`);
        await new Promise((r) => setTimeout(r, wait * 1000));
      }
    }
    throw new Error("unreachable");
  };

  let retailerId = "";
  let userId = "";
  const productIds: string[] = [];

  try {
    // --- Fixtures: retailer + 3 products (created directly to skip the Gemini
    // keyword hook; tier-1 keywords for Sugar are seeded explicitly). ----------
    const user = await prisma.user.create({
      data: {
        email: `m5c-${stamp}@tijara.test`,
        password_hash: "test-not-a-real-hash",
        full_name: "M5C Retailer",
        role: "RETAILER",
        retailer: { create: { account_status: "APPROVED" } },
      },
      include: { retailer: true },
    });
    userId = user.user_id;
    retailerId = user.retailer!.retailer_id;

    const mk = async (
      name: string,
      description: string,
      price: number,
      stock: number,
    ) => {
      const p = await prisma.product.create({
        data: {
          retailer_id: retailerId,
          product_name: name,
          category: "grocery",
          description,
          sku: `M5C-${name.replace(/\s+/g, "")}-${stamp}`,
          price,
          stock_quantity: stock,
          low_stock_threshold: 5,
        },
        select: { product_id: true, product_name: true, price: true },
      });
      productIds.push(p.product_id);
      return p;
    };

    const sugar = await mk("Sugar", "White refined sugar.", 250, 100);
    const oil = await mk(
      "Sunflower Oil",
      "Edible oil pressed from sunflower seeds, ideal for frying.",
      600,
      5,
    );
    await mk("Basmati Rice", "Long grain basmati rice.", 400, 0);

    // Tier-1 keyword mapping for Sugar ONLY (incl. Roman Urdu "cheeni").
    // Sunflower Oil deliberately has NO mapping, so "cooking oil" must fall to tier-2.
    await prisma.productKeywordMapping.create({
      data: {
        product_id: sugar.product_id,
        retailer_id: retailerId,
        keywords: ["sugar", "cheeni", "chini", "شکر", "چینی"],
        language: "mixed",
      },
    });

    // Build the FAISS index up front (first embed downloads the model — can be slow).
    console.log("\n[setup] building FAISS index (first run downloads the model)...");
    const built = await rebuildIndexForRetailer(retailerId);
    console.log(`[setup] indexed ${built.product_count} products`);

    // --- [A] Tier-1 keyword / name match --------------------------------------
    console.log("\n[A] Tier-1 keyword & name match");
    const a1 = await matchMention(retailerId, "cheeni", 2); // Roman-Urdu keyword
    check("keyword 'cheeni' -> matched via tier-1", a1.status === "matched" && a1.tier === 1);
    check("keyword 'cheeni' -> Sugar", a1.product?.product_name === "Sugar", a1.product?.product_name);
    const a2 = await matchMention(retailerId, "sugar", 1); // near name
    check("name 'sugar' -> matched via tier-1", a2.status === "matched" && a2.tier === 1 && a2.product?.product_name === "Sugar");

    // --- [B] Tier-2 semantic fallback -----------------------------------------
    console.log("\n[B] Tier-2 semantic fallback ('cooking oil' -> 'Sunflower Oil')");
    const b1 = await matchMention(retailerId, "cooking oil", 1);
    check("'cooking oil' resolved via tier-2 (not tier-1)", b1.tier === 2, `tier=${b1.tier}`);
    check("'cooking oil' -> Sunflower Oil", b1.product?.product_name === "Sunflower Oil", `${b1.status} ${b1.product?.product_name} score=${b1.score}`);
    console.log(`       (semantic score: ${b1.score?.toFixed(3)}, status: ${b1.status})`);

    // --- [C] Intent classification (EN / Urdu / Roman-Urdu) -------------------
    // SKIP_INTENT_SET=1 skips this block (used for the stub-mode wiring run, where
    // the stub's rule-based intents wouldn't match real-language expectations).
    if (process.env.SKIP_INTENT_SET === "1") {
      console.log("\n[C] Intent classification — SKIPPED (SKIP_INTENT_SET=1)");
    } else {
    console.log("\n[C] Intent classification across languages (tolerant of Gemini variance)");
    const cases: { msg: string; lang: string; expect: string[]; note?: string }[] = [
      // English
      { msg: "I want 2 kg sugar", lang: "EN", expect: ["ORDER"] },
      { msg: "What are your opening hours?", lang: "EN", expect: ["QUESTION"] },
      { msg: "Hello there", lang: "EN", expect: ["GREETING"] },
      { msg: "My last order arrived damaged", lang: "EN", expect: ["COMPLAINT"] },
      { msg: "can i geta 3 kg suger plz", lang: "EN", expect: ["ORDER"], note: "misspelled" },
      // Urdu script
      { msg: "مجھے 2 کلو چینی چاہیے", lang: "UR", expect: ["ORDER"] },
      { msg: "آپ کے کھلنے کا وقت کیا ہے؟", lang: "UR", expect: ["QUESTION"] },
      { msg: "السلام علیکم", lang: "UR", expect: ["GREETING"] },
      { msg: "مجھے کچھ چاہیے", lang: "UR", expect: ["ORDER", "QUESTION", "OTHER", "GREETING", "COMPLAINT"], note: "ambiguous" },
      { msg: "چنی دو کلو", lang: "UR", expect: ["ORDER"], note: "terse" },
      // Roman Urdu
      { msg: "mujhe 2 kg cheeni chahiye", lang: "RU", expect: ["ORDER"] },
      { msg: "aap ka shop kab khulta hai?", lang: "RU", expect: ["QUESTION"] },
      { msg: "assalam o alaikum", lang: "RU", expect: ["GREETING"] },
      { msg: "mera order kharab nikla", lang: "RU", expect: ["COMPLAINT"] },
      { msg: "mjhe teen kilo chnii chaiye", lang: "RU", expect: ["ORDER"], note: "misspelled" },
    ];
    const VALID = new Set(["ORDER", "QUESTION", "GREETING", "COMPLAINT", "OTHER"]);
    let structuralOk = 0;
    let semanticOk = 0;
    let rateLimited = false;
    for (const c of cases) {
      try {
        const r = await withRetry(() => extractOrderIntent(c.msg));
        const structural = VALID.has(r.intent) && Array.isArray(r.items);
        if (structural) structuralOk += 1;
        const semantic = c.expect.includes(r.intent);
        if (semantic) semanticOk += 1;
        const tag = c.note ? ` (${c.note})` : "";
        console.log(`   [${c.lang}${tag}] "${c.msg.slice(0, 28)}" -> ${r.intent}${r.items.length ? ` items=${JSON.stringify(r.items)}` : ""} ${semantic ? "✓" : "✗ expected " + c.expect.join("/")}`);
      } catch (err) {
        if (isGeminiUnavailable(err)) {
          rateLimited = true;
          console.log(`   [${c.lang}] Gemini unavailable — skipping remaining intent cases`);
          break;
        }
        throw err;
      }
    }
    if (rateLimited) {
      console.log("  SKIP: intent classification (Gemini unavailable) — re-run later");
    } else {
      check("all 15 responses structurally valid JSON", structuralOk === cases.length, `${structuralOk}/${cases.length}`);
      // Tolerant: allow up to 2 Gemini misclassifications across 15 messages.
      check("intent labels match expectations (>=13/15)", semanticOk >= 13, `${semanticOk}/${cases.length}`);
    }
    }

    // --- [D] Full loop: message -> intent -> match -> stock -> reply ----------
    console.log("\n[D] Full loop (Roman-Urdu order for sugar)");
    try {
      const ev = await prisma.messageEvent.create({
        data: {
          retailer_id: retailerId,
          platform: "WHATSAPP",
          platform_identifier: `cust-${stamp}`,
          raw_content: "mujhe 2 kg cheeni chahiye",
          is_processed: false,
        },
        select: { event_id: true },
      });
      // Block C just made ~15 back-to-back Gemini calls; let the free-tier
      // per-minute window clear so this loop isn't skipped on a 429.
      await new Promise((r) => setTimeout(r, Number(process.env.PHASEC_LOOP_PAUSE_MS ?? 45000)));
      const outcome = await processMessageEvent(ev.event_id);
      // The loop swallows a Gemini outage (degrades to a SYSTEM fallback) rather
      // than throwing, so detect it here and SKIP the ORDER assertions.
      if (outcome.intent === null) {
        console.log(
          "  SKIP: full loop — Gemini unavailable (intent extraction failed; loop degraded gracefully)",
        );
      } else {
      const logs = await prisma.conversationLog.findMany({
        where: { retailer_id: retailerId },
        orderBy: { timestamp: "asc" },
      });
      const inbound = logs.find((l) => l.sender_type === "CUSTOMER");
      const agent = logs.find((l) => l.sender_type === "AGENT");
      const session = await prisma.agentSession.findFirst({ where: { retailer_id: retailerId } });
      const evAfter = await prisma.messageEvent.findUnique({ where: { event_id: ev.event_id } });

      check("intent classified as ORDER", outcome.intent === "ORDER", String(outcome.intent));
      check("Sugar matched", outcome.matchedProductIds?.includes(sugar.product_id) === true);
      check("reply names the product & price", !!agent && /Sugar/.test(agent.message_content) && /250/.test(agent.message_content), agent?.message_content);
      check("inbound log stamped intent_classified=ORDER", inbound?.intent_classified === "ORDER");
      check("session_context holds structured items", Array.isArray((session?.session_context as { items?: unknown[] })?.items));
      check("MessageEvent marked processed", evAfter?.is_processed === true);
      }
    } catch (err) {
      if (isGeminiUnavailable(err)) console.log("  SKIP: full loop (Gemini unavailable) — re-run later");
      else throw err;
    }

    console.log(`\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}`);
  } finally {
    // --- Teardown (delete FAISS files + all rows for this retailer) ----------
    if (retailerId) {
      const idx = await prisma.productVectorIndex.findUnique({ where: { retailer_id: retailerId } });
      if (idx?.index_file_path) {
        for (const f of [idx.index_file_path, `${idx.index_file_path.replace(/\.faiss$/, "")}.ids.json`]) {
          try { fs.rmSync(f, { force: true }); } catch { /* ignore */ }
        }
      }
      // The full-loop block drives the Phase D agent, which drafts (and can
      // finalize) an order — so order/draft rows referencing the session &
      // customer must be cleared BEFORE agentSession/customer, else the FK on
      // DraftOrder.session_id / Order.session_id blocks the delete.
      await prisma.orderItem.deleteMany({ where: { order: { retailer_id: retailerId } } });
      await prisma.order.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.draftOrder.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.conversationLog.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.agentSession.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.messageEvent.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.customer.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.productVectorIndex.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.productKeywordMapping.deleteMany({ where: { retailer_id: retailerId } });
      await prisma.stockLedger.deleteMany({ where: { retailer_id: retailerId } });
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
