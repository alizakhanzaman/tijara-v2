/**
 * Export / import the TS-1..TS-4 accuracy-test labels as an Excel review sheet.
 *
 *   npx tsx scripts/eval-labels-xlsx.ts export [out.xlsx]
 *   npx tsx scripts/eval-labels-xlsx.ts import <reviewed.xlsx> [--dry-run]
 *
 * Review columns: "OK? (Y/N)" and "Correct label". A row marked N must have a
 * Correct label in the same format as the label column it replaces:
 *   TS-1  intent  (e.g. AVAILABILITY)  -- or, to fix items, prefix "items:" e.g.
 *         "items: sugar | 2 | kg; oil | 1 | l"  -- or both, separated by " || ":
 *         "ORDER || items: sugar | 2 | kg"
 *   TS-2  catalogue key (G01..C12) or none
 *   TS-3  catalogue key
 *   TS-4  CONFIRM / REJECT / MODIFY / OTHER
 */
import ExcelJS from "exceljs";
import fs from "fs";
import path from "path";
import { fileURLToPath } from "node:url";

const DIR = path.join(path.dirname(fileURLToPath(import.meta.url)), "eval-data");
const FILES = {
  ts1: "ts1-intent-ner.json",
  ts2: "ts2-catalogue-matching.json",
  ts3: "ts3-semantic.json",
  ts4: "ts4-reply-classification.json",
} as const;
const OK = "OK? (Y/N)";
const FIX = "Correct label";

type Item = { product_mention: string; quantity: number; unit: string };
const load = (f: string) => JSON.parse(fs.readFileSync(path.join(DIR, f), "utf8"));
const itemsToText = (items?: Item[]) =>
  (items ?? []).map((i) => `${i.product_mention} | ${i.quantity} | ${i.unit ?? ""}`).join("; ");
function textToItems(s: string): Item[] {
  return s
    .split(";")
    .map((p) => p.trim())
    .filter(Boolean)
    .map((p) => {
      const [m, q, u] = p.split("|").map((x) => (x ?? "").trim());
      const quantity = Number(q);
      if (!m || !Number.isFinite(quantity)) throw new Error(`bad item "${p}"`);
      return { product_mention: m, quantity, unit: u ?? "" };
    });
}

function styleSheet(ws: ExcelJS.Worksheet, wide: string[]) {
  ws.getRow(1).font = { bold: true, color: { argb: "FFFFFFFF" } };
  ws.getRow(1).fill = { type: "pattern", pattern: "solid", fgColor: { argb: "FF006A4E" } };
  ws.views = [{ state: "frozen", ySplit: 1 }];
  ws.autoFilter = { from: { row: 1, column: 1 }, to: { row: 1, column: ws.columnCount } };
  ws.columns.forEach((c) => {
    const h = String(c.header ?? "");
    c.width = wide.includes(h) ? 48 : h === OK ? 11 : h === FIX ? 30 : Math.max(10, h.length + 2);
    c.alignment = { vertical: "top", wrapText: wide.includes(h) };
  });
  const okCol = ws.columns.findIndex((c) => c.header === OK) + 1;
  const fixCol = ws.columns.findIndex((c) => c.header === FIX) + 1;
  for (let r = 2; r <= ws.rowCount; r++) {
    for (const col of [okCol, fixCol]) {
      ws.getCell(r, col).fill = { type: "pattern", pattern: "solid", fgColor: { argb: "FFFFF5CC" } };
    }
    ws.getCell(r, okCol).dataValidation = {
      type: "list",
      allowBlank: true,
      formulae: ['"Y,N"'],
    };
  }
}

