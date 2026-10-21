import { env } from "../../config/env.ts";
import { prisma } from "../../lib/prisma.ts";
import { fuzzyWordMatch, normalizeText } from "../knowledge/knowledge.matching.ts";
import { effectivePrice, isDiscountLive } from "../product/pricing.ts";
import { matchProductSemantic, rebuildSemanticIndex } from "./agent.aiClient.ts";
import { normalizeUnit, resolveFulfillment } from "./units.ts";

// "needs_variant" (Module 4) — the mention resolved to a variant PARENT but the
// specific variant isn't pinned down yet (attributes missing/ambiguous, or the
// requested combination doesn't exist). The turn builder turns this into a
// clarify question and stashes pending_variant_selection.
export type MatchStatus = "matched" | "clarify" | "none" | "needs_variant";

export interface MatchedProduct {
  product_id: string;
  product_name: string;
  // `price` is the EFFECTIVE (customer-facing) price — the discounted price when an
  // applied promotion is live, else the list price. `original_price` +
  // `discount_percent` let a reply show "was X, now Y (Z% OFF)".
  price: string;
  original_price: string;
  discount_percent: number | null;
  stock_quantity: number;
  // Generic unit/pack model (Module 5 unit-aware ordering).
  unit: string;
  pack_size: number;
}

// Carried on a "needs_variant" match so the turn builder can ask the right
// question and remember where to resume (Module 4 product variants).
export interface VariantContext {
  parent_product_id: string;
  parent_name: string;
  // The values detected so far (e.g. { Color: "Blue" }) — accumulated across turns.
  detected_values: Record<string, string>;
  // Axes still needed to pin a single variant (e.g. ["Size"]).
  missing_axes: string[];
  // For each still-needed axis, the values actually offered by the remaining
  // candidates (what to list back to the customer).
  options: Record<string, string[]>;
  // How many variants still match the detected values (0 = combo unavailable).
  candidate_count: number;
}

export interface MentionMatch {
  mention: string;
  // Number of STOCK ITEMS (packs) to fulfill/deduct — resolved from the requested
  // amount+unit against the product's pack size (0 when there's a unit_issue).
  quantity: number;
  status: MatchStatus;
  tier: 1 | 2 | null; // which tier resolved it (null when unmatched with no tier-2 hit)
  score: number | null; // cosine score for tier-2, null for tier-1
  product: MatchedProduct | null;
  // The raw amount + unit the customer asked for (for messaging), and — when the
  // request can't be met by the product's pack size — why. Only set on matches.
  requested_amount?: number;
  requested_unit?: string | null;
  unit_issue?: "amount_not_in_packs" | "incompatible_unit";
  // Set only when status === "needs_variant".
  variant_context?: VariantContext;
}

const norm = (s: string): string => s.trim().toLowerCase();

// The product-row fields needed to resolve effective (discount-aware) pricing.
const productPricingSelect = {
  product_id: true,
  product_name: true,
  price: true,
  discount_percent: true,
  discounted_price: true,
  discount_expires_at: true,
  stock_quantity: true,
  unit: true,
  pack_size: true,
} as const;

// Pricing fields + the variant columns (Module 4) so a matched row can be checked
// for is_variant_parent and a child can be filtered by its variant_values.
const variantAwareSelect = {
  ...productPricingSelect,
  is_variant_parent: true,
  parent_product_id: true,
  variant_attributes: true,
  variant_values: true,
} as const;

function toMatched(p: {
  product_id: string;
  product_name: string;
  price: import("../../../generated/prisma/client.ts").Prisma.Decimal;
  discount_percent: import("../../../generated/prisma/client.ts").Prisma.Decimal | null;
  discounted_price: import("../../../generated/prisma/client.ts").Prisma.Decimal | null;
  discount_expires_at: Date | null;
  stock_quantity: number;
  unit: string;
  pack_size: { toString(): string };
}): MatchedProduct {
  const live = isDiscountLive(p);
  return {
    product_id: p.product_id,
    product_name: p.product_name,
    // Effective price: the discounted price while a promotion is live, else list.
    price: effectivePrice(p).toString(),
    original_price: p.price.toString(),
    discount_percent: live && p.discount_percent != null ? Number(p.discount_percent) : null,
    stock_quantity: p.stock_quantity,
    unit: p.unit,
    pack_size: Number(p.pack_size),
  };
}

