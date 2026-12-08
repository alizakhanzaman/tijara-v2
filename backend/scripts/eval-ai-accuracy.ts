/**
 * AI accuracy evaluation — SRS v1.2 ACC-1..ACC-6 / NF-08..NF-13 (test sets TS-1..TS-6).
 *
 * Runs the labelled test sets in scripts/eval-data/ against the REAL ai-service
 * (refuses stub mode unless --allow-stub, which marks the run as a dry run) and the
 * REAL two-tier matcher, then prints a results table per test and per language
 * (English / Urdu / Roman Urdu) with pass/fail against each target.
 *
 *   TS-1  intent + NER          /extract-order-intent             (Gemini, 150 calls)
 *   TS-2  two-tier matching     matchMention on a seeded catalogue (40 keyword calls, then no Gemini)
 *   TS-3  semantic tier only    semanticSearch: FAISS on the mention + on its
 *                               P-7 English translation, higher score kept
 *   TS-4  reply classification  /extract-order-intent awaiting_confirmation=true (Gemini, 90 calls)
 *   TS-5  Apriori               /suggest-bundles                  (no Gemini)
 *   TS-6  ARIMA                 /forecast-demand                  (no Gemini)
 *
 * Gemini calls are paced (EVAL_DELAY_MS, default 4500 ms) and retried with backoff
 * on 429/503. Every Gemini result is checkpointed to eval-data/results/checkpoint.json,
 * so if the DAILY quota runs out the run stops, reports how far it got, and the next
 * run resumes where it left off (use --fresh to start over). The TS-2 catalogue is
 * seeded into a throwaway retailer and everything (rows + FAISS files) is deleted
 * at the end.
 *
 * Run from backend/ with the ai-service up (NOT stub mode):
 *   AI_SERVICE_URL=http://127.0.0.1:8001 npx tsx scripts/eval-ai-accuracy.ts
 * Flags: --fresh  --allow-stub  --only=ts1,ts2,ts3,ts4,ts5,ts6
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

type Lang = "en" | "ur" | "ru";
const LANGS: Lang[] = ["en", "ur", "ru"];
const LANG_NAME: Record<Lang, string> = { en: "English", ur: "Urdu", ru: "Roman Urdu" };

const HERE = path.dirname(fileURLToPath(import.meta.url));
const DATA = path.join(HERE, "eval-data");
const RESULTS = path.join(DATA, "results");
const CHECKPOINT = path.join(RESULTS, "checkpoint.json");
const AI_SERVICE_DIR = path.resolve(HERE, "../../ai-service");

const args = process.argv.slice(2);
const FRESH = args.includes("--fresh");
const ALLOW_STUB = args.includes("--allow-stub");
const ONLY = (args.find((a) => a.startsWith("--only="))?.split("=")[1] ?? "ts1,ts2,ts3,ts4,ts5,ts6").split(",");
const run = (t: string) => ONLY.includes(t);
const DELAY_MS = Number(process.env.EVAL_DELAY_MS ?? 4500);
if (!process.env.AI_SERVICE_URL) process.env.AI_SERVICE_URL = "http://127.0.0.1:8001";
const AI = process.env.AI_SERVICE_URL;

const readJson = <T>(f: string): T => JSON.parse(fs.readFileSync(path.join(DATA, f), "utf8")) as T;
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const pct = (n: number, d: number) => (d === 0 ? null : n / d);
const fmtPct = (v: number | null) => (v == null ? "n/a" : `${(v * 100).toFixed(1)}%`);
const fmtNum = (v: number | null, dp = 2) => (v == null ? "n/a" : v.toFixed(dp));

// ---------------------------------------------------------------------------
// Test-set types
// ---------------------------------------------------------------------------
interface GoldItem { product_mention: string; quantity: number; unit: string }
interface Ts1Item { id: string; lang: Lang; text: string; intent: string; intent_alternatives?: string[]; misspelled: boolean; items: GoldItem[] }
interface Ts2 { catalogue: { key: string; product_name: string; category: string; description: string }[]; mentions: { id: string; lang: Lang; mention: string; expected: string }[] }
interface Ts3 { queries: { id: string; lang: Lang; query: string; expected: string }[] }
interface Ts4 { replies: { id: string; lang: Lang; text: string; expected: string; bare: boolean }[] }
interface Ts5 { seed: number; orders: number; planted: { pair: string[]; orders: number }[]; decoy: { pair: string[]; orders: number }; filler: { background_products: string[]; max_extra_items_per_order: number } }
interface Ts6 { anchor_end_date: string; weeks: number; holdout_weeks: number; baseline_window_weeks: number }

interface PredItem { product_mention: string; quantity: number; unit?: string }
interface Pred { intent: string; items: PredItem[]; error?: string }
interface Checkpoint { model: string | null; ts1: Record<string, Pred>; ts4: Record<string, Pred>; keywords: Record<string, string[]>; translations?: Record<string, string> }

// ---------------------------------------------------------------------------
// Paced, retrying Gemini calls (full error bodies so daily vs per-minute quota
// can be told apart — the app's postJson truncates them).
// ---------------------------------------------------------------------------
class QuotaStop extends Error {}
let lastCall = 0;
let geminiCalls = 0;

async function post<T>(p: string, body: unknown): Promise<T> {
  const res = await fetch(`${AI}${p}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`${p} ${res.status}: ${text}`);
  return JSON.parse(text) as T;
}

async function gemini<T>(label: string, p: string, body: unknown): Promise<T> {
  const backoff = [20, 40, 60, 90, 120];
  for (let attempt = 0; ; attempt++) {
    const wait = DELAY_MS - (Date.now() - lastCall);
    if (wait > 0) await sleep(wait);
    lastCall = Date.now();
    try {
      geminiCalls++;
      return await post<T>(p, body);
    } catch (err) {
      const msg = String((err as Error).message);
      if (/PerDay|per day|daily/i.test(msg) && /429|RESOURCE_EXHAUSTED/.test(msg)) {
        throw new QuotaStop(`daily Gemini quota exhausted at ${label}`);
      }
      const transient = /429|RESOURCE_EXHAUSTED|quota|500 INTERNAL|Internal error|503|UNAVAILABLE|high demand|overloaded|unreachable|ECONNRESET|fetch failed/i.test(msg);
      if (!transient) throw err; // a real failure for this item — caller records it
      if (attempt >= backoff.length) throw new QuotaStop(`Gemini still rate-limited after ${backoff.length} retries at ${label}: ${msg.slice(0, 160)}`);
      process.stdout.write(`   [rate-limited at ${label}, waiting ${backoff[attempt]}s]\n`);
      await sleep(backoff[attempt] * 1000);
    }
  }
}

// ---------------------------------------------------------------------------
// Scoring helpers
// ---------------------------------------------------------------------------
const FILLER = new Set(["of", "the", "for", "a", "an", "ki", "ka", "ke", "kay", "wala", "wali", "wale", "کی", "کا", "کے", "والا", "والی", "والے"]);

async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const { matchMention, rebuildIndexForRetailer, semanticSearch, setMentionTranslator } = await import("../src/modules/agent/matching.service.ts");
  const { forecastDemand } = await import("../src/modules/forecasting/forecasting.aiClient.ts");
  const { normalizeText, fuzzyWordMatch } = await import("../src/modules/knowledge/knowledge.matching.ts");
  const { enrichUnitsFromText } = await import("../src/modules/agent/units.ts");
  const { env } = await import("../src/config/env.ts");

  const tokens = (s: string) => normalizeText(s).split(" ").filter((t) => t.length > 1 && !FILLER.has(t));
  function mentionsMatch(gold: string, pred: string): boolean {
    const g = normalizeText(gold), p = normalizeText(pred);
    if (!g || !p) return false;
    if (g === p || g.includes(p) || p.includes(g)) return true;
    const gt = tokens(gold), pt = tokens(pred);
    if (!gt.length || !pt.length) return false;
    const covers = (a: string[], b: string[]) => a.every((x) => b.some((y) => x === y || fuzzyWordMatch(x, y) || fuzzyWordMatch(y, x)));
    return covers(gt, pt) || covers(pt, gt);
  }
  const BASE: Record<string, [string, number]> = {
    kg: ["mass", 1000], kgs: ["mass", 1000], kilo: ["mass", 1000], kilogram: ["mass", 1000],
    g: ["mass", 1], gm: ["mass", 1], gram: ["mass", 1], grams: ["mass", 1],
    paav: ["mass", 250], pao: ["mass", 250], pav: ["mass", 250],
    l: ["vol", 1000], ltr: ["vol", 1000], litre: ["vol", 1000], liter: ["vol", 1000], litres: ["vol", 1000],
    ml: ["vol", 1],
    dozen: ["count", 12], darjan: ["count", 12],
  };
  function qtyMatch(gq: number, gu: string, pq: number, pu?: string): boolean {
    if (Math.abs(gq - pq) < 1e-9) return true;
    const gb = BASE[(gu ?? "").toLowerCase().trim()], pb = BASE[(pu ?? "").toLowerCase().trim()];
    if (gb && pb && gb[0] === pb[0] && Math.abs(gq * gb[1] - pq * pb[1]) < 1e-6) return true;
    // "1 dozen" vs a bare 12 (or the reverse)
    if (gb?.[0] === "count" && !pb && Math.abs(gq * gb[1] - pq) < 1e-9) return true;
    if (pb?.[0] === "count" && !gb && Math.abs(pq * pb[1] - gq) < 1e-9) return true;
    return false;
  }
  function scoreItems(gold: GoldItem[], pred: PredItem[]) {
    const used = new Set<number>();
    let tp = 0;
    const misses: string[] = [];
    for (const gi of gold) {
      const j = pred.findIndex((pi, k) => !used.has(k) && mentionsMatch(gi.product_mention, pi.product_mention) && qtyMatch(gi.quantity, gi.unit, Number(pi.quantity), pi.unit));
      if (j >= 0) { used.add(j); tp++; } else misses.push(`${gi.quantity}${gi.unit ? " " + gi.unit : ""} ${gi.product_mention}`);
    }
    return { tp, fp: pred.length - tp, fn: gold.length - tp, misses };
  }

  // ---- checkpoint -------------------------------------------------------
  fs.mkdirSync(RESULTS, { recursive: true });
  let cp: Checkpoint = { model: null, ts1: {}, ts4: {}, keywords: {} };
  if (!FRESH && fs.existsSync(CHECKPOINT)) cp = JSON.parse(fs.readFileSync(CHECKPOINT, "utf8")) as Checkpoint;
  const saveCp = () => fs.writeFileSync(CHECKPOINT, JSON.stringify(cp, null, 1));

  // ---- service + model check ----------------------------------------------
  const health = await fetch(`${AI}/health`).then((r) => r.json()).catch(() => null);
  if (!health) { console.error(`ai-service not reachable at ${AI}`); process.exit(1); }
  const probe = await gemini<{ reply: string; model: string }>("model probe", "/generate-reply", { message: "hello" });
  const model = probe.model;
  const isStub = model === "stub";
  if (isStub && !ALLOW_STUB) {
    console.error("ai-service is in AI_STUB_MODE — the evaluation must run against real Gemini. (Use --allow-stub only for a plumbing dry run.)");
    process.exit(1);
  }
  if (cp.model && cp.model !== model) {
    console.log(`Checkpoint was made with model "${cp.model}", now "${model}" — discarding it.`);
    cp = { model, ts1: {}, ts4: {}, keywords: {}, translations: {} };
  }
  cp.model = model;
  cp.translations ??= {};
  saveCp();
  const runDate = new Date().toISOString().slice(0, 10);
  console.log(`AI accuracy evaluation — ${runDate} — model ${model}${isStub ? " (STUB DRY RUN — NOT VALID RESULTS)" : ""}`);
  console.log(`ai-service ${AI}, Gemini pacing ${DELAY_MS} ms, thresholds accept ${env.MATCH_ACCEPT_THRESHOLD} / clarify ${env.MATCH_CLARIFY_THRESHOLD}`);

  // P-7 translations (NF-10 fix) go through the paced/retrying wrapper and are
  // checkpointed by mention text. A quota stop inside matching is re-raised after
  // the item instead of silently falling back to the untranslated search.
  let translatorStop: QuotaStop | null = null;
  setMentionTranslator(async (mention: string) => {
    const key = mention.trim();
    const hit = cp.translations![key];
    if (hit !== undefined) return hit;
    try {
      const r = await gemini<{ english: string }>(`translate "${key}"`, "/translate-mention", { mention: key });
      cp.translations![key] = (r.english ?? "").trim();
      saveCp();
      return cp.translations![key];
    } catch (err) {
      if (err instanceof QuotaStop) translatorStop = err;
      throw err;
    }
  });
  const checkTranslator = () => { if (translatorStop) throw translatorStop; };

  const rows: { nf: string; metric: string; byLang: Record<Lang, string>; overall: string; target: string; pass: boolean | null; note?: string }[] = [];
  const details: Record<string, unknown> = {};
  let stopped: string | null = null;

  // ---- throwaway retailer + TS-2 catalogue ---------------------------------
  const stamp = Date.now();
  const user = await prisma.user.create({
    data: { email: `eval-acc-${stamp}@tijara.test`, password_hash: "x", full_name: "Eval Accuracy", role: "RETAILER", retailer: { create: { account_status: "APPROVED" } } },
    include: { retailer: true },
  });
  const R = user.retailer!.retailer_id;
  const keyToId = new Map<string, string>();
  const idToKey = new Map<string, string>();

  try {
    // ======================= TS-5 Apriori (no Gemini) ======================
    if (run("ts5")) {
      console.log("\n[TS-5] Apriori co-purchase mining");
      const ts5 = readJson<Ts5>("ts5-apriori.json");
      let s = ts5.seed >>> 0;
      const rand = () => { s = (s + 0x6d2b79f5) >>> 0; let t = s; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
      const baskets: string[][] = [];
      for (const pl of ts5.planted) for (let i = 0; i < pl.orders; i++) baskets.push([...pl.pair]);
      for (let i = 0; i < ts5.decoy.orders; i++) baskets.push([...ts5.decoy.pair]);
      const bg = ts5.filler.background_products;
      while (baskets.length < ts5.orders) baskets.push([bg[Math.floor(rand() * bg.length)]]);
      for (const b of baskets) {
        const extra = Math.floor(rand() * (ts5.filler.max_extra_items_per_order + 1));
        for (let k = 0; k < extra; k++) { const p = bg[Math.floor(rand() * bg.length)]; if (!b.includes(p)) b.push(p); }
      }
      const res = await post<{ sufficient_data: boolean; params: Record<string, number>; bundles: { product_ids: string[]; support: number; confidence: number; lift: number }[] }>(
        "/suggest-bundles", { retailer_id: "eval", transactions: baskets, max_suggestions: 100 });
      const prm = res.params;
      const found = ts5.planted.map((pl) => ({ pair: pl.pair, found: res.bundles.some((b) => pl.pair.every((x) => b.product_ids.includes(x))) }));
      const below = res.bundles.filter((b) => b.support + 1e-4 < prm.effective_min_support || b.confidence + 1e-4 < prm.min_confidence || b.lift + 1e-4 < prm.min_lift);
      const decoyReturned = res.bundles.some((b) => ts5.decoy.pair.every((x) => b.product_ids.includes(x)));
      const nFound = found.filter((f) => f.found).length;
      const nBelow = below.length + (decoyReturned ? 1 : 0);
      console.log(`   sufficient_data=${res.sufficient_data}, ${res.bundles.length} bundles returned; planted found ${nFound}/${found.length}; below-threshold ${nBelow}; decoy returned=${decoyReturned}`);
      const na = { en: "n/a", ur: "n/a", ru: "n/a" } as Record<Lang, string>;
      rows.push({ nf: "NF-12", metric: "Planted co-purchase pairs found", byLang: na, overall: `${nFound}/${found.length} (${fmtPct(pct(nFound, found.length))})`, target: "100%", pass: nFound === found.length });
      rows.push({ nf: "NF-12", metric: "Returned rules below thresholds", byLang: na, overall: String(nBelow), target: "0", pass: nBelow === 0 });
      details.ts5 = { params: prm, baskets: baskets.length, bundles: res.bundles, planted: found, below, decoyReturned };
    }

    // ======================= TS-6 ARIMA (no Gemini) ========================
    if (run("ts6")) {
      console.log("\n[TS-6] ARIMA vs naive mean-of-recent-weeks baseline (last 4 weeks held out)");
      const ts6 = readJson<Ts6>("ts6-arima.json");
      const end = new Date(`${ts6.anchor_end_date}T00:00:00Z`).getTime();
      const DAY = 86400_000;
      const W = ts6.weeks, H = ts6.holdout_weeks;
      const at = (w: number, off: number) => new Date(end - ((W - 1 - w) * 7 - off) * DAY).toISOString().slice(0, 10);
      const gen: { name: string; sales: { w: number; date: string; quantity: number }[] }[] = [
        { name: "Basmati Rice 5kg", sales: [] }, { name: "Sunflower Oil 5L", sales: [] }, { name: "Sugar 1kg", sales: [] }, { name: "Chocolate Bar", sales: [] },
      ];
      for (let w = 0; w < W; w++) {
        gen[0].sales.push({ w, date: at(w, 1), quantity: Math.max(1, Math.round(8 + w * 0.42 + Math.sin(w) * 1.2)) });
        gen[1].sales.push({ w, date: at(w, 2), quantity: Math.max(1, Math.round(6 + Math.sin(w / 2) * 1.5)) });
        const su = Math.round(15 + Math.cos(w / 3) * 2), half = Math.floor(su / 2);
        gen[2].sales.push({ w, date: at(w, 3), quantity: half }, { w, date: at(w, 5), quantity: su - half });
        if (w % 3 === 2) gen[3].sales.push({ w, date: at(w, 4), quantity: 2 });
      }
      const perProduct: unknown[] = [];
      let eligible = 0, beat = 0;
      for (const g of gen) {
        const train = g.sales.filter((x) => x.w < W - H);
        const weekly = (w: number) => g.sales.filter((x) => x.w === w).reduce((a, x) => a + x.quantity, 0);
        const trainWeeks = W - H;
        const isEligible = train.length >= 10 && trainWeeks >= 14;
        if (!isEligible) {
          console.log(`   ${g.name}: ineligible (${train.length} training records)`);
          perProduct.push({ product: g.name, eligible: false, training_records: train.length });
          continue;
        }
        eligible++;
        const fc = await forecastDemand({ retailer_id: "eval", product_id: g.name, sales: train.map((x) => ({ date: x.date, quantity: x.quantity })), granularity: "weekly", horizon: H });
        const actual = Array.from({ length: H }, (_, i) => weekly(W - H + i));
        const hist = (fc.history ?? []).map((h) => h.units);
        const base = hist.slice(-ts6.baseline_window_weeks);
        const baseVal = base.reduce((a, b) => a + b, 0) / base.length;
        const pred = fc.forecast.map((f) => f.predicted_demand);
        const mae = (xs: number[]) => xs.reduce((a, x, i) => a + Math.abs(x - actual[i]), 0) / actual.length;
        const maeA = mae(pred), maeB = mae(actual.map(() => baseVal));
        const win = maeA < maeB;
        if (win) beat++;
        console.log(`   ${g.name}: ${fc.model?.type} ${JSON.stringify(fc.model?.order)} | actual ${actual.join(",")} | ARIMA ${pred.map((v) => v.toFixed(1)).join(",")} MAE ${maeA.toFixed(2)} | baseline ${baseVal.toFixed(1)} MAE ${maeB.toFixed(2)} | ${win ? "ARIMA better" : "baseline better/equal"}`);
        perProduct.push({ product: g.name, eligible: true, training_records: train.length, history_weeks: hist.length, model: fc.model, actual, arima: pred, baseline: baseVal, mae_arima: maeA, mae_baseline: maeB, arima_better: win });
      }
      const na = { en: "n/a", ur: "n/a", ru: "n/a" } as Record<Lang, string>;
      const share = pct(beat, eligible);
      rows.push({ nf: "NF-13", metric: "Eligible products where ARIMA MAE < baseline", byLang: na, overall: `${beat}/${eligible} (${fmtPct(share)})`, target: ">= 70%", pass: share != null && share >= 0.7 });
      details.ts6 = perProduct;
    }

    // ============== Catalogue seed (TS-2 / TS-3) + keywords =================
    if (run("ts2") || run("ts3")) {
      console.log("\n[setup] seeding the 40-product TS-2 catalogue into a throwaway retailer");
      const ts2 = readJson<Ts2>("ts2-catalogue-matching.json");
      for (const c of ts2.catalogue) {
        const p = await prisma.product.create({
          data: { retailer_id: R, product_name: c.product_name, category: c.category, description: c.description, sku: `EVAL-${c.key}-${stamp}`, price: 100, stock_quantity: 100, low_stock_threshold: 1 },
        });
        keyToId.set(c.key, p.product_id);
        idToKey.set(p.product_id, c.key);
      }
      let generated = 0, cached = 0;
      for (const c of ts2.catalogue) {
        let kws = cp.keywords[c.key];
        if (!kws) {
          const r = await gemini<{ keywords: string[] }>(`keywords ${c.key}`, "/generate-keywords", { product_name: c.product_name, description: c.description, category: c.category });
          kws = r.keywords;
          cp.keywords[c.key] = kws;
          saveCp();
          generated++;
        } else cached++;
        await prisma.productKeywordMapping.create({ data: { product_id: keyToId.get(c.key)!, retailer_id: R, keywords: kws, language: "multi" } });
      }
      console.log(`   keywords: ${generated} generated with ${model}, ${cached} reused from checkpoint`);
      console.log("   building the FAISS index (first use loads the embedding model)...");
      await rebuildIndexForRetailer(R);
    }

    // ======================= TS-2 two-tier matching ========================
    if (run("ts2")) {
      console.log("\n[TS-2] two-tier matching (keyword → semantic)");
      const ts2 = readJson<Ts2>("ts2-catalogue-matching.json");
      const out: { id: string; lang: Lang; mention: string; expected: string; status: string; tier: number | null; score: number | null; got: string | null }[] = [];
      for (const m of ts2.mentions) {
        const r = await matchMention(R, m.mention, 1);
        checkTranslator();
        out.push({ id: m.id, lang: m.lang, mention: m.mention, expected: m.expected, status: r.status, tier: r.tier, score: r.score, got: r.product ? idToKey.get(r.product.product_id) ?? "?" : null });
      }
      const inCat = out.filter((o) => o.expected !== "none"), none = out.filter((o) => o.expected === "none");
      const top1 = (l?: Lang) => { const xs = inCat.filter((o) => !l || o.lang === l); return pct(xs.filter((o) => o.status === "matched" && o.got === o.expected).length, xs.length); };
      const fm = (l?: Lang) => { const xs = none.filter((o) => !l || o.lang === l); return { n: xs.filter((o) => o.status === "matched").length, d: xs.length }; };
      const byLangTop1 = Object.fromEntries(LANGS.map((l) => [l, fmtPct(top1(l))])) as Record<Lang, string>;
      rows.push({ nf: "NF-09", metric: "Top-1 correct (in-catalogue mentions)", byLang: byLangTop1, overall: fmtPct(top1()), target: ">= 90% each language", pass: LANGS.every((l) => (top1(l) ?? 0) >= 0.9) });
      const fAll = fm();
      rows.push({ nf: "NF-09", metric: "False matches (not-in-catalogue mentions)", byLang: Object.fromEntries(LANGS.map((l) => { const f = fm(l); return [l, `${f.n}/${f.d}`]; })) as Record<Lang, string>, overall: `${fAll.n}/${fAll.d} (${fmtPct(pct(fAll.n, fAll.d))})`, target: "<= 5%", pass: (pct(fAll.n, fAll.d) ?? 1) <= 0.05 });
      const errs = out.filter((o) => (o.expected === "none" ? o.status === "matched" : !(o.status === "matched" && o.got === o.expected)));
      for (const e of errs) console.log(`   ✗ ${e.id} "${e.mention}" expected ${e.expected} → ${e.status}${e.got ? " " + e.got : ""} (tier ${e.tier ?? "-"}${e.score != null ? ", score " + e.score.toFixed(3) : ""})`);
      details.ts2 = out;
    }

    // ======================= TS-3 semantic tier only ========================
    if (run("ts3")) {
      console.log("\n[TS-3] semantic tier only (FAISS on the mention + its English translation)");
      const ts3 = readJson<Ts3>("ts3-semantic.json");
      const A = env.MATCH_ACCEPT_THRESHOLD, C = env.MATCH_CLARIFY_THRESHOLD;
      const out: { id: string; lang: Lang; query: string; expected: string; top1: string | null; score: number; band: string; via: string; english: string | null; tier1_would_match: boolean }[] = [];
      for (const q of ts3.queries) {
        const r = await semanticSearch(R, q.query, 5);
        checkTranslator();
        const t = r.top;
        const score = t?.score ?? 0;
        const band = score >= A ? "accept" : score >= C ? "did-you-mean" : "none";
        const t1 = await matchMention(R, q.query, 1);
        out.push({ id: q.id, lang: q.lang, query: q.query, expected: q.expected, top1: t ? idToKey.get(t.product_id) ?? "?" : null, score, band, via: r.via, english: r.english, tier1_would_match: t1.tier === 1 });
      }
      const prec = (l?: Lang) => { const xs = out.filter((o) => (!l || o.lang === l) && o.band === "accept"); return { v: pct(xs.filter((o) => o.top1 === o.expected).length, xs.length), n: xs.length }; };
      const cov = (l?: Lang) => { const xs = out.filter((o) => !l || o.lang === l); return pct(xs.filter((o) => o.band !== "none" && o.top1 === o.expected).length, xs.length); };
      rows.push({ nf: "NF-10", metric: "Precision of accepted semantic matches (score >= 0.55)", byLang: Object.fromEntries(LANGS.map((l) => { const p = prec(l); return [l, `${fmtPct(p.v)} of ${p.n}`]; })) as Record<Lang, string>, overall: `${fmtPct(prec().v)} of ${prec().n}`, target: ">= 90%", pass: (prec().v ?? 0) >= 0.9 });
      rows.push({ nf: "NF-10", metric: "Correct product accepted or offered as did-you-mean", byLang: Object.fromEntries(LANGS.map((l) => [l, fmtPct(cov(l))])) as Record<Lang, string>, overall: fmtPct(cov()), target: ">= 80%", pass: (cov() ?? 0) >= 0.8 });
      for (const o of out.filter((x) => !(x.band !== "none" && x.top1 === x.expected) || (x.band === "accept" && x.top1 !== x.expected))) {
        console.log(`   ✗ ${o.id} "${o.query}" [en: ${o.english ?? "-"}] expected ${o.expected} → ${o.top1} score ${o.score.toFixed(3)} (${o.band}, via ${o.via})`);
      }
      const contaminated = out.filter((o) => o.tier1_would_match);
      if (contaminated.length) console.log(`   note: ${contaminated.length}/${out.length} queries would also be caught by tier-1 keywords: ${contaminated.map((c) => c.id).join(", ")}`);
      details.ts3 = out;
    }

    // ======================= TS-4 reply classification (Gemini) =============
    if (run("ts4")) {
      console.log("\n[TS-4] reply classification (awaiting_confirmation=true)");
      const ts4 = readJson<Ts4>("ts4-reply-classification.json");
      let done = 0;
      try {
        for (const r of ts4.replies) {
          if (cp.ts4[r.id]) { done++; continue; }
          try {
            const p = await gemini<Pred>(`TS-4 ${r.id}`, "/extract-order-intent", { message: r.text, awaiting_confirmation: true });
            cp.ts4[r.id] = { intent: p.intent, items: p.items ?? [] };
          } catch (err) {
            if (err instanceof QuotaStop) throw err;
            cp.ts4[r.id] = { intent: "ERROR", items: [], error: String((err as Error).message).slice(0, 200) };
          }
          saveCp();
          done++;
        }
      } catch (err) {
        if (!(err instanceof QuotaStop)) throw err;
        stopped = `${err.message} (TS-4: ${done}/${ts4.replies.length} done)`;
      }
      const norm = (i: string) => (i === "CANCEL" ? "REJECT" : i);
      const scored = ts4.replies.filter((r) => cp.ts4[r.id]).map((r) => ({ ...r, got: cp.ts4[r.id].intent, ok: norm(cp.ts4[r.id].intent) === r.expected }));
      const acc = (l?: Lang) => { const xs = scored.filter((x) => !l || x.lang === l); return pct(xs.filter((x) => x.ok).length, xs.length); };
      const bare = (l?: Lang) => { const xs = scored.filter((x) => x.bare && (!l || x.lang === l)); return { v: pct(xs.filter((x) => x.got === "CONFIRM").length, xs.length), n: xs.length }; };
      const partial = scored.length < ts4.replies.length ? ` [partial ${scored.length}/${ts4.replies.length}]` : "";
      rows.push({ nf: "NF-11", metric: `Reply classification accuracy${partial}`, byLang: Object.fromEntries(LANGS.map((l) => [l, fmtPct(acc(l))])) as Record<Lang, string>, overall: fmtPct(acc()), target: ">= 95% each language", pass: partial ? null : LANGS.every((l) => (acc(l) ?? 0) >= 0.95) });
      rows.push({ nf: "NF-11", metric: `Bare yes / haan / ok -> CONFIRM${partial}`, byLang: Object.fromEntries(LANGS.map((l) => { const b = bare(l); return [l, `${fmtPct(b.v)} of ${b.n}`]; })) as Record<Lang, string>, overall: fmtPct(bare().v), target: "100%", pass: partial ? null : bare().v === 1 });
      for (const x of scored.filter((s) => !s.ok)) console.log(`   ✗ ${x.id} "${x.text}" expected ${x.expected} → ${x.got}${cp.ts4[x.id].error ? " (" + cp.ts4[x.id].error + ")" : ""}`);
      details.ts4 = scored;
    }

    // ======================= TS-1 intent + NER (Gemini) =====================
    if (run("ts1") && !stopped) {
      console.log("\n[TS-1] intent classification + item/quantity extraction");
      const ts1 = readJson<{ items: Ts1Item[] }>("ts1-intent-ner.json").items;
      let done = 0;
      try {
        for (const m of ts1) {
          if (cp.ts1[m.id]) { done++; continue; }
          try {
            const p = await gemini<Pred>(`TS-1 ${m.id}`, "/extract-order-intent", { message: m.text, awaiting_confirmation: false });
            const items = (p.items ?? []).map((i) => ({ product_mention: i.product_mention, quantity: Number(i.quantity), unit: i.unit ?? "" }));
            enrichUnitsFromText(items, m.text); // same post-processing the agent applies
            cp.ts1[m.id] = { intent: p.intent, items };
          } catch (err) {
            if (err instanceof QuotaStop) throw err;
            cp.ts1[m.id] = { intent: "ERROR", items: [], error: String((err as Error).message).slice(0, 200) };
          }
          saveCp();
          done++;
          if (done % 25 === 0) console.log(`   ${done}/${ts1.length}`);
        }
      } catch (err) {
        if (!(err instanceof QuotaStop)) throw err;
        stopped = `${err.message} (TS-1: ${done}/${ts1.length} done)`;
      }
      const scored = ts1.filter((m) => cp.ts1[m.id]).map((m) => {
        const p = cp.ts1[m.id];
        const intentOk = p.intent === m.intent || (m.intent_alternatives ?? []).includes(p.intent);
        const s = m.intent === "ORDER" ? scoreItems(m.items, p.items) : null;
        return { ...m, got: p, intentOk, s };
      });
      const acc = (l?: Lang) => { const xs = scored.filter((x) => !l || x.lang === l); return pct(xs.filter((x) => x.intentOk).length, xs.length); };
      const f1 = (l?: Lang) => {
        const xs = scored.filter((x) => x.s && (!l || x.lang === l));
        const tp = xs.reduce((a, x) => a + x.s!.tp, 0), fp = xs.reduce((a, x) => a + x.s!.fp, 0), fn = xs.reduce((a, x) => a + x.s!.fn, 0);
        const P = tp + fp ? tp / (tp + fp) : 0, Rc = tp + fn ? tp / (tp + fn) : 0;
        return xs.length ? (P + Rc ? (2 * P * Rc) / (P + Rc) : 0) : null;
      };
      const partial = scored.length < ts1.length ? ` [partial ${scored.length}/${ts1.length}]` : "";
      rows.push({ nf: "NF-08", metric: `Intent accuracy${partial}`, byLang: Object.fromEntries(LANGS.map((l) => [l, fmtPct(acc(l))])) as Record<Lang, string>, overall: fmtPct(acc()), target: ">= 90% each language", pass: partial ? null : LANGS.every((l) => (acc(l) ?? 0) >= 0.9) });
      rows.push({ nf: "NF-08", metric: `Item/quantity F1 (ORDER messages)${partial}`, byLang: Object.fromEntries(LANGS.map((l) => [l, fmtNum(f1(l))])) as Record<Lang, string>, overall: fmtNum(f1()), target: ">= 0.85 each language", pass: partial ? null : LANGS.every((l) => (f1(l) ?? 0) >= 0.85) });
      const mis = scored.filter((x) => !x.intentOk || (x.s && (x.s.fn || x.s.fp)));
      for (const x of mis) {
        const parts: string[] = [];
        if (!x.intentOk) parts.push(`intent ${x.intent} → ${x.got.intent}`);
        if (x.s && (x.s.fn || x.s.fp)) parts.push(`items gold [${x.items.map((i) => `${i.quantity}${i.unit ? " " + i.unit : ""} ${i.product_mention}`).join("; ")}] got [${x.got.items.map((i) => `${i.quantity}${i.unit ? " " + i.unit : ""} ${i.product_mention}`).join("; ")}]`);
        console.log(`   ✗ ${x.id} "${x.text}" ${parts.join(" | ")}`);
      }
      const missp = scored.filter((x) => x.misspelled);
      console.log(`   misspelled subset intent accuracy: ${fmtPct(pct(missp.filter((x) => x.intentOk).length, missp.length))} (${missp.length} messages)`);
      details.ts1 = scored.map((x) => ({ id: x.id, lang: x.lang, text: x.text, intent: x.intent, got_intent: x.got.intent, intent_ok: x.intentOk, gold_items: x.items, got_items: x.got.items, score: x.s }));
    } else if (run("ts1") && stopped) {
      rows.push({ nf: "NF-08", metric: "Intent accuracy / item F1", byLang: { en: "-", ur: "-", ru: "-" }, overall: "not run", target: ">= 90% / >= 0.85", pass: null, note: "stopped on quota before TS-1" });
    }
  } finally {
    // ---- cleanup: throwaway retailer graph + FAISS files ----
    await prisma.productKeywordMapping.deleteMany({ where: { retailer_id: R } });
    await prisma.productVectorIndex.deleteMany({ where: { retailer_id: R } });
    await prisma.product.deleteMany({ where: { retailer_id: R } });
    await prisma.retailer.deleteMany({ where: { retailer_id: R } });
    await prisma.user.deleteMany({ where: { user_id: user.user_id } });
    const faissDir = process.env.FAISS_INDEX_DIR ? path.resolve(AI_SERVICE_DIR, process.env.FAISS_INDEX_DIR) : path.join(AI_SERVICE_DIR, "data", "faiss");
    for (const f of [`${R}.faiss`, `${R}.ids.json`]) fs.rmSync(path.join(faissDir, f), { force: true });
  }

  // ---- results table ----------------------------------------------------
  const header = "| NF ID | Metric | English | Urdu | Roman Urdu | Overall | Target | Pass/Fail |";
  const lines = [header, "|---|---|---|---|---|---|---|---|",
    ...rows.map((r) => `| ${r.nf} | ${r.metric} | ${r.byLang.en} | ${r.byLang.ur} | ${r.byLang.ru} | ${r.overall} | ${r.target} | ${r.pass == null ? "INCOMPLETE" : r.pass ? "Pass" : "Fail"} |`)];
  const title = `AI accuracy evaluation — run ${runDate} — model ${model}${isStub ? " — STUB DRY RUN (NOT VALID)" : ""}`;
  console.log(`\n${title}\n${lines.join("\n")}`);
  console.log(`\nGemini calls this run: ${geminiCalls}${stopped ? `\nSTOPPED: ${stopped}. Re-run the same command to resume from the checkpoint.` : ""}`);

  if (!isStub) {
    // A partial run (--only) must not overwrite the day's full results file.
    const fullRun = ["ts1", "ts2", "ts3", "ts4", "ts5", "ts6"].every((t) => ONLY.includes(t));
    const base = path.join(RESULTS, `eval-results-${runDate}${fullRun ? "" : `-partial-${ONLY.join("-")}`}`);
    fs.writeFileSync(`${base}.json`, JSON.stringify({ run_date: runDate, model, ai_service: AI, stopped, rows, details }, null, 1));
    const labelStatus = readJson<{ _meta: { status: string } }>("ts1-intent-ner.json")._meta.status;
    fs.writeFileSync(`${base}.md`, `# ${title}\n\n${lines.join("\n")}\n${stopped ? `\n**Stopped:** ${stopped}\n` : ""}\nTest sets: scripts/eval-data/ts1..ts6 (TS-1..TS-4 label status: ${labelStatus}). Details: ${path.basename(base)}.json\n`);
    console.log(`Results written to ${base}.md / .json`);
  }
  await prisma.$disconnect();
  process.exit(stopped ? 2 : 0);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