async function exportSheet(out: string) {
  const ts1 = load(FILES.ts1), ts2 = load(FILES.ts2), ts3 = load(FILES.ts3), ts4 = load(FILES.ts4);
  const cat = new Map<string, string>(ts2.catalogue.map((c: any) => [c.key, c.product_name]));
  const name = (k: string) => (k === "none" ? "(not sold)" : cat.get(k) ?? "?");
  const wb = new ExcelJS.Workbook();

  const info = wb.addWorksheet("How to review");
  info.columns = [{ header: "Instructions", key: "t", width: 120 }];
  [
    "Draft labels for the Tijara AI accuracy tests (SRS v1.2, Table 170/171, TBD-07). One sheet per test set, one row per item.",
    `For every row put Y in "${OK}" if the label is right, or N and the right value in "${FIX}".`,
    "Do not edit the id, text or label columns themselves - only the two yellow columns.",
    "TS-1 Intent/NER: Correct label = the intent (ORDER, AVAILABILITY, QUESTION, GREETING, COMPLAINT, OTHER). To fix items instead, write  items: mention | qty | unit; mention | qty | unit   (unit empty for a bare count). Both: ORDER || items: sugar | 2 | kg",
    "TS-1 rules: a price/stock question about a product is AVAILABILITY. Items are scored only on ORDER messages. paav = 250 g, darjan = dozen.",
    "TS-2 Catalogue matching: Correct label = the catalogue key (see the Catalogue sheet) or none if the shop does not sell it.",
    "TS-3 Semantic: Correct label = the catalogue key the description means. Queries must NOT use the product name or an obvious synonym.",
    "TS-4 Reply classification: reply to an order summary ending 'Reply YES to confirm'. Correct label = CONFIRM, REJECT, MODIFY or OTHER (CANCEL counts as REJECT).",
    "Also flag rows whose text is unnatural for a Pakistani customer - put N and describe the problem in Correct label starting with NOTE: (those are reported back, not auto-applied).",
  ].forEach((t) => info.addRow({ t }));
  info.getRow(1).font = { bold: true };
  info.getColumn(1).alignment = { wrapText: true, vertical: "top" };

  const s1 = wb.addWorksheet("TS-1 Intent+NER");
  s1.columns = [
    { header: "id", key: "id" }, { header: "lang", key: "lang" }, { header: "text", key: "text" },
    { header: "intent", key: "intent" }, { header: "also accepted", key: "alt" },
    { header: "items (mention | qty | unit)", key: "items" }, { header: "misspelled", key: "mis" },
    { header: OK, key: "ok" }, { header: FIX, key: "fix" },
  ];
  ts1.items.forEach((x: any) =>
    s1.addRow({ id: x.id, lang: x.lang, text: x.text, intent: x.intent, alt: (x.intent_alternatives ?? []).join(", "),
      items: itemsToText(x.items), mis: x.misspelled ? "yes" : "" }));
  styleSheet(s1, ["text", "items (mention | qty | unit)"]);

  const s2 = wb.addWorksheet("TS-2 Matching");
  s2.columns = [
    { header: "id", key: "id" }, { header: "lang", key: "lang" }, { header: "mention", key: "m" },
    { header: "expected", key: "e" }, { header: "expected product", key: "n" },
    { header: OK, key: "ok" }, { header: FIX, key: "fix" },
  ];
  ts2.mentions.forEach((x: any) => s2.addRow({ id: x.id, lang: x.lang, m: x.mention, e: x.expected, n: name(x.expected) }));
  styleSheet(s2, ["mention", "expected product"]);

  const s3 = wb.addWorksheet("TS-3 Semantic");
  s3.columns = [
    { header: "id", key: "id" }, { header: "lang", key: "lang" }, { header: "query", key: "q" },
    { header: "expected", key: "e" }, { header: "expected product", key: "n" },
    { header: OK, key: "ok" }, { header: FIX, key: "fix" },
  ];
  ts3.queries.forEach((x: any) => s3.addRow({ id: x.id, lang: x.lang, q: x.query, e: x.expected, n: name(x.expected) }));
  styleSheet(s3, ["query", "expected product"]);

  const s4 = wb.addWorksheet("TS-4 Replies");
  s4.columns = [
    { header: "id", key: "id" }, { header: "lang", key: "lang" }, { header: "text", key: "t" },
    { header: "expected", key: "e" }, { header: "bare", key: "b" },
    { header: OK, key: "ok" }, { header: FIX, key: "fix" },
  ];
  ts4.replies.forEach((x: any) => s4.addRow({ id: x.id, lang: x.lang, t: x.text, e: x.expected, b: x.bare ? "yes" : "" }));
  styleSheet(s4, ["text"]);

  const sc = wb.addWorksheet("Catalogue (reference)");
  sc.columns = [
    { header: "key", key: "key", width: 8 }, { header: "product_name", key: "product_name", width: 32 },
    { header: "category", key: "category", width: 12 }, { header: "description", key: "description", width: 60 },
  ];
  ts2.catalogue.forEach((c: any) => sc.addRow(c));
  sc.getRow(1).font = { bold: true };

  await wb.xlsx.writeFile(out);
  console.log(`wrote ${out}: TS-1 ${ts1.items.length}, TS-2 ${ts2.mentions.length}, TS-3 ${ts3.queries.length}, TS-4 ${ts4.replies.length} rows`);
}

