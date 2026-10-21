/**
 * Generic unit + pack-size reconciliation (Module 5 — unit-aware ordering).
 *
 * Deliberately domain-agnostic: it knows measurement *dimensions* (mass, volume,
 * count), NOT products. A retailer stocks each product as discrete items of
 * `pack_size` `unit` each (e.g. a 5 kg bag → unit "kg", pack_size 5; a plain
 * countable item → unit "unit", pack_size 1 — the defaults, which reproduce the
 * old count-only behavior). Given a customer's requested amount + unit, we work
 * out how many whole stock items that is — and, when the request can't be met by
 * the available pack size, say what pack IS available instead of rejecting.
 */

// Aliases → canonical unit token. Unknown units normalize to null (treated as "no
// unit given"), so a stray word never blocks an order.
const UNIT_ALIASES: Record<string, string> = {
  kg: "kg", kgs: "kg", kilo: "kg", kilos: "kg", kilogram: "kg", kilograms: "kg", kgm: "kg",
  g: "g", gm: "g", gms: "g", gram: "g", grams: "g", gramme: "g", grammes: "g",
  mg: "mg", milligram: "mg", milligrams: "mg",
  l: "l", ltr: "l", ltrs: "l", liter: "l", litre: "l", liters: "l", litres: "l",
  ml: "ml", milliliter: "ml", millilitre: "ml", milliliters: "ml", millilitres: "ml",
  piece: "piece", pieces: "piece", pc: "piece", pcs: "piece", item: "piece", items: "piece",
  pack: "pack", packs: "pack", packet: "pack", packets: "pack",
  dozen: "dozen", dozens: "dozen",
  unit: "unit", units: "unit",
};

type Dimension = "mass" | "volume" | "count";
const DIMENSION: Record<string, Dimension> = {
  kg: "mass", g: "mass", mg: "mass",
  l: "volume", ml: "volume",
  piece: "count", pack: "count", dozen: "count", unit: "count",
};
// Conversion to each dimension's base unit (mass→g, volume→ml, count→piece).
const TO_BASE: Record<string, number> = {
  kg: 1000, g: 1, mg: 0.001,
  l: 1000, ml: 1,
  piece: 1, pack: 1, unit: 1, dozen: 12,
};
// How a canonical unit reads in a reply.
const DISPLAY: Record<string, string> = {
  kg: "kg", g: "g", mg: "mg", l: "L", ml: "ml",
  piece: "piece", pack: "pack", dozen: "dozen", unit: "",
};

export function normalizeUnit(u?: string | null): string | null {
  if (!u) return null;
  return UNIT_ALIASES[u.trim().toLowerCase()] ?? null;
}

// Alternation of every unit alias (longest-first so "kilograms" wins over "kg"),
// used to deterministically recover a unit from the raw message text.
const UNIT_WORDS_RE =
  "kilograms|kilogram|kilos|kilo|kgs|kg|grams|gram|gms|gm|mg|g|" +
  "millilitres|milliliters|millilitre|milliliter|litres|liters|litre|liter|ltr|ml|l|" +
  "pieces|piece|pcs|pc|packets|packet|packs|pack|dozens|dozen|units|unit";

/**
 * Deterministically fill in a missing unit from the customer's raw text. The
 * NER (Gemini) is inconsistent about emitting `unit` (e.g. it caught "kg" for
 * "3kg" but not "2kg" in the same conversation), so when an extracted item has no
 * recognized unit we look for "<its quantity><unit>" in the message and apply it.
 * This makes unit handling consistent regardless of the LLM's mood. Mutates + returns.
 */
export function enrichUnitsFromText<T extends { quantity: number; unit?: string | null }>(
  items: T[],
  text: string | null | undefined,
): T[] {
  if (!text) return items;
  const low = text.toLowerCase();
  for (const it of items) {
    if (normalizeUnit(it.unit ?? null)) continue; // already has a recognized unit
    const qStr = Number.isInteger(it.quantity)
      ? String(it.quantity)
      : String(it.quantity).replace(".", "\\.");
    // "<qty><optional space><unit-word>" with a boundary, not preceded by a digit.
    const re = new RegExp(`(?:^|[^\\d.])${qStr}\\s*(${UNIT_WORDS_RE})\\b`, "i");
    const m = low.match(re);
    const u = m ? normalizeUnit(m[1]) : null;
    if (u) it.unit = u;
  }
  return items;
}
export function unitDimension(canonical: string): Dimension | null {
  return DIMENSION[canonical] ?? null;
}

function fmtNum(n: number): string {
  return Number.isInteger(n) ? String(n) : String(Math.round(n * 100) / 100);
}

/** "2kg", "500g", "3 pieces", or just "2" when no (meaningful) unit was given. */
export function amountLabel(amount: number, rawUnit?: string | null): string {
  const u = normalizeUnit(rawUnit);
  if (!u || u === "unit") return fmtNum(amount);
  const d = DISPLAY[u] ?? u;
  return u === "piece" || u === "pack" || u === "dozen"
    ? `${fmtNum(amount)} ${d}${amount === 1 ? "" : "s"}`
    : `${fmtNum(amount)}${d}`;
}

/** "5kg", "1L", "6-piece" — how one stock item (pack) of this product reads. */
export function packLabel(unit: string, packSize: number): string {
  const u = normalizeUnit(unit) ?? "unit";
  const d = DISPLAY[u] ?? u;
  if (u === "unit") return fmtNum(packSize); // plain count item
  return u === "piece" || u === "pack" || u === "dozen"
    ? `${fmtNum(packSize)}-${d}`
    : `${fmtNum(packSize)}${d}`;
}