/** Build the unit-aware fields of a MentionMatch (packs to fulfill + any issue). */
function withFulfillment(
  base: MentionMatch,
  product: MatchedProduct,
  amount: number,
  unitRaw: string | null,
): MentionMatch {
  const f = resolveFulfillment(product, amount, unitRaw);
  return {
    ...base,
    quantity: f.packs,
    requested_amount: amount,
    requested_unit: normalizeUnit(unitRaw),
    unit_issue: f.issue,
  };
}

/** Tokenize for fuzzy matching (normalized; punctuation stripped, lowercased). */
function fuzzyTokens(s: string): string[] {
  return normalizeText(s).split(" ").filter((t) => t.length > 0);
}

/**
 * Tier-1 FUZZY fallback — typo-tolerant product-name matching, used ONLY when the
 * exact/substring name + keyword matching miss. Corrects small typos in the
 * customer's mention ("ataa" → "Atta", "suger" → "Sugar", "basmti" → "Basmati")
 * by token-level edit-distance matching (reusing the KB matcher's `fuzzyWordMatch`
 * — length-scaled OSA distance + a prefix rule) against each product's name +
 * keyword tokens. Deliberately strict so it can't fire the wrong product: EVERY
 * significant mention token must fuzzy-match a product token, and at least one
 * matched token must be >= 4 chars (a 2–3 char coincidence can't trigger it). No
 * embedding/AI — instant, and runs before the tier-2 semantic fallback.
 */
function fuzzyTier1<T extends { product_id: string; product_name: string }>(
  products: T[],
  keywordTokensByProduct: Map<string, string[]>,
  mention: string,
): T | null {
  const mTokens = fuzzyTokens(mention).filter(
    (t) => t.length >= 2 && !/^\d+$/.test(t),
  );
  if (mTokens.length === 0) return null;

  let best: T | null = null;
  let bestScore = 0;
  for (const p of products) {
    const cand = new Set<string>([
      ...fuzzyTokens(p.product_name),
      ...(keywordTokensByProduct.get(p.product_id) ?? []),
    ]);
    if (cand.size === 0) continue;
    const candList = [...cand];
    let matched = 0;
    let strong = false;
    for (const mt of mTokens) {
      if (candList.some((ct) => fuzzyWordMatch(ct, mt) || fuzzyWordMatch(mt, ct))) {
        matched += 1;
        if (mt.length >= 4) strong = true;
      }
    }
    // Accept only a near-exact correction: all mention tokens matched + one strong.
    if (matched === mTokens.length && strong) {
      // Prefer the closest (fewest candidate tokens = tightest product) on ties.
      const score = matched - cand.size * 1e-6;
      if (score > bestScore) {
        bestScore = score;
        best = p;
      }
    }
  }
  return best;
}

/**
 * Tier 1 — deterministic keyword/name match over the retailer's ACTIVE catalog.
 * Product-name match first (exact or substring either direction), then the
 * Gemini-generated keyword mappings, then a typo-tolerant FUZZY fallback. Fast, no
 * embedding, carries most of the Roman-Urdu load. Returns the product or null.
 * Retailer-scoped throughout.
 */
async function tier1Match(retailerId: string, mention: string) {
  const m = norm(mention);
  if (!m) return null;

  const products = await prisma.product.findMany({
    // Exclude variant children (parent_product_id != null) — the base noun must
    // resolve to the PARENT; the specific variant is then picked by resolveVariant.
    where: { retailer_id: retailerId, is_active: true, parent_product_id: null },
    select: variantAwareSelect,
  });

  for (const p of products) {
    const name = norm(p.product_name);
    if (name === m || name.includes(m) || m.includes(name)) return p;
  }

  const mappings = await prisma.productKeywordMapping.findMany({
    where: { retailer_id: retailerId },
    select: { product_id: true, keywords: true },
  });
  const byId = new Map(products.map((p) => [p.product_id, p]));
  for (const mapping of mappings) {
    const kws = Array.isArray(mapping.keywords)
      ? (mapping.keywords as unknown[]).map((k) => norm(String(k)))
      : [];
    if (kws.some((k) => k !== "" && (k === m || m.includes(k) || k.includes(m)))) {
      const p = byId.get(mapping.product_id); // only active products are in byId
      if (p) return p;
    }
  }

  // Typo-tolerant fallback (only active products, keyed to their keyword tokens).
  const kwTokensByProduct = new Map<string, string[]>();
  for (const mapping of mappings) {
    if (!byId.has(mapping.product_id)) continue;
    const kws = Array.isArray(mapping.keywords)
      ? (mapping.keywords as unknown[]).map(String)
      : [];
    kwTokensByProduct.set(mapping.product_id, kws.flatMap((k) => fuzzyTokens(k)));
  }
  return fuzzyTier1(products, kwTokensByProduct, mention);
}