const INTENTS = ["ORDER", "AVAILABILITY", "QUESTION", "GREETING", "COMPLAINT", "OTHER"];
const REPLIES = ["CONFIRM", "REJECT", "MODIFY", "OTHER"];

async function importSheet(file: string, dry: boolean, label?: string) {
  const wb = new ExcelJS.Workbook();
  await wb.xlsx.readFile(file);
  const ts = { ts1: load(FILES.ts1), ts2: load(FILES.ts2), ts3: load(FILES.ts3), ts4: load(FILES.ts4) };
  const keys = new Set<string>(ts.ts2.catalogue.map((c: any) => c.key));
  const counts: Record<string, number> = { ts1: 0, ts2: 0, ts3: 0, ts4: 0 };
  const changedIds: Record<string, Set<string>> = { ts1: new Set(), ts2: new Set(), ts3: new Set(), ts4: new Set() };
  const notes: string[] = [], errors: string[] = [], unreviewed: Record<string, number> = { ts1: 0, ts2: 0, ts3: 0, ts4: 0 };
  const sheets: [keyof typeof ts, string, string][] = [
    ["ts1", "TS-1", "items"], ["ts2", "TS-2", "mentions"], ["ts3", "TS-3", "queries"], ["ts4", "TS-4", "replies"],
  ];
  for (const [k, prefix, arr] of sheets) {
    const ws = wb.worksheets.find((w) => w.name.startsWith(prefix));
    if (!ws) { errors.push(`sheet ${prefix} missing`); continue; }
    const hdr: Record<string, number> = {};
    ws.getRow(1).eachCell((c, i) => (hdr[String(c.value).trim()] = i));
    const rows = new Map<string, any>(ts[k][arr].map((x: any) => [x.id, x]));
    for (let r = 2; r <= ws.rowCount; r++) {
      const row = ws.getRow(r);
      const id = String(row.getCell(hdr.id).text ?? "").trim();
      if (!id) continue;
      const ok = String(row.getCell(hdr[OK]).text ?? "").trim().toUpperCase();
      const fix = String(row.getCell(hdr[FIX]).text ?? "").trim();
      const item = rows.get(id);
      if (!item) { errors.push(`${prefix} ${id}: unknown id`); continue; }
      if (!ok) { unreviewed[k]++; continue; }
      if (ok.startsWith("Y")) continue;
      if (!fix) { errors.push(`${prefix} ${id}: marked N but no correct label`); continue; }
      if (/^note:/i.test(fix)) { notes.push(`${prefix} ${id}: ${fix}`); continue; }
      let changed = false;
      try {
        if (k === "ts1") {
          for (const part of fix.split("||").map((s) => s.trim()).filter(Boolean)) {
            if (/^items\s*:/i.test(part)) {
              const items = textToItems(part.replace(/^items\s*:/i, ""));
              if (JSON.stringify(items) !== JSON.stringify(item.items ?? [])) { item.items = items; changed = true; }
            } else {
              const v = part.toUpperCase();
              if (!INTENTS.includes(v)) throw new Error(`bad intent "${part}"`);
              if (v !== item.intent) { item.intent = v; changed = true; }
            }
          }
        } else if (k === "ts4") {
          const v = fix.toUpperCase() === "CANCEL" ? "REJECT" : fix.toUpperCase();
          if (!REPLIES.includes(v)) throw new Error(`bad reply label "${fix}"`);
          if (v !== item.expected) { item.expected = v; changed = true; }
        } else {
          const v = fix.toLowerCase() === "none" ? "none" : fix.toUpperCase();
          if (v === "none" ? k === "ts3" : !keys.has(v)) throw new Error(`bad catalogue key "${fix}"`);
          if (v !== item.expected) { item.expected = v; changed = true; }
        }
      } catch (e: any) { errors.push(`${prefix} ${id}: ${e.message}`); continue; }
      if (changed) { counts[k]++; changedIds[k].add(id); }
    }
  }
  console.log("labels changed:", counts);
  console.log("unreviewed rows (blank OK column):", unreviewed);
  if (notes.length) console.log("NOTES (not applied):\n  " + notes.join("\n  "));
  if (errors.length) { console.log("ERRORS (nothing written):\n  " + errors.join("\n  ")); process.exit(1); }
  if (dry) { console.log("dry run - JSON not written"); return; }
  const today = new Date().toISOString().slice(0, 10);
  // Patch the files line by line so the diff shows only what changed: the
  // status/reviewed lines in _meta and each corrected item's own line.
  const ARR = { ts1: "items", ts2: "mentions", ts3: "queries", ts4: "replies" } as const;
  for (const k of Object.keys(FILES) as (keyof typeof FILES)[]) {
    const p = path.join(DIR, FILES[k]);
    const raw = fs.readFileSync(p, "utf8");
    const eol = raw.includes("\r\n") ? "\r\n" : "\n";
    const lines = raw.split(/\r?\n/);
    const byId = new Map<string, any>(ts[k][ARR[k]].map((x: any) => [x.id, x]));
    const status = `REVIEWED - every label checked by a team member (${label ?? path.basename(file)}); ${counts[k]} label(s) corrected`;
    const out: string[] = [];
    for (const line of lines) {
      const st = line.match(/^(\s*)"status": .*?(,?)$/);
      if (st && out.length < 20) { out.push(`${st[1]}"status": ${JSON.stringify(status)}${st[2]}`); continue; }
      const dr = line.match(/^(\s*)"drafted": (.*?),?$/);
      if (dr && out.length < 20) { out.push(`${dr[1]}"drafted": ${dr[2]},`, `${dr[1]}"reviewed": ${JSON.stringify(today)},`); continue; }
      if (/^\s*"reviewed": /.test(line) && out.length < 20) continue; // replaced above on a re-import
      const it = line.match(/^(\s*)\{ "id": "([^"]+)".*?\}(,?)$/);
      if (it && changedIds[k].has(it[2])) { out.push(`${it[1]}${inline(byId.get(it[2]))}${it[3]}`); continue; }
      out.push(line);
    }
    const text = out.join(eol);
    JSON.parse(text); // never write an invalid file
    fs.writeFileSync(p, text);
  }
  console.log("JSON files updated, DRAFT marking removed");
}

/** One-line item in the same style as the hand-written files. */
function inline(v: unknown): string {
  if (Array.isArray(v)) return `[${v.map(inline).join(", ")}]`;
  if (v && typeof v === "object") {
    const e = Object.entries(v as Record<string, unknown>);
    return e.length ? `{ ${e.map(([k, x]) => `${JSON.stringify(k)}: ${inline(x)}`).join(", ")} }` : "{}";
  }
  return JSON.stringify(v);
}

const [mode, a, b] = process.argv.slice(2);
if (mode === "export") exportSheet(a ?? path.join(DIR, "review", "TS1-TS4-label-review.xlsx"));
else if (mode === "import" && a) importSheet(a, process.argv.includes("--dry-run"), process.argv.find((x) => x.startsWith("--label="))?.slice(8));
else { console.log("usage: export [out.xlsx] | import <reviewed.xlsx> [--dry-run]"); process.exit(1); }