function escapeRegExp(s: string): string {
  return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

/**
 * A product name for customer-facing replies with a REDUNDANT trailing pack-size
 * token stripped. When a retailer bakes the size into the product name ("Atta 5kg")
 * and we separately append the pack descriptor ("… 5kg packs available"), the size
 * would otherwise read twice ("we don't have 4kg packs of Atta 5kg, but we do have
 * 5kg packs"). This strips only a trailing "<pack_size><unit>" (e.g. "5kg", "5 kg",
 * "5kgs") that matches THIS product's configured pack size — leaving a plain name
 * ("Atta") untouched, never touching a size mid-name, and never returning empty.
 * A no-op for plain count items (unit "unit"/unset), which have no pack descriptor.
 */
export function displayProductName(
  name: string,
  unit?: string | null,
  packSize?: number | null,
): string {
  const trimmed = name.trim();
  const u = normalizeUnit(unit);
  if (!u || u === "unit") return trimmed;
  const size = packSize != null && packSize > 0 ? packSize : null;
  if (size == null) return trimmed;
  // Every alias that normalizes to this canonical unit (kg → kg|kgs|kilo|…),
  // longest-first so a longer alias wins over a prefix of it.
  const aliases = Object.keys(UNIT_ALIASES)
    .filter((a) => UNIT_ALIASES[a] === u)
    .sort((a, b) => b.length - a.length)
    .map(escapeRegExp);
  const re = new RegExp(
    `[\\s,\\-]*\\b(\\d+(?:\\.\\d+)?)[\\s\\-]*(?:${aliases.join("|")})\\b\\s*$`,
    "i",
  );
  const m = trimmed.match(re);
  if (m && m.index !== undefined && Math.abs(Number(m[1]) - size) < 1e-6) {
    const stripped = trimmed.slice(0, m.index).trim();
    if (stripped.length > 0) return stripped;
  }
  return trimmed;
}

export interface Fulfillment {
  // Number of whole stock items (packs) to draft/deduct when fulfillable.
  packs: number;
  ok: boolean;
  // Why it can't be fulfilled exactly (only when !ok):
  //  - amount_not_in_packs: right dimension, but the amount isn't a whole number
  //    of the product's pack size (e.g. 2 kg requested, only 5 kg packs).
  //  - incompatible_unit: the requested unit is a different dimension than the
  //    product's (e.g. "2 litres" of something sold by weight).
  issue?: "amount_not_in_packs" | "incompatible_unit";
}

/**
 * Reconcile a requested amount + unit against a product's stock unit/pack size.
 * Returns how many whole packs to fulfill, or an `issue` describing why the exact
 * request can't be met (the caller turns that into a "here's what we DO have" reply).
 */
export function resolveFulfillment(
  product: { unit: string; pack_size: number },
  amount: number,
  requestedUnitRaw: string | null,
): Fulfillment {
  const pUnit = normalizeUnit(product.unit) ?? "unit";
  const pDim = unitDimension(pUnit) ?? "count";
  const packSize = product.pack_size > 0 ? product.pack_size : 1;

  // "Precise quantity matters" only for a configured pack model: a measured unit
  // (mass/volume) OR a non-1 pack size. A plain countable item (unit="unit"/count,
  // pack_size=1 — the default) keeps the old behavior: quantity = item count, and
  // any stray unit on the request is ignored (never blocks the order).
  const packaged = pDim !== "count" || packSize !== 1;
  const qty = Math.max(1, Math.ceil(amount));
  if (!packaged) return { packs: qty, ok: true };

  const reqUnit = normalizeUnit(requestedUnitRaw);
  // No unit, or a WHOLE-ITEM/container word (pack / packet / bag / box / unit) →
  // the customer is counting STOCK ITEMS, so N items regardless of the product's
  // measured unit. ("1 pack of a 5kg-bag product" = 1 bag; "add 1 pack" must never
  // be rejected as an incompatible unit.) bag/box normalize to null → also here.
  if (!reqUnit || reqUnit === "unit" || reqUnit === "pack") {
    return { packs: qty, ok: true };
  }

  const reqDim = unitDimension(reqUnit); // "count" (piece/dozen) | "mass" | "volume"

  if (pDim !== "count") {
    // Measured product (mass/volume).
    if (reqDim === "count") {
      // A count word (piece/dozen) for a measured product = N whole stock items
      // ("1 piece of atta" → 1 bag), not a measurement — never reject.
      return { packs: qty, ok: true };
    }
    if (reqDim !== pDim) {
      // Genuine cross-dimension request, e.g. litres of a by-weight product.
      return { packs: 0, ok: false, issue: "incompatible_unit" };
    }
    // else: same measured dimension → reconcile below.
  } else {
    // Count product with a real pack size (e.g. eggs, 12 per carton).
    if (reqDim !== "count") {
      // A weight/volume for a counted product — treat leniently as N items.
      return { packs: qty, ok: true };
    }
    // else: count vs count (pieces/dozen) → reconcile below.
  }

  // Reconcile: convert the requested amount into the product's unit, then into
  // packs. It must come out to a whole number of packs (≥1) to be fulfillable.
  const requestedInProductUnit = (amount * TO_BASE[reqUnit]) / TO_BASE[pUnit];
  const packs = requestedInProductUnit / packSize;
  const rounded = Math.round(packs);
  if (rounded >= 1 && Math.abs(packs - rounded) < 1e-6) {
    return { packs: rounded, ok: true };
  }
  return { packs: 0, ok: false, issue: "amount_not_in_packs" };
}