/**
 * (Re)build the retailer's FAISS index from its ACTIVE catalog (name +
 * description + keywords), then record the path + clear the stale flag. Node
 * owns the corpus/DB; the ai-service does the embedding + file I/O.
 */
export async function rebuildIndexForRetailer(retailerId: string) {
  const products = await prisma.product.findMany({
    // Variant children are excluded from the semantic corpus — the base noun must
    // land on the parent, which resolveVariant then narrows to a specific variant.
    where: { retailer_id: retailerId, is_active: true, parent_product_id: null },
    select: {
      product_id: true,
      product_name: true,
      description: true,
      variant_attributes: true,
    },
  });
  const mappings = await prisma.productKeywordMapping.findMany({
    where: { retailer_id: retailerId },
    select: { product_id: true, keywords: true },
  });
  const kwById = new Map(
    mappings.map((mm) => [
      mm.product_id,
      Array.isArray(mm.keywords) ? (mm.keywords as unknown[]).map(String) : [],
    ]),
  );

  const corpus = products.map((p) => ({
    product_id: p.product_id,
    // For a variant parent, fold its attribute values (e.g. Blue Red / S M L) into
    // the embedded text so "blue medium t-shirt" still lands on the parent.
    text: [
      p.product_name,
      p.description,
      ...(kwById.get(p.product_id) ?? []),
      ...attributeValueWords(p.variant_attributes),
    ].join(" "),
  }));

  const result = await rebuildSemanticIndex(retailerId, corpus);
  await prisma.productVectorIndex.upsert({
    where: { retailer_id: retailerId },
    update: {
      index_file_path: result.index_file_path,
      is_stale: false,
      is_corrupted: false,
      last_synced_at: new Date(),
    },
    create: {
      retailer_id: retailerId,
      index_file_path: result.index_file_path,
      is_stale: false,
      last_synced_at: new Date(),
    },
  });
  return result;
}

/** Rebuild the index lazily if it's missing, stale, or flagged corrupted. */
async function ensureIndexFresh(retailerId: string): Promise<void> {
  const idx = await prisma.productVectorIndex.findUnique({
    where: { retailer_id: retailerId },
  });
  if (!idx || idx.is_stale || idx.is_corrupted) {
    await rebuildIndexForRetailer(retailerId);
  }
}

/** Tier 2 — semantic FAISS match. Returns the top {product_id, score} or null. */
async function tier2Match(retailerId: string, mention: string) {
  await ensureIndexFresh(retailerId);
  let res = await matchProductSemantic(retailerId, mention, 3);
  if (!res.exists) {
    // Index file went missing after the freshness check — rebuild once and retry.
    await rebuildIndexForRetailer(retailerId);
    res = await matchProductSemantic(retailerId, mention, 3);
  }
  return res.matches[0] ?? null;
}

// ---------------------------------------------------------------------------
// Product variants (Module 4) — deterministic variant resolution
// ---------------------------------------------------------------------------

type StoredAttribute = { name: string; values: string[] };

/** Reads a product's `variant_attributes` JSON back as a typed array. */
function parseVariantAttributes(json: unknown): StoredAttribute[] {
  if (!Array.isArray(json)) return [];
  return json
    .filter(
      (a): a is StoredAttribute =>
        typeof a === "object" &&
        a !== null &&
        typeof (a as StoredAttribute).name === "string" &&
        Array.isArray((a as StoredAttribute).values),
    )
    .map((a) => ({ name: a.name, values: a.values.map(String) }));
}

/** Flat list of all declared attribute values (for enriching the embed text). */
function attributeValueWords(json: unknown): string[] {
  return parseVariantAttributes(json).flatMap((a) => a.values);
}

// Clothing/shoe size synonyms so "medium" ↔ "M", "large" ↔ "L", etc. resolve.
const SIZE_ALIASES: Record<string, string[]> = {
  xs: ["xs", "extra small", "xsmall"],
  s: ["s", "small", "sm"],
  m: ["m", "medium", "med"],
  l: ["l", "large", "lg", "lrg"],
  xl: ["xl", "extra large", "xlarge"],
  xxl: ["xxl", "2xl", "double xl"],
  xxxl: ["xxxl", "3xl"],
};

/** All the surface forms a declared value can appear as in customer text. */
function expandAliases(value: string): string[] {
  const n = norm(value);
  for (const [key, forms] of Object.entries(SIZE_ALIASES)) {
    if (key === n || forms.includes(n)) return [...new Set([n, key, ...forms])];
  }
  return [n];
}

/** Does `value` appear in the customer's text (token-exact, with size aliases and
 *  a light fuzzy fallback for longer color words like "gren" → "green")? */
function valueMatchesText(value: string, tokens: Set<string>, fullText: string): boolean {
  for (const alias of expandAliases(value)) {
    if (alias.includes(" ")) {
      if (fullText.includes(alias)) return true;
    } else if (tokens.has(alias)) {
      return true;
    }
  }
  const n = norm(value);
  if (!n.includes(" ") && n.length >= 4) {
    for (const t of tokens) {
      if (t.length >= 4 && (fuzzyWordMatch(n, t) || fuzzyWordMatch(t, n))) return true;
    }
  }
  return false;
}

/** Scans free text against the declared axes, returning the value detected on
 *  each axis it can pin (longer/more-specific values win on an axis). */
function detectVariantValues(
  attributes: StoredAttribute[],
  text: string,
): Record<string, string> {
  const full = normalizeText(text);
  const tokens = new Set(full.split(" ").filter(Boolean));
  const out: Record<string, string> = {};
  for (const axis of attributes) {
    const bySpecificity = [...axis.values].sort((a, b) => b.length - a.length);
    for (const v of bySpecificity) {
      if (valueMatchesText(v, tokens, full)) {
        out[axis.name] = v;
        break;
      }
    }
  }
  return out;
}

/** True when a child's stored values satisfy every detected axis value. */
function childMatchesDetected(
  childValues: Record<string, unknown>,
  detected: Record<string, string>,
): boolean {
  for (const [axis, val] of Object.entries(detected)) {
    if (norm(String(childValues[axis] ?? "")) !== norm(val)) return false;
  }
  return true;
}

/**
 * Resolves a variant PARENT down to a concrete variant using the customer's text
 * (+ any NER-extracted attribute terms) against the declared axes. Deterministic
 * and quota-free — the attribute vocabulary is a finite retailer-declared set.
 *  - exactly one candidate → a normal "matched" MentionMatch on that child.
 *  - zero or many → "needs_variant" carrying what's still needed / available.
 * `priorValues` carries values already pinned on earlier turns (the pending flow).
 */
export async function resolveVariant(params: {
  retailerId: string;
  parentId: string;
  mention: string;
  quantity: number;
  unit?: string | null;
  text: string;
  attributeTerms?: string[];
  priorValues?: Record<string, string>;
}): Promise<MentionMatch> {
  const {
    retailerId,
    parentId,
    mention,
    quantity,
    unit = null,
    text,
    attributeTerms = [],
    priorValues = {},
  } = params;

  const parent = await prisma.product.findFirst({
    where: {
      product_id: parentId,
      retailer_id: retailerId,
      is_active: true,
      is_variant_parent: true,
    },
    select: { product_id: true, product_name: true, variant_attributes: true },
  });
  if (!parent) {
    return { mention, quantity, status: "none", tier: null, score: null, product: null };
  }

  const attributes = parseVariantAttributes(parent.variant_attributes);
  const children = await prisma.product.findMany({
    where: { parent_product_id: parentId, retailer_id: retailerId, is_active: true },
    select: variantAwareSelect,
  });

  const detected = {
    ...priorValues,
    ...detectVariantValues(attributes, `${text} ${attributeTerms.join(" ")}`),
  };
  const candidates = children.filter((c) =>
    childMatchesDetected((c.variant_values ?? {}) as Record<string, unknown>, detected),
  );

  if (candidates.length === 1) {
    const matched = toMatched(candidates[0]!);
    return withFulfillment(
      { mention, quantity, status: "matched", tier: 1, score: null, product: matched },
      matched,
      quantity,
      unit,
    );
  }

  // 0 or >1 — build the clarify context. Options come from the remaining
  // candidates (what's genuinely still available); when the detected combo
  // matches nothing, fall back to the full option space so we can list it.
  const pool = candidates.length > 0 ? candidates : children;
  const missingAxes = attributes.map((a) => a.name).filter((a) => !(a in detected));
  const axesToOffer = missingAxes.length > 0 ? missingAxes : attributes.map((a) => a.name);
  const options: Record<string, string[]> = {};
  for (const axis of axesToOffer) {
    const vals = new Set<string>();
    for (const c of pool) {
      const v = (c.variant_values as Record<string, unknown> | null)?.[axis];
      if (v != null && String(v) !== "") vals.add(String(v));
    }
    options[axis] = [...vals];
  }

  return {
    mention,
    quantity,
    status: "needs_variant",
    tier: null,
    score: null,
    product: null,
    variant_context: {
      parent_product_id: parent.product_id,
      parent_name: parent.product_name,
      detected_values: detected,
      missing_axes: axesToOffer,
      options,
      candidate_count: candidates.length,
    },
  };
}

/**
 * Two-tier match of one product mention: tier-1 keyword (accept immediately),
 * else tier-2 semantic with the 3-band cosine threshold
 * (accept / clarify / none). Always retailer-scoped — a tier-2 product_id is
 * re-verified as owned + active before being returned. When the resolved product
 * is a variant PARENT, the specific variant is picked by resolveVariant using the
 * mention text + any NER-supplied attribute terms (Module 4).
 */
export async function matchMention(
  retailerId: string,
  mention: string,
  quantity: number,
  unit?: string | null,
  attributeTerms?: string[],
): Promise<MentionMatch> {
  const t1 = await tier1Match(retailerId, mention);
  if (t1) {
    if (t1.is_variant_parent) {
      return resolveVariant({
        retailerId,
        parentId: t1.product_id,
        mention,
        quantity,
        unit,
        text: mention,
        attributeTerms,
      });
    }
    const product = toMatched(t1);
    return withFulfillment(
      { mention, quantity, status: "matched", tier: 1, score: null, product },
      product,
      quantity,
      unit ?? null,
    );
  }

  const top = await tier2Match(retailerId, mention);
  if (!top) {
    return { mention, quantity, status: "none", tier: 2, score: null, product: null };
  }

  const status: MatchStatus =
    top.score >= env.MATCH_ACCEPT_THRESHOLD
      ? "matched"
      : top.score >= env.MATCH_CLARIFY_THRESHOLD
        ? "clarify"
        : "none";

  if (status === "none") {
    return { mention, quantity, status, tier: 2, score: top.score, product: null };
  }

  const product = await prisma.product.findFirst({
    where: { product_id: top.product_id, retailer_id: retailerId, is_active: true },
    select: variantAwareSelect,
  });
  if (!product) {
    // Index drifted from the catalog (product deactivated/deleted) — treat as none.
    return { mention, quantity, status: "none", tier: 2, score: top.score, product: null };
  }

  if (product.is_variant_parent && status === "matched") {
    return resolveVariant({
      retailerId,
      parentId: product.product_id,
      mention,
      quantity,
      unit,
      text: mention,
      attributeTerms,
    });
  }

  const matched = toMatched(product);
  // A "clarify" match is only a suggestion ("did you mean X?") — don't commit to a
  // unit/quantity reconciliation until the customer confirms the product.
  if (status === "clarify") {
    return { mention, quantity, status, tier: 2, score: top.score, product: matched };
  }
  return withFulfillment(
    { mention, quantity, status, tier: 2, score: top.score, product: matched },
    matched,
    quantity,
    unit ?? null,
  );
}
