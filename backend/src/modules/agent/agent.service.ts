import {
  AgentSessionStatus,
  DraftStatus,
  type MessagePlatform,
  MessageSource,
  OrderStatus,
  SenderType,
} from "../../../generated/prisma/enums.ts";
import { env } from "../../config/env.ts";
import { prisma } from "../../lib/prisma.ts";
import { notifyOrderCancelled } from "../notification/notification.service.ts";
import { findMatchingEntry } from "../knowledge/knowledge.service.ts";
import {
  type BundleOffer,
  findBundleOfferForProducts,
  getActiveOffersForReply,
  getBundleOfferById,
} from "../bundle/offers.service.ts";
import { ensureKeywordsBackfilled } from "../product/keyword.service.ts";
import { effectivePrice, isDiscountLive } from "../product/pricing.ts";
import {
  extractOrderFromImage,
  extractOrderIntent,
  generateReply,
} from "./agent.aiClient.ts";
import { fetchInboundImage } from "./agent.media.ts";
import {
  type MatchedProduct,
  type MentionMatch,
  type VariantContext,
  matchMention,
  resolveVariant,
} from "./matching.service.ts";
import {
  addBundleToExistingDraft,
  addMatchesToExistingDraft,
  addProductToExistingDraft,
  cancelConfirmedOrder,
  composeConfirmationText,
  createDraftForMatches,
  finalizeDraft,
  findPendingDraft,
  orderRef,
  removeLinesFromDraft,
  setDraftStatus,
  supersedeAndRedraftAvailable,
} from "./order.service.ts";
import { getRetailerTimings } from "./timings.ts";
import { sendDocumentToCustomer, sendReplyToCustomer } from "./agent.outbound.ts";
import {
  assembleCatalog,
  buildCatalogDocument,
  formatCatalogText,
  isCatalogRequest,
} from "./catalog.service.ts";
import { normalizeText } from "../knowledge/knowledge.matching.ts";
import {
  amountLabel,
  displayProductName,
  enrichUnitsFromText,
  normalizeUnit,
  packLabel,
} from "./units.ts";

/**
 * Resolve the customer for (retailer, identifier, platform), creating them on
 * first contact. Relies on the @@unique([retailer_id, platform_identifier,
 * platform]) constraint so concurrent first-contact messages can't create
 * duplicates. display_name falls back to the identifier when unknown (inbound
 * webhooks often carry no profile name).
 */
async function resolveOrCreateCustomer(
  retailerId: string,
  platformIdentifier: string,
  platform: MessagePlatform,
  displayName?: string,
) {
  return prisma.customer.upsert({
    where: {
      retailer_id_platform_identifier_platform: {
        retailer_id: retailerId,
        platform_identifier: platformIdentifier,
        platform,
      },
    },
    // Empty update still bumps last_contact_at (@updatedAt) so "last seen" tracks.
    update: {},
    create: {
      retailer_id: retailerId,
      platform_identifier: platformIdentifier,
      platform,
      display_name: displayName ?? platformIdentifier,
    },
  });
}

/**
 * Build the static business-context system prompt injected into a new session
 * (Module 2). Uses the retailer's profile when present.
 */
// Appended to the conversational context when the customer has already been
// greeted this window, so the LLM (which greets warmly by default) doesn't open
// with another "Hello / Welcome to <shop>" — it just answers the message. The
// greeted-once rule can't be enforced on free-form LLM text any other way.
const NO_REGREET_INSTRUCTION =
  " The customer has ALREADY been greeted earlier in this conversation. Do NOT " +
  "greet them, say hello/hi/salam, or welcome them again — reply directly and " +
  "concisely to their message.";

// The conversational LLM must NEVER claim an order was placed/confirmed — a
// separate deterministic pipeline (draft → YES → finalize) owns that. Without this,
// the model happily replied "Order confirmed! We are getting it ready" to "ok do
// it" when no order existed, lying to the customer. Order placement/confirmation
// only ever comes from the order pipeline's own messages, never from this path.
const NO_FAKE_ORDER_INSTRUCTION =
  " IMPORTANT: You cannot place, confirm, finalize, or cancel orders yourself — a " +
  "separate ordering system does that. NEVER tell the customer an order is " +
  "confirmed, placed, received, being prepared, packed, or on its way, and never " +
  "make up an order summary or total. If the customer wants to order, ask them to " +
  "state the item name and quantity so the ordering system can handle it.";

async function buildContextPrompt(
  retailerId: string,
  alreadyGreeted = false,
): Promise<string> {
  const suffix =
    (alreadyGreeted ? NO_REGREET_INSTRUCTION : "") + NO_FAKE_ORDER_INSTRUCTION;
  const profile = await prisma.retailerProfile.findUnique({
    where: { retailer_id: retailerId },
  });
  if (!profile) {
    return (
      "You are the AI ordering assistant for a retail shop in Pakistan." + suffix
    );
  }
  return (
    `You are the AI ordering assistant for ${profile.business_name}, ` +
    `a ${profile.business_type} in ${profile.city}. ` +
    `Operating hours: ${profile.operating_hours}. ` +
    `Contact: ${profile.phone_number}.` +
    suffix
  );
}

/**
 * Deterministic shop-info responder (Module 2 context). Answers "shop hours /
 * where are you / contact" questions straight from THIS retailer's profile —
 * exact, per-tenant, and quota-free — so the customer always gets the real
 * details instead of an LLM guess or a static KB line. Returns null when the
 * message isn't a shop-info question (or the profile lacks the asked-for field),
 * so the normal KB→intent→LLM flow still runs. Keywords cover English + common
 * Roman-Urdu phrasings; kept specific so they don't hijack order messages.
 */
export async function answerShopInfo(
  retailerId: string,
  text: string,
): Promise<string | null> {
  const low = ` ${text.toLowerCase()} `;
  const has = (ws: string[]) => ws.some((w) => low.includes(w));

  const asksHours = has([
    "hour", "open", "close", "timing", "khula", "khuli", "khol",
    "band ho", "kab tak", "kab tk", "kitne baje", "baje tak", "kya time",
    "what time",
  ]);
  const asksLocation = has([
    "where are you", "where is", "location", "address", "located",
    "kahan ho", "kaha ho", "kahan hai", "kahan par", "aap kahan", "pata kya",
  ]);
  const asksContact = has([
    "phone number", "contact number", "your number", "how to contact",
    "contact you", "call you", "rabta",
  ]);
  if (!asksHours && !asksLocation && !asksContact) return null;

  const profile = await prisma.retailerProfile.findUnique({
    where: { retailer_id: retailerId },
  });
  if (!profile) return null;

  const parts: string[] = [];
  if (asksHours && profile.operating_hours?.trim()) {
    parts.push(`We're open ${profile.operating_hours}.`);
  }
  if (asksLocation && profile.city?.trim()) {
    parts.push(`We're located in ${profile.city}.`);
  }
  if (asksContact && profile.phone_number?.trim()) {
    parts.push(`You can reach us at ${profile.phone_number}.`);
  }
  // Asked, but we don't have that field on file → let the normal flow handle it.
  return parts.length ? parts.join(" ") : null;
}

/**
 * Resume the customer-retailer pair's ACTIVE, non-expired session, or open a new
 * one. Enforces the single-active-session rule in app logic (MySQL has no
 * partial unique index): any stale ACTIVE rows for the pair are flipped to
 * EXPIRED before a fresh session is created.
 */
async function resolveOrCreateSession(
  retailerId: string,
  customerId: string,
  sessionTtlMs: number,
): Promise<{ sessionId: string; resumed: boolean; greetedAt: Date | null }> {
  const now = new Date();

  const active = await prisma.agentSession.findFirst({
    where: {
      retailer_id: retailerId,
      customer_id: customerId,
      session_status: AgentSessionStatus.ACTIVE,
      expires_at: { gt: now },
      // A retailer soft-deleted this chat — don't resume it; start a fresh one.
      is_deleted: false,
    },
    orderBy: { last_activity_at: "desc" },
  });
  if (active) {
    return {
      sessionId: active.session_id,
      resumed: true,
      greetedAt: active.greeted_at,
    };
  }

  // Lazily expire any stale ACTIVE session(s) for this pair.
  await prisma.agentSession.updateMany({
    where: {
      retailer_id: retailerId,
      customer_id: customerId,
      session_status: AgentSessionStatus.ACTIVE,
    },
    data: { session_status: AgentSessionStatus.EXPIRED, completed_at: now },
  });

  const created = await prisma.agentSession.create({
    data: {
      retailer_id: retailerId,
      customer_id: customerId,
      session_status: AgentSessionStatus.ACTIVE,
      context_prompt: await buildContextPrompt(retailerId),
      started_at: now,
      last_activity_at: now,
      expires_at: new Date(now.getTime() + sessionTtlMs),
    },
  });
  // A brand-new session (new window) has never been greeted yet.
  return { sessionId: created.session_id, resumed: false, greetedAt: null };
}

async function logMessage(
  sessionId: string,
  retailerId: string,
  senderType: SenderType,
  content: string,
  source?: MessageSource,
): Promise<string> {
  const log = await prisma.conversationLog.create({
    data: {
      session_id: sessionId,
      retailer_id: retailerId,
      sender_type: senderType,
      message_content: content,
      source: source ?? null,
    },
    select: { log_id: true },
  });
  return log.log_id;
}

/** Compact per-item summary stored in AgentSession.session_context (for Phase D). */
function toContextItem(mm: MentionMatch) {
  return {
    mention: mm.mention,
    quantity: mm.quantity,
    status: mm.status,
    tier: mm.tier,
    score: mm.score,
    product_id: mm.product?.product_id ?? null,
    product_name: mm.product?.product_name ?? null,
    unit_price: mm.product?.price ?? null,
    in_stock: mm.product ? mm.product.stock_quantity >= mm.quantity : null,
    stock_quantity: mm.product?.stock_quantity ?? null,
  };
}

/** Slide the session's inactivity window forward after a turn (by the retailer's
 *  configured session expiry). */
async function touchSession(
  sessionId: string,
  now: Date,
  sessionTtlMs: number,
): Promise<void> {
  await prisma.agentSession.update({
    where: { session_id: sessionId },
    data: {
      last_activity_at: now,
      expires_at: new Date(now.getTime() + sessionTtlMs),
    },
  });
}

async function closeSession(
  sessionId: string,
  status: AgentSessionStatus,
): Promise<void> {
  await prisma.agentSession.update({
    where: { session_id: sessionId },
    data: { session_status: status, completed_at: new Date() },
  });
}

/** One extracted order line. `attribute_terms` (Module 4) carries descriptive
 *  modifiers the NER pulled out ("blue", "medium") for variant resolution — a
 *  bonus signal; variant matching also scans the mention text deterministically. */
export interface AgentItem {
  product_mention: string;
  quantity: number;
  unit?: string | null;
  attribute_terms?: string[];
}

async function matchAll(
  retailerId: string,
  items: AgentItem[],
): Promise<MentionMatch[]> {
  const out: MentionMatch[] = [];
  for (const it of items) {
    out.push(
      await matchMention(
        retailerId,
        it.product_mention,
        it.quantity,
        it.unit ?? null,
        it.attribute_terms,
      ),
    );
  }
  return out;
}

/** The product most recently referenced in the session's working memory — the
 *  matched product from the last order/availability turn's stored items. Used to
 *  resolve a follow-up like "ok do 1 pack" against the product just discussed. */
interface RememberedProduct {
  product_id: string;
  product_name: string;
}
export function lastReferencedProduct(sessionContext: unknown): RememberedProduct | null {
  const ctx = sessionContext as {
    items?: { product_id?: string | null; product_name?: string | null }[];
  } | null;
  const items = ctx?.items;
  if (!Array.isArray(items)) return null;
  for (let i = items.length - 1; i >= 0; i--) {
    const it = items[i];
    if (it?.product_id && it?.product_name) {
      return { product_id: it.product_id, product_name: it.product_name };
    }
  }
  return null;
}

// Words that name a container/quantity but NO product. A message like "ok do 1
// pack" (right after discussing Atta) extracts product_mention="pack", which
// resolves to nothing ("we don't stock 'pack'"). When every token of a mention is
// one of these (or a bare number), it's a follow-up referring to the product just
// discussed — we rebind it to the remembered product instead of matching literally.
const CONTAINER_WORDS = new Set([
  "pack", "packs", "packet", "packets", "bag", "bags", "box", "boxes",
  "unit", "units", "piece", "pieces", "pc", "pcs", "item", "items",
  "one", "1", "it", "that", "them", "these", "those", "same", "the",
]);
function isBareContainerMention(mention: string): boolean {
  const tokens = normalizeText(mention).split(" ").filter(Boolean);
  if (tokens.length === 0) return false;
  return tokens.every((t) => CONTAINER_WORDS.has(t) || /^\d+(\.\d+)?$/.test(t));
}

/**
 * Bind follow-up references to the last-discussed product (issue: "ok do 1 pack"
 * after "…4kg of atta"). Any extracted item whose mention is a bare
 * container/quantity word — no product named — is rebound to the remembered
 * product's name so the matcher resolves it correctly. Only such items are
 * touched; a real mention ("1 pack of sugar" → mention "sugar") is left as-is, so
 * this never hijacks a genuine order. No-op when there's no remembered product.
 */
export function bindFollowUpReferences<
  T extends { product_mention: string; quantity: number; unit?: string | null },
>(items: T[], remembered: RememberedProduct | null): T[] {
  if (!remembered) return items;
  return items.map((it) =>
    isBareContainerMention(it.product_mention)
      ? { ...it, product_mention: remembered.product_name }
      : it,
  );
}

// A bare yes/affirmative that names NO product (EN + Roman Urdu). Used to accept a
// product the previous turn OFFERED without drafting — e.g. after "we have 5kg
// packs", the customer replies "ok do it" / "haan" / "theek hai kar do". Kept tight
// (whole-message match, or a short all-affirmation/filler phrase) so it never fires
// on a real sentence like "yes list it" or "do you have rice".
const AFFIRM_WORDS = new Set([
  "yes", "yeah", "yep", "yup", "ok", "okay", "okey", "okk", "sure", "fine", "alright",
  "haan", "han", "ji", "g", "theek", "thik", "thk", "kardo", "karo", "kardein", "krdo",
  "dedo", "dedein", "chalega", "do", "it", "that", "please", "kar", "kr", "de", "dein",
  "hn", "acha", "achha", "sahi", "bilkul", "done", "confirm", "ye", "yeh", "wahi",
  // Roman-Urdu particles that ride along with an affirmation ("theek hai", "haan ji").
  "hai", "hain", "h", "he", "hy", "ho",
  "ثیک", "ٹھیک", "ہاں", "کردو",
]);
export function isBareAffirmation(text: string): boolean {
  const t = normalizeText(text);
  if (!t) return false;
  const tokens = t.split(" ").filter(Boolean);
  // Only short utterances can be a bare affirmation; a longer sentence carries real
  // content and must go through normal intent handling.
  if (tokens.length === 0 || tokens.length > 4) return false;
  return tokens.every((w) => AFFIRM_WORDS.has(w));
}

// Number words → value (EN + unambiguous Roman-Urdu). "do" (Urdu 2) is deliberately
// omitted — it collides with English "do" (as in "do it") — so a bare "do" reads as
// an affirmation (qty 1), not 2. Customers answering "how many packs?" overwhelmingly
// type a digit anyway; the words are a convenience.
const NUMBER_WORDS: Record<string, number> = {
  one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10,
  ek: 1, teen: 3, char: 4, panch: 5, paanch: 5, chhe: 6, che: 6, chay: 6,
  saat: 7, aath: 8, ath: 8, nau: 9, das: 10, dozen: 12,
};
// Language that means "add this to my order" (EN + Roman-Urdu) — "aur/or …bhi",
// "and", "also", "plus", "add", "with". Used to decide that a product named while a
// draft is pending should MERGE into it (and, for a product already on the draft,
// bump vs. set the quantity). Matched as padded whole words so "or" doesn't hit
// inside another word.
export function hasAdditiveMarker(text: string): boolean {
  const t = ` ${normalizeText(text)} `;
  return [
    " and ", " also ", " too ", " plus ", " add ", " added ", " with ",
    " aur ", " or ", " bhi ", " b ", " sath ", " saath ", " more ", " extra ",
  ].some((m) => t.includes(m));
}
// Language that means "take this item OUT of my order" (EN + Roman-Urdu). Distinct
// from CANCEL (whole order) — this removes a single line. "cancel" is deliberately
// NOT here (a bare "cancel" must still cancel the whole order); "cancel <product>"
// is handled as a partial removal inside the CANCEL branch.
export function hasRemovalMarker(text: string): boolean {
  const t = ` ${normalizeText(text)} `;
  return [
    " remove ", " removed ", " delete ", " drop ", " without ", " minus ",
    " take out ", " hata ", " hatao ", " hatado ", " nikaal ", " nikal ",
    " nikaalo ", " nikalo ",
  ].some((m) => t.includes(m));
}

// Language that means "make the order be THIS instead" — a full replace, not a
// merge. Kept narrow/high-signal so a normal add-on isn't mistaken for a replace.
// Deliberately EXCLUDES removal words ("hata do", "nikaal do", "forget the sugar"):
// those mean "take one line OUT", which a re-draft-from-stated-items would get
// backwards (it would keep only the named item). Removal isn't supported yet, so
// such a message falls into the non-destructive merge path instead (order is left
// intact; the customer can CANCEL to start over) — see the caveat in CLAUDE.md.
export function hasReplacementMarker(text: string): boolean {
  const t = ` ${normalizeText(text)} `;
  return [
    " instead ", " replace ", " only ", " sirf ", " start over ", " scratch ",
  ].some((m) => t.includes(m));
}

// A POST-ORDER cancellation request on a RESOLVED session (no pending draft) — the
// customer wants to cancel an order they ALREADY confirmed. Distinct from the
// pending-draft CANCEL handled in handlePendingDraftReply. Deterministic, EN +
// Roman-Urdu. Because there's no pending draft on this path, an explicit "cancel"
// almost always refers to the last confirmed order; kept to explicit cancel words
// (+ "order wapas") so it never hijacks unrelated chatter.
const CANCEL_WORDS = new Set([
  "cancel", "cancle", "cancelled", "canceled", "cancelation", "cancellation",
  "mansookh", "mnsookh",
]);
export function isOrderCancellationRequest(text: string): boolean {
  const t = normalizeText(text);
  if (!t) return false;
  const tokens = t.split(" ").filter(Boolean);
  if (tokens.some((w) => CANCEL_WORDS.has(w))) return true;
  // Roman-Urdu "order wapas le lo / order wapis" — take the order back.
  const padded = ` ${t} `;
  const saysReturn =
    padded.includes(" wapas ") || padded.includes(" wapis ") || padded.includes(" wapes ");
  const aboutOrder =
    tokens.includes("order") ||
    padded.includes(" le lo ") ||
    padded.includes(" lelo ") ||
    padded.includes(" kardo ");
  return saysReturn && aboutOrder;
}

/** Extract a leading order quantity from a short reply ("2", "2 packs", "give me 3",
 *  "teen"). Digits win; else the first recognised number word. null when none. */
export function parseLeadingQuantity(text: string): number | null {
  const t = normalizeText(text);
  const d = t.match(/\b(\d{1,3})\b/);
  if (d) {
    const n = parseInt(d[1], 10);
    if (n >= 1) return n;
  }
  for (const tok of t.split(" ")) {
    if (NUMBER_WORDS[tok] !== undefined) return NUMBER_WORDS[tok];
  }
  return null;
}

/**
 * The per-turn result each handler produces; processMessageEvent applies the
 * common tail (log intent, persist session_context, log+send outbound, slide the
 * session window unless closed, mark processed).
 */
interface TurnResult {
  replyText: string;
  source: MessageSource;
  intentLabel: string | null;
  matchedProductIds: string[];
  sessionContext?: object;
  sessionClosed: boolean; // session moved to a terminal status this turn
  draftAction?: string;
  orderId?: string;
  draftId?: string;
  // Set when this turn sent the session's one-and-only greeting (Module 5): the
  // tail stamps AgentSession.greeted_at so later turns in the same 30-min window
  // skip the greeting and answer content directly.
  markGreeted?: boolean;
  // Module 5 "share catalog" — a document attachment (PDF) to send after the text
  // reply (via sendDocumentToCustomer). Only set on the large-catalog path.
  document?: { url: string; filename: string };
}

/** Match an ORDER's items and build a draft (shared by new orders + MODIFY re-draft).
 *  `offerBundle` (only true for a brand-new order) enables the Touchpoint-2 "this is
 *  also in our combo" bundle offer on the just-drafted products. */
interface DraftTurnResult {
  replyText: string;
  matchedProductIds: string[];
  sessionContext: object;
  draftId?: string;
}

async function buildOrderDraftTurn(
  retailerId: string,
  customerId: string,
  sessionId: string,
  items: AgentItem[],
  offerBundle = false,
): Promise<DraftTurnResult> {
  const matches = await matchAll(retailerId, items);

  // Product variants (Module 4): a line that resolved to a variant PARENT but not
  // a specific variant → ask which one and stash pending_variant_selection instead
  // of drafting. Any other (fully-resolved) items are carried so they're drafted
  // together once the customer picks the variant. Handles the first such line;
  // ordering a variant alongside other items in one message is uncommon at SME
  // scale, and this keeps the interaction focused rather than dropping anything.
  const needIdx = matches.findIndex((m) => m.status === "needs_variant");
  if (needIdx >= 0) {
    const nm = matches[needIdx]!;
    const orig = items[needIdx]!;
    const carry = items.filter((_, i) => i !== needIdx);
    return buildVariantClarifyResult(nm, orig.quantity, orig.unit ?? null, carry);
  }

  return finalizeDraftTurn(retailerId, customerId, sessionId, matches, offerBundle);
}

/** Shared post-match draft build (used by the text/image order path and the
 *  variant-resolution path once a variant is pinned). */
async function finalizeDraftTurn(
  retailerId: string,
  customerId: string,
  sessionId: string,
  matches: MentionMatch[],
  offerBundle = false,
): Promise<DraftTurnResult> {
  const build = await createDraftForMatches({
    retailerId,
    customerId,
    sessionId,
    matches,
  });
  const matchedProductIds = matches
    .map((m) => m.product?.product_id)
    .filter((id): id is string => Boolean(id));

  // Carry any co-purchase upsell offered this turn so an affirmative next reply
  // ("add <name>") can add it to the draft (Module 8).
  const upsell = build.upsell ? { pending_upsell: build.upsell } : {};

  if (build.draftId) {
    // Touchpoint 2 — offer a bundle when a JUST-DRAFTED (in-stock) product is also a
    // member of an active combo, UNLESS a co-purchase upsell already took this turn
    // (one clear CTA per reply). Deterministic, read-only, no Gemini.
    let replyText = build.dispatchText;
    const bundleCtx: { pending_bundle_offer?: { bundle_id: string; bundle_name: string } } = {};
    if (offerBundle && !build.upsell) {
      const draftedIds = matches
        .filter(
          (m) =>
            m.status === "matched" &&
            m.product != null &&
            !m.unit_issue &&
            m.quantity >= 1 &&
            m.product.stock_quantity >= m.quantity,
        )
        .map((m) => m.product!.product_id);
      const offer = await findBundleOfferForProducts(retailerId, draftedIds);
      if (offer) {
        replyText += `\n\n${composeBundleOfferText(offer)}`;
        bundleCtx.pending_bundle_offer = {
          bundle_id: offer.bundle_id,
          bundle_name: offer.bundle_name,
        };
      }
    }
    return {
      replyText,
      matchedProductIds,
      draftId: build.draftId,
      sessionContext: {
        last_intent: "ORDER_DRAFT",
        draft_id: build.draftId,
        items: matches.map(toContextItem),
        ...upsell,
        ...bundleCtx,
      },
    };
  }
  // Nothing in stock to draft — surface the problems (no draft created).
  return {
    replyText: build.dispatchText,
    matchedProductIds,
    sessionContext: {
      last_intent: "ORDER_NO_STOCK",
      items: matches.map(toContextItem),
      ...upsell,
    },
  };
}

/** The values pinned so far, rendered "Blue / M" for a reply lead-in. */
function detectedSummary(vc: VariantContext): string {
  return Object.values(vc.detected_values).join(" / ");
}

/** Composes the customer-facing "which variant?" question from a needs_variant
 *  context — handles the underspecified case (list the missing axis options) and
 *  the unavailable-combination case (say so, then list what's available). */
function composeVariantClarify(vc: VariantContext): string {
  const summary = detectedSummary(vc);
  if (vc.candidate_count === 0) {
    const opts = vc.missing_axes
      .filter((a) => (vc.options[a]?.length ?? 0) > 0)
      .map((a) => `• ${a}: ${vc.options[a]!.join(", ")}`)
      .join("\n");
    return (
      `Sorry, we don't have ${vc.parent_name}${summary ? ` in ${summary}` : ""}. ` +
      `Here's what we do have:\n${opts}\nWhich would you like?`
    );
  }
  const lead = summary
    ? `Great — ${summary} ${vc.parent_name}.`
    : `Sure! Our ${vc.parent_name} comes in a few options.`;
  const askAxes = vc.missing_axes.filter((a) => (vc.options[a]?.length ?? 0) > 0);
  if (askAxes.length === 1) {
    const a = askAxes[0]!;
    return `${lead} Which ${a.toLowerCase()}? Available: ${vc.options[a]!.join(", ")}.`;
  }
  const opts = askAxes.map((a) => `• ${a}: ${vc.options[a]!.join(", ")}`).join("\n");
  return `${lead} Which would you like?\n${opts}`;
}

/** Builds the "ask which variant" turn: the clarify reply + a stashed
 *  pending_variant_selection so the next message resumes resolution. On an
 *  unavailable combination the detected values are reset so the customer isn't
 *  locked into the dead-end combo. `carry` holds any other items in the same
 *  message, to be drafted together once the variant is pinned. */
function buildVariantClarifyResult(
  m: MentionMatch,
  quantity: number,
  unit: string | null,
  carry: AgentItem[],
): DraftTurnResult {
  const vc = m.variant_context!;
  const stashDetected = vc.candidate_count > 0 ? vc.detected_values : {};
  return {
    replyText: composeVariantClarify(vc),
    matchedProductIds: [],
    sessionContext: {
      last_intent: "AWAITING_VARIANT",
      pending_variant_selection: {
        parent_product_id: vc.parent_product_id,
        parent_name: vc.parent_name,
        quantity,
        unit,
        detected_values: stashDetected,
        carry_items: carry,
      },
    },
  };
}

/** One line reporting a product's live availability (stock-inquiry feature). */
function stockInquiryLine(mm: MentionMatch): string {
  // Variant parent on the availability path — don't draft/ask a pending question;
  // just point out the options so they can ask about a specific one (Module 4).
  if (mm.status === "needs_variant" && mm.variant_context) {
    const vc = mm.variant_context;
    const axes = vc.missing_axes
      .filter((a) => (vc.options[a]?.length ?? 0) > 0)
      .map((a) => `${a.toLowerCase()} (${vc.options[a]!.join(", ")})`)
      .join(" and ");
    return (
      `🔎 ${vc.parent_name} comes in different ${axes || "options"} — ` +
      `tell me which and I'll check its stock.`
    );
  }
  if (mm.status === "matched" && mm.product) {
    const s = mm.product.stock_quantity;
    const p = mm.product;
    const name = displayProductName(p.product_name, p.unit, p.pack_size);
    // Unit-aware availability: they asked for an amount we can't sell in that unit
    // (e.g. "2kg" of a 5kg-pack product) → say what pack IS available + its stock.
    if (mm.unit_issue) {
      const pack = packLabel(p.unit, p.pack_size);
      const stockNote = s > 0 ? `${s} in stock at Rs. ${p.price} each` : "currently out of stock";
      if (mm.unit_issue === "incompatible_unit") {
        return `🔎 ${name} isn't sold by ${mm.requested_unit} — it comes in ${pack} packs (${stockNote}).`;
      }
      const req = amountLabel(mm.requested_amount ?? mm.quantity, mm.requested_unit);
      return `🔎 We don't have ${req} packs of ${name}, but we do have ${pack} packs (${stockNote}).`;
    }
    // A live applied discount → show "was X now Y" (p.price is already effective).
    const disc =
      p.discount_percent != null
        ? ` 🏷️ ${p.discount_percent}% OFF (was Rs. ${p.original_price})`
        : "";
    if (s <= 0) {
      return `❌ ${name} — currently out of stock.`;
    }
    if (mm.quantity > 1 && s < mm.quantity) {
      return `⚠️ ${name} — only ${s} in stock (you asked about ${mm.quantity}), Rs. ${p.price} each.${disc}`;
    }
    return `✅ ${name} — in stock (${s} available) at Rs. ${p.price}.${disc}`;
  }
  if (mm.status === "clarify" && mm.product) {
    return `❓ Did you mean ${mm.product.product_name}? Let me know and I'll check its stock.`;
  }
  return `🔎 Sorry, we don't carry "${mm.mention}".`;
}

/**
 * AVAILABILITY intent → answer a "is X in stock / do you have X / X ka price?"
 * question by running the SAME two-tier product matcher the order path uses and
 * reporting live stock + price — WITHOUT creating a DraftOrder (the customer is
 * asking, not ordering). Deterministic reply from catalog data (no extra Gemini
 * call), mirroring the order path's live-data replies.
 */
export async function buildStockInquiryTurn(
  retailerId: string,
  items: AgentItem[],
): Promise<TurnResult> {
  const matches = await matchAll(retailerId, items);
  const matchedProductIds = matches
    .map((m) => m.product?.product_id)
    .filter((id): id is string => Boolean(id));
  return {
    replyText: matches.map(stockInquiryLine).join("\n"),
    source: MessageSource.AI_AGENT,
    intentLabel: "AVAILABILITY",
    matchedProductIds,
    sessionClosed: false,
    sessionContext: {
      last_intent: "AVAILABILITY",
      items: matches.map(toContextItem),
    },
  };
}

/** Templated bundle-offer line appended to a fresh draft (Touchpoint 2). Names the
 *  combo + its saving and gives the explicit "add the bundle" CTA; deterministic. */
function composeBundleOfferText(offer: BundleOffer): string {
  const members = offer.members.map((m) => m.product_name).join(", ");
  return (
    `💡 That's also part of our "${offer.bundle_name}" deal — get ${members} together ` +
    `for Rs. ${offer.bundle_price} (save ${offer.saving_percent}%). Reply "add the bundle" ` +
    `to switch to the combo, or just YES to confirm your order as-is.`
  );
}

/**
 * Is this reply accepting a pending BUNDLE offer? Like the upsell, a bare "yes" is
 * NOT acceptance (it still means "confirm my current order") — acceptance requires
 * naming the bundle or a distinct "add the bundle / combo / deal" phrase (EN + Roman
 * Urdu). Deterministic, no Gemini.
 */
export function isBundleOfferAcceptance(
  text: string,
  offer: { bundle_name: string },
): boolean {
  const raw = text.toLowerCase();
  const t = normalizeText(text);
  if (!t) return false;
  // Explicitly naming the whole bundle always counts.
  const name = normalizeText(offer.bundle_name);
  if (name && t.includes(name)) return true;

  // Must be ABOUT the bundle at all — a bare "yes" (no bundle word) never accepts
  // (it stays = confirm the original order).
  const tokens = new Set(t.split(" ").filter(Boolean));
  const mentionsBundle =
    tokens.has("bundle") || tokens.has("bundel") || tokens.has("combo") ||
    tokens.has("kombo") || tokens.has("deal");
  if (!mentionsBundle) return false;

  // A QUESTION about the bundle ("do you have a combo?", "what's in the bundle?")
  // or an explicit REJECTION ("i don't want the bundle") is NOT acceptance.
  const isQuestion =
    raw.includes("?") ||
    /\b(do you|do u|does|what|whats|how|is there|are there|which|got any|have any|kya|kaisa|kaise|kitna|kitne)\b/.test(raw);
  const isRejection =
    /\b(don'?t|do not|not interested|no thanks|nahi|nhi|skip|without|hata)\b/.test(raw);
  if (isQuestion || isRejection) return false;

  // Otherwise: a purchase/add verb OR an affirmation, alongside the bundle word →
  // acceptance ("add the bundle", "i'll buy this bundle", "yes to the combo",
  // "bundle le lo", "combo chahiye").
  const ACCEPT_VERBS = new Set([
    "add", "take", "buy", "buying", "get", "want", "purchase", "order", "switch",
    "give", "lelo", "lena", "chahiye", "karo", "kardo", "kardein", "confirm",
  ]);
  const AFFIRM = new Set([
    "yes", "yeah", "yep", "ok", "okay", "okk", "sure", "haan", "han", "ji",
    "theek", "thik", "bilkul", "done", "chalega", "acha", "achha",
  ]);
  const hasAccept =
    [...tokens].some((w) => ACCEPT_VERBS.has(w)) || /\ble\s?lo\b/.test(t);
  const hasAffirm = [...tokens].some((w) => AFFIRM.has(w));
  return hasAccept || hasAffirm;
}

/**
 * Module 5 "share catalog" — build the catalog turn. Under the text threshold it's
 * a formatted text reply; above it, a one-per-retailer PDF is generated + attached
 * (best-effort — a PDF/upload failure falls back to the text catalog so the customer
 * still gets it). Deterministic, no Gemini.
 */
export async function buildCatalogTurn(retailerId: string): Promise<TurnResult> {
  const cat = await assembleCatalog(retailerId);
  const base = { source: MessageSource.AI_AGENT, intentLabel: "CATALOG", matchedProductIds: [], sessionClosed: false };
  if (cat.count === 0) {
    return { ...base, replyText: "Our catalog is being set up — please check back soon! 🙂" };
  }
  if (cat.count <= env.CATALOG_TEXT_MAX_ITEMS) {
    return { ...base, replyText: formatCatalogText(cat) };
  }
  try {
    const doc = await buildCatalogDocument(retailerId, cat);
    return {
      ...base,
      replyText:
        `📄 Here's our full catalog (${cat.count} items) — see the attached PDF. ` +
        `Reply with an item + quantity to order.`,
      document: { url: doc.url, filename: doc.filename },
    };
  } catch (err) {
    console.error("[CATALOG] PDF generation/upload failed — falling back to text:", err);
    return { ...base, replyText: formatCatalogText(cat) };
  }
}

/**
 * Is this reply accepting a pending co-purchase upsell? [Q3] A bare "yes" is NOT
 * (that stays = confirm the current draft) — acceptance requires naming the
 * suggested product or a distinct "add it" phrase (EN + Roman Urdu). Deterministic,
 * no Gemini.
 */
export function isUpsellAcceptance(
  text: string,
  upsell: { product_name: string },
): boolean {
  const t = text.toLowerCase();
  const name = upsell.product_name.toLowerCase().trim();
  if (name && t.includes(name)) return true;
  return /\b(add it|add that|add the|add one|add this|yes add|please add|haan add|add kar(o|do)?)\b/.test(
    t,
  );
}

/**
 * The customer accepted the upsell → add the partner product to the draft
 * (reusing DraftOrder logic; no new order type). Re-checks stock first. Setting a
 * fresh session_context here also clears pending_upsell.
 */
async function handleUpsellAcceptance(
  retailerId: string,
  customer: { customer_id: string },
  sessionId: string,
  upsell: { product_id: string; product_name: string },
  pendingDraft: Awaited<ReturnType<typeof findPendingDraft>>,
): Promise<TurnResult> {
  const base = { intentLabel: "UPSELL_ACCEPT", matchedProductIds: [] as string[] };
  const qty = 1;

  const product = await prisma.product.findFirst({
    where: { product_id: upsell.product_id, retailer_id: retailerId, is_active: true },
    select: {
      product_id: true,
      product_name: true,
      price: true,
      discount_percent: true,
      discounted_price: true,
      discount_expires_at: true,
      stock_quantity: true,
      unit: true,
      pack_size: true,
    },
  });
  if (!product || product.stock_quantity < qty) {
    return {
      ...base,
      replyText: `Sorry — ${upsell.product_name} just went out of stock too. Anything else?`,
      source: MessageSource.SYSTEM,
      sessionClosed: false,
      draftAction: "upsell_unavailable",
      sessionContext: { last_intent: "UPSELL_UNAVAILABLE" }, // clears pending_upsell
    };
  }

  const live = isDiscountLive(product);
  const matched: MatchedProduct = {
    product_id: product.product_id,
    product_name: product.product_name,
    price: effectivePrice(product).toString(),
    original_price: product.price.toString(),
    discount_percent: live && product.discount_percent != null ? Number(product.discount_percent) : null,
    stock_quantity: product.stock_quantity,
    unit: product.unit,
    pack_size: Number(product.pack_size),
  };

  if (pendingDraft) {
    const r = await addProductToExistingDraft(retailerId, pendingDraft, matched, qty);
    return {
      ...base,
      replyText: r.dispatchText,
      source: MessageSource.AI_AGENT,
      matchedProductIds: [product.product_id],
      sessionClosed: false,
      draftAction: "upsell_added",
      draftId: r.draftId,
      sessionContext: { last_intent: "ORDER_DRAFT", draft_id: r.draftId },
    };
  }

  // No draft existed (nothing-in-stock case) → create one with the partner.
  const match: MentionMatch = {
    mention: product.product_name,
    quantity: qty,
    status: "matched",
    tier: 1,
    score: null,
    product: matched,
  };
  const build = await createDraftForMatches({
    retailerId,
    customerId: customer.customer_id,
    sessionId,
    matches: [match],
  });
  return {
    ...base,
    replyText: build.dispatchText,
    source: MessageSource.AI_AGENT,
    matchedProductIds: build.draftId ? [product.product_id] : [],
    sessionClosed: false,
    draftAction: build.draftId ? "upsell_added" : "upsell_none",
    draftId: build.draftId ?? undefined,
    sessionContext: { last_intent: "ORDER_DRAFT", draft_id: build.draftId ?? null },
  };
}

/**
 * Touchpoint 2 — the customer accepted a pending BUNDLE offer → fold the combo into
 * the pending draft (reusing DraftOrder logic; no new order type). Re-reads the
 * bundle fresh (stock/price); all-or-nothing on stock. Setting a fresh
 * session_context here clears pending_bundle_offer (and any pending_upsell).
 */
async function handleBundleOfferAcceptance(
  retailerId: string,
  sessionId: string,
  offer: { bundle_id: string; bundle_name: string },
  pendingDraft: Awaited<ReturnType<typeof findPendingDraft>>,
): Promise<TurnResult> {
  void sessionId;
  const base = { intentLabel: "BUNDLE_ACCEPT", matchedProductIds: [] as string[] };
  const full = await getBundleOfferById(retailerId, offer.bundle_id);
  if (!full || !pendingDraft) {
    return {
      ...base,
      replyText:
        `Sorry, the ${offer.bundle_name} combo isn't available anymore. ` +
        `Your current order still stands — reply YES to confirm.`,
      source: MessageSource.SYSTEM,
      sessionClosed: false,
      draftAction: "bundle_unavailable",
      // Clear the stale offer from working memory.
      sessionContext: { last_intent: "ORDER_DRAFT", draft_id: pendingDraft?.draft_id ?? null },
    };
  }
  const r = await addBundleToExistingDraft(retailerId, pendingDraft, full);
  return {
    ...base,
    replyText: r.dispatchText,
    source: MessageSource.AI_AGENT,
    matchedProductIds: r.ok ? full.members.map((m) => m.product_id) : [],
    sessionClosed: false,
    draftAction: r.ok ? "bundle_added" : "bundle_unavailable",
    draftId: r.draftId,
    // Fresh context clears pending_bundle_offer (+ pending_upsell) regardless of ok.
    sessionContext: {
      last_intent: "ORDER_DRAFT",
      draft_id: r.draftId,
      items: full.members.map((m) => ({
        product_id: m.product_id,
        product_name: m.product_name,
      })),
    },
  };
}

/**
 * Which products CURRENTLY on the draft does this message name? Used to remove a
 * specific line ("remove sugar") or partially cancel ("cancel the atta"). Matches
 * the extracted NER items against the catalog and keeps those already on the draft;
 * when NER yielded nothing usable, falls back to scanning the draft's OWN line names
 * (size-stripped) against the message tokens. Returns the on-draft {id, name}s.
 */
async function namedDraftProducts(
  retailerId: string,
  draft: NonNullable<Awaited<ReturnType<typeof findPendingDraft>>>,
  items: { product_mention: string; quantity: number; unit?: string | null }[],
  rawText: string,
): Promise<{ product_id: string; product_name: string }[]> {
  const content = draft.draft_content as unknown as {
    items: { product_id: string; product_name: string; unit?: string; pack_size?: number }[];
  };
  const onDraft = new Map(content.items.map((l) => [l.product_id, l.product_name]));
  const found = new Map<string, string>();

  for (const it of items) {
    const m = await matchMention(retailerId, it.product_mention, it.quantity ?? 1, it.unit ?? null);
    if (m.product && onDraft.has(m.product.product_id)) {
      found.set(m.product.product_id, onDraft.get(m.product.product_id)!);
    }
  }
  if (found.size === 0) {
    const toks = new Set(
      normalizeText(rawText).split(" ").filter((w) => w.length >= 3),
    );
    for (const l of content.items) {
      const nameToks = normalizeText(displayProductName(l.product_name, l.unit, l.pack_size))
        .split(" ")
        .filter((w) => w.length >= 3);
      if (nameToks.some((nt) => toks.has(nt))) found.set(l.product_id, l.product_name);
    }
  }
  return [...found].map(([product_id, product_name]) => ({ product_id, product_name }));
}

/** Remove the named lines from the draft and produce the turn — cancelling +
 *  closing the session if that empties the order. Shared by the "remove X" and the
 *  partial-"cancel X" paths. */
async function buildRemovalTurn(
  retailerId: string,
  sessionId: string,
  draft: NonNullable<Awaited<ReturnType<typeof findPendingDraft>>>,
  targets: { product_id: string; product_name: string }[],
  base: { intentLabel: string | null; matchedProductIds: string[] },
): Promise<TurnResult> {
  const r = await removeLinesFromDraft(
    retailerId,
    draft,
    targets.map((t) => t.product_id),
  );
  if (r.emptied) {
    await closeSession(sessionId, AgentSessionStatus.COMPLETED);
    return {
      ...base,
      replyText:
        "That removes the last item, so I've cancelled the order. Message me to start a new one.",
      source: MessageSource.AI_AGENT,
      sessionClosed: true,
      draftAction: "removed_emptied",
    };
  }
  return {
    ...base,
    replyText: r.dispatchText,
    source: MessageSource.AI_AGENT,
    matchedProductIds: r.removedProductIds,
    sessionClosed: false,
    draftAction: "removed",
    draftId: r.draftId,
    sessionContext: {
      last_intent: "ORDER_DRAFT",
      draft_id: r.draftId,
      items: r.remaining.map((l) => ({
        product_id: l.product_id,
        product_name: l.product_name,
      })),
    },
  };
}

/**
 * A message arrived while a non-expired PENDING draft exists → classify the reply
 * (CONFIRM/REJECT/CANCEL/MODIFY/OTHER) and act. Cancellation intent stays
 * reachable every turn (FR-50).
 */
async function handlePendingDraftReply(
  retailerId: string,
  customer: { customer_id: string },
  sessionId: string,
  pendingDraft: Awaited<ReturnType<typeof findPendingDraft>>,
  rawContent: string,
  remembered: RememberedProduct | null,
): Promise<TurnResult> {
  if (!pendingDraft) throw new Error("handlePendingDraftReply called without a draft");

  let intent: Awaited<ReturnType<typeof extractOrderIntent>> | null = null;
  try {
    intent = await extractOrderIntent(rawContent, true);
  } catch (err) {
    console.error("[AGENT] draft-reply classification failed:", err);
  }
  // Deterministically recover units the NER may have dropped (e.g. "3kg").
  if (intent) enrichUnitsFromText(intent.items, rawContent);
  // Bind a bare follow-up ("make it 1 pack") to the product just discussed.
  if (intent) intent.items = bindFollowUpReferences(intent.items, remembered);
  const label = intent?.intent ?? "OTHER";
  const base = { intentLabel: label, matchedProductIds: [] as string[] };

  if (label === "CONFIRM") {
    const result = await finalizeDraft(retailerId, pendingDraft.draft_id);
    if (result.status === "finalized") {
      await closeSession(sessionId, AgentSessionStatus.COMPLETED);
      return {
        ...base,
        replyText: composeConfirmationText(
          result.content,
          orderRef(pendingDraft.draft_id),
        ),
        source: MessageSource.AI_AGENT,
        sessionClosed: true,
        draftAction: "confirmed",
        orderId: result.orderId,
      };
    }
    if (result.status === "restock_needed") {
      // Stock dropped since drafting — re-draft the still-available subset.
      const rd = await supersedeAndRedraftAvailable(retailerId, pendingDraft);
      if (rd.newDraftId) {
        return {
          ...base,
          replyText: rd.dispatchText,
          source: MessageSource.SYSTEM,
          sessionClosed: false,
          draftAction: "restock_redraft",
          draftId: rd.newDraftId,
          sessionContext: { last_intent: "ORDER_DRAFT", draft_id: rd.newDraftId },
        };
      }
      await closeSession(sessionId, AgentSessionStatus.COMPLETED);
      return {
        ...base,
        replyText: rd.dispatchText,
        source: MessageSource.SYSTEM,
        sessionClosed: true,
        draftAction: "restock_cancelled",
      };
    }
    // noop → already finalized (idempotent double-confirm) or draft gone.
    return {
      ...base,
      replyText: "That order was already processed. Message me to start a new one.",
      source: MessageSource.SYSTEM,
      sessionClosed: false,
      draftAction: "noop",
    };
  }

  // Line REMOVAL — "remove sugar" / "sugar hata do": take a specific product OUT of
  // the draft (distinct from CANCEL below, which drops the WHOLE order). Reuses the
  // same draft; emptying it cancels the order + closes the session. Checked before
  // CANCEL so a removal phrase isn't mistaken for a whole-order cancel.
  if (hasRemovalMarker(rawContent)) {
    const targets = await namedDraftProducts(
      retailerId,
      pendingDraft,
      intent?.items ?? [],
      rawContent,
    );
    if (targets.length > 0) {
      return await buildRemovalTurn(retailerId, sessionId, pendingDraft, targets, base);
    }
    // Removal intent, but the named item isn't on the order → say what IS on it
    // (never merge — "remove X" must not add X).
    const content = pendingDraft.draft_content as unknown as {
      items: { product_name: string }[];
    };
    const names = content.items.map((l) => l.product_name).join(", ");
    return {
      ...base,
      replyText:
        `I couldn't find that item on your order. It currently has: ${names}. ` +
        `Tell me which of these to remove, reply YES to confirm, or NO to cancel.`,
      source: MessageSource.AI_AGENT,
      sessionClosed: false,
      draftAction: "remove_not_found",
    };
  }

  if (label === "REJECT" || label === "CANCEL") {
    // "cancel the sugar" that names SOME (not all) draft lines → a partial cancel =
    // remove just those, keep the rest. A bare "cancel" (or one naming every line)
    // → cancel the whole order.
    const named = await namedDraftProducts(
      retailerId,
      pendingDraft,
      intent?.items ?? [],
      rawContent,
    );
    const content = pendingDraft.draft_content as unknown as {
      items: { product_id: string }[];
    };
    if (named.length > 0 && named.length < content.items.length) {
      return await buildRemovalTurn(retailerId, sessionId, pendingDraft, named, base);
    }
    await setDraftStatus(retailerId, pendingDraft.draft_id, DraftStatus.CANCELLED);
    // Clean reject reaches a resolved end → COMPLETED (ABANDONED is reserved for
    // drafts that simply lapse without any resolution — see the expiry path).
    await closeSession(sessionId, AgentSessionStatus.COMPLETED);
    return {
      ...base,
      replyText:
        "No problem — I've cancelled that order. Message me anytime to start a new one.",
      source: MessageSource.AI_AGENT,
      sessionClosed: true,
      draftAction: "cancelled",
    };
  }

  // A reply that NAMES product(s) while a draft is pending (classified MODIFY, or
  // any label carrying items — e.g. "aur 5kg atta bhi"). Context-aware policy:
  //  - Default = MERGE the items INTO the same draft (a customer naming more items
  //    is building up their order, like talking to a shopkeeper) — this fixed the
  //    bug where "aur atta bhi" spawned a SECOND draft instead of adding to the
  //    first. A product already on the draft is bumped when the phrasing is
  //    additive ("aur 1 sugar bhi") and set when it's a plain quantity change.
  //  - Only an explicit REPLACE ("instead", "only/sirf", "start over") supersedes
  //    the old draft and re-drafts from scratch.
  if ((intent?.items?.length ?? 0) > 0) {
    if (!hasReplacementMarker(rawContent)) {
      const matches = await matchAll(retailerId, intent!.items);
      const merged = await addMatchesToExistingDraft(
        retailerId,
        pendingDraft,
        matches,
        { existingQtyMode: hasAdditiveMarker(rawContent) ? "add" : "set" },
      );
      return {
        ...base,
        replyText: merged.dispatchText,
        source: MessageSource.AI_AGENT,
        matchedProductIds: merged.addedProductIds,
        sessionClosed: false,
        draftAction: merged.addedProductIds.length ? "added" : "add_none",
        draftId: merged.draftId,
        sessionContext: {
          last_intent: "ORDER_DRAFT",
          draft_id: merged.draftId,
          items: matches.map(toContextItem),
        },
      };
    }
    // Explicit replacement → supersede the old PENDING draft and re-draft fresh.
    await setDraftStatus(retailerId, pendingDraft.draft_id, DraftStatus.CANCELLED);
    const t = await buildOrderDraftTurn(
      retailerId,
      customer.customer_id,
      sessionId,
      intent!.items,
    );
    return {
      ...base,
      replyText: t.replyText,
      source: MessageSource.AI_AGENT,
      matchedProductIds: t.matchedProductIds,
      sessionContext: t.sessionContext,
      sessionClosed: false,
      draftAction: t.draftId ? "modified" : "modify_none",
      draftId: t.draftId,
    };
  }

  // OTHER / unclassified, or a MODIFY that named no product ("add this too",
  // "change it") — KEEP the draft PENDING (never silently cancel it) and nudge for
  // specifics. (Previously a no-product MODIFY cancelled the draft and asked the
  // customer to restate the whole order, which was confusing and lost the draft.)
  return {
    ...base,
    replyText:
      "You have an order awaiting confirmation. Reply YES to confirm, NO to cancel, " +
      "or tell me the item and quantity to add or change (e.g. '2 kg sugar').",
    source: MessageSource.AI_AGENT,
    sessionClosed: false,
    draftAction: "reprompt",
  };
}

// KB actions whose canned agent_response is only a "Let me check…" PLACEHOLDER
// promising a live data lookup — price/stock inquiries. These must NOT terminally
// short-circuit (that leaves the customer with "one moment" and no follow-up):
// instead we fall through to intent extraction + the AVAILABILITY/product-matching
// path, which replies with the real price/stock. Compared case-insensitively.
const KB_LIVE_LOOKUP_ACTIONS = new Set(["price_inquiry", "stock_inquiry"]);

/**
 * Route a classified intent (+ its extracted items) through the shared
 * NER → match-product → stock → draft-order pipeline. Returns a turn for an ORDER
 * (builds + dispatches a DraftOrder) or AVAILABILITY (live stock reply), or `null`
 * for anything else so the caller can apply its own fallback. Used by BOTH the
 * text path and the image path (Module 5 image orders) so they stay in lockstep —
 * an image-extracted `{intent, items}` produces exactly the same order flow as text.
 */
export async function routeOrderIntentToTurn(
  retailerId: string,
  customer: { customer_id: string },
  sessionId: string,
  intent: string | null,
  items: AgentItem[],
  label: string | null,
): Promise<TurnResult | null> {
  if (intent === "ORDER" && items.length > 0) {
    const t = await buildOrderDraftTurn(
      retailerId,
      customer.customer_id,
      sessionId,
      items,
      true, // brand-new order → allow the Touchpoint-2 bundle offer
    );
    return {
      replyText: t.replyText,
      source: MessageSource.AI_AGENT,
      intentLabel: label,
      matchedProductIds: t.matchedProductIds,
      sessionContext: t.sessionContext,
      sessionClosed: false,
      draftAction: t.draftId ? "created" : "none",
      draftId: t.draftId,
    };
  }
  if (intent === "AVAILABILITY" && items.length > 0) {
    return await buildStockInquiryTurn(retailerId, items);
  }
  return null;
}

/**
 * Module 5 — image order. Download the customer's photo (tenant-scoped, via the
 * retailer's connector token), run Gemini vision to extract product mention(s) +
 * quantities, then feed that through the SAME order pipeline as a text message
 * (routeOrderIntentToTurn). Degrades gracefully — an unreadable image or a photo
 * with no recognisable product asks the customer to type their order rather than
 * failing. `caption` is any text the customer sent with the image.
 */
async function handleImageMessage(
  retailerId: string,
  customer: { customer_id: string },
  sessionId: string,
  platform: MessagePlatform,
  media: { mediaId?: string | null; mediaUrl?: string | null; mediaMime?: string | null },
  caption: string,
): Promise<TurnResult> {
  const image = await fetchInboundImage(retailerId, platform, media);
  if (!image) {
    return {
      replyText:
        "I couldn't open that image 🙁. Could you type out what you'd like to order (item and quantity)?",
      source: MessageSource.SYSTEM,
      intentLabel: "OTHER",
      matchedProductIds: [],
      sessionClosed: false,
    };
  }

  let intent: Awaited<ReturnType<typeof extractOrderFromImage>>;
  try {
    intent = await extractOrderFromImage(image.base64, image.mime, caption);
    enrichUnitsFromText(intent.items, caption);
  } catch (err) {
    console.error("[AGENT] image intent extraction failed:", err);
    return {
      replyText:
        "I had trouble reading that image. Please type out your order and I'll help right away.",
      source: MessageSource.SYSTEM,
      intentLabel: "OTHER",
      matchedProductIds: [],
      sessionClosed: false,
    };
  }

  const label = intent.intent ?? "OTHER";
  const routed = await routeOrderIntentToTurn(
    retailerId,
    customer,
    sessionId,
    intent.intent,
    intent.items,
    label,
  );
  if (routed) return routed;

  // Vision couldn't identify a product in the image → ask them to type it.
  return {
    replyText:
      "I couldn't spot a product I recognise in that image. Please tell me the item name and quantity you'd like to order 🙂",
    source: MessageSource.AI_AGENT,
    intentLabel: label,
    matchedProductIds: [],
    sessionClosed: false,
  };
}

/**
 * Module 5 — an image sent WHILE a PENDING draft is awaiting confirmation is an
 * ADDITION to that draft, not a new order. Runs the same image → Gemini vision →
 * product-match flow, then MERGES the matched items into the existing DraftOrder
 * (addMatchesToExistingDraft) and refreshes session_context, replying with the
 * updated order summary for re-confirmation. Degrades gracefully (unreadable image
 * / no recognisable product) WITHOUT disturbing the existing draft.
 */
async function handleImageAddToDraft(
  retailerId: string,
  customer: { customer_id: string },
  sessionId: string,
  draft: NonNullable<Awaited<ReturnType<typeof findPendingDraft>>>,
  platform: MessagePlatform,
  media: { mediaId?: string | null; mediaUrl?: string | null; mediaMime?: string | null },
  caption: string,
): Promise<{ handled: boolean; turn: TurnResult }> {
  void customer;
  void sessionId;
  // `handled: false` = the image yielded NO recognizable product (download failed,
  // vision failed, or nothing identified). The caller uses this to decide whether
  // the image "wins" the turn or whether it should fall through to text-based
  // upsell / draft-reply handling (so a pending co-purchase upsell isn't silently
  // dropped by an unreadable image). The accompanying `turn` is the graceful
  // "couldn't read the image" reply, used only when there's nothing to fall back to.
  const notHandled = (replyText: string, label: string) => ({
    handled: false,
    turn: {
      replyText,
      source: MessageSource.SYSTEM,
      intentLabel: label,
      matchedProductIds: [],
      sessionClosed: false,
    } as TurnResult,
  });

  const image = await fetchInboundImage(retailerId, platform, media);
  if (!image) {
    return notHandled(
      "I couldn't open that image 🙁. Your current order is still awaiting confirmation — reply YES to confirm, or type any changes.",
      "OTHER",
    );
  }

  let extracted: Awaited<ReturnType<typeof extractOrderFromImage>>;
  try {
    extracted = await extractOrderFromImage(image.base64, image.mime, caption);
    enrichUnitsFromText(extracted.items, caption);
  } catch (err) {
    console.error("[AGENT] image intent extraction failed:", err);
    return notHandled(
      "I had trouble reading that image. Your order is still awaiting confirmation — reply YES to confirm, or tell me what to add.",
      "OTHER",
    );
  }

  const items = extracted.items ?? [];
  if (items.length === 0) {
    return notHandled(
      "I couldn't spot a product I recognise in that image. Your order is still awaiting confirmation — reply YES to confirm, or tell me the item and quantity to add.",
      extracted.intent ?? "OTHER",
    );
  }

  // A recognizable product was extracted → the image "wins": merge the items into
  // the EXISTING draft (not a fresh one) and refresh working memory (clearing any
  // pending_upsell, since the customer's clear image intent supersedes it).
  const matches = await matchAll(retailerId, items);
  const merged = await addMatchesToExistingDraft(retailerId, draft, matches);
  return {
    handled: true,
    turn: {
      replyText: merged.dispatchText,
      source: MessageSource.AI_AGENT,
      intentLabel: extracted.intent ?? "ORDER",
      matchedProductIds: merged.addedProductIds,
      sessionClosed: false,
      draftAction: merged.addedProductIds.length ? "image_added" : "image_none",
      draftId: merged.draftId,
      sessionContext: {
        last_intent: "ORDER_DRAFT",
        draft_id: merged.draftId,
        items: matches.map(toContextItem),
      },
    },
  };
}

/**
 * Post-order cancellation (Module 5) — the customer, on a resolved session (their
 * previous order already CONFIRMED, session closed COMPLETED), asks to cancel it.
 * If their most recent CONFIRMED order is within the retailer's configured
 * `cancellation_window_hours`, reverse it (→ CANCELLED, restore stock via the
 * ledgered RETURN path) and notify the retailer. Outside the window (or the window
 * is 0/disabled), tell them the period has passed and to contact the shop.
 *
 * Returns null when there's NO recent confirmed order to act on, so the caller
 * falls through to normal handling (the customer may have meant something else).
 */
async function handlePostOrderCancellation(
  retailerId: string,
  customer: { customer_id: string },
  cancellationWindowMs: number,
  cancellationWindowHours: number,
): Promise<TurnResult | null> {
  const order = await prisma.order.findFirst({
    where: {
      retailer_id: retailerId,
      customer_id: customer.customer_id,
      order_status: OrderStatus.CONFIRMED,
    },
    orderBy: { created_at: "desc" },
    select: {
      order_id: true,
      created_at: true,
      total_amount: true,
      draft_id: true,
    },
  });
  if (!order) return null; // nothing recent to cancel → let the normal flow handle it

  const ref = orderRef(order.draft_id ?? order.order_id);
  const base = {
    source: MessageSource.AI_AGENT,
    intentLabel: "CANCEL_ORDER",
    matchedProductIds: [] as string[],
    sessionClosed: false,
  };

  // Outside the window (or cancellation disabled with a 0-hour window) → tell them
  // the period has passed and to contact the retailer directly.
  const ageMs = Date.now() - order.created_at.getTime();
  if (cancellationWindowMs <= 0 || ageMs > cancellationWindowMs) {
    return {
      ...base,
      replyText:
        `Sorry, order ${ref} can no longer be cancelled automatically — the ` +
        `${cancellationWindowHours}-hour cancellation window has passed. Please ` +
        `contact the shop directly and they'll be happy to help.`,
    };
  }

  const result = await cancelConfirmedOrder(retailerId, order.order_id);
  if (result.status !== "cancelled") {
    // Lost a race (already cancelled/processed) — idempotent, no double restore.
    return {
      ...base,
      replyText:
        `Order ${ref} has already been updated. If you still need help with it, ` +
        `please contact the shop directly.`,
    };
  }
  // Best-effort retailer notification (never blocks the customer-facing reply).
  await notifyOrderCancelled(retailerId, {
    orderId: result.order.orderId,
    ref: result.order.ref,
    total: result.order.total,
    itemCount: result.order.itemCount,
    productId: result.order.firstProductId,
  });
  return {
    ...base,
    replyText:
      `Done — order ${ref} (Rs. ${result.order.total}) has been cancelled and the ` +
      `items returned to stock. Message me anytime to place a new order. 🙂`,
    matchedProductIds: result.order.firstProductId
      ? [result.order.firstProductId]
      : [],
    orderId: result.order.orderId,
    draftAction: "order_cancelled",
  };
}

/** Pending "which variant?" state (Module 4), stashed after a needs_variant clarify.
 *  `detected_values` accumulates across turns; `carry_items` are other products
 *  from the same message to draft together once the variant is pinned. */
interface PendingVariantSelection {
  parent_product_id: string;
  parent_name: string;
  quantity: number;
  unit: string | null;
  detected_values: Record<string, string>;
  carry_items: AgentItem[];
}

export function readPendingVariant(sessionContext: unknown): PendingVariantSelection | null {
  const pv = (sessionContext as { pending_variant_selection?: PendingVariantSelection } | null)
    ?.pending_variant_selection;
  if (!pv || typeof pv.parent_product_id !== "string") return null;
  return {
    parent_product_id: pv.parent_product_id,
    parent_name: pv.parent_name ?? "",
    quantity: typeof pv.quantity === "number" ? pv.quantity : 1,
    unit: pv.unit ?? null,
    detected_values: pv.detected_values ?? {},
    carry_items: Array.isArray(pv.carry_items) ? pv.carry_items : [],
  };
}

/** Drop a stale pending_variant_selection (customer changed topic) while keeping
 *  the rest of the session context, so the next turn isn't stuck resolving it. */
async function stripPendingVariant(
  sessionId: string,
  priorContext: Record<string, unknown> | null,
): Promise<void> {
  if (!priorContext || !("pending_variant_selection" in priorContext)) return;
  const ctx = { ...priorContext };
  delete ctx.pending_variant_selection;
  if (ctx.last_intent === "AWAITING_VARIANT") delete ctx.last_intent;
  await prisma.agentSession.update({
    where: { session_id: sessionId },
    data: { session_context: ctx as object },
  });
}

/** No pending draft → KB short-circuit, else intent → ORDER draft / conversational. */
async function handleNewMessage(
  retailerId: string,
  customer: { customer_id: string },
  sessionId: string,
  rawContent: string,
  greetedAt: Date | null,
  msg: {
    platform: MessagePlatform;
    messageType: string;
    mediaId?: string | null;
    mediaUrl?: string | null;
    mediaMime?: string | null;
  },
  remembered: RememberedProduct | null,
  lastIntent: string | null,
  cancellation: { windowMs: number; windowHours: number },
  pendingVariant: PendingVariantSelection | null,
  priorContext: Record<string, unknown> | null,
): Promise<TurnResult> {
  // Image order (Module 5): download + Gemini-vision the photo, then run the same
  // order pipeline as text. rawContent carries the caption, if any.
  if (msg.messageType === "image") {
    return await handleImageMessage(
      retailerId,
      customer,
      sessionId,
      msg.platform,
      { mediaId: msg.mediaId, mediaUrl: msg.mediaUrl, mediaMime: msg.mediaMime },
      rawContent,
    );
  }

  // Post-order cancellation (Module 5): a text "cancel my order" on a resolved
  // session (no pending draft here) refers to the last CONFIRMED order. Skipped
  // while mid-flow awaiting a quantity — there a "cancel" means "never mind this",
  // not "cancel an already-placed order". Returns null (→ fall through) when there
  // is no recent confirmed order to act on.
  if (
    isOrderCancellationRequest(rawContent) &&
    lastIntent !== "AWAITING_ORDER_QTY"
  ) {
    const cancelTurn = await handlePostOrderCancellation(
      retailerId,
      customer,
      cancellation.windowMs,
      cancellation.windowHours,
    );
    if (cancelTurn) return cancelTurn;
  }

  // We asked "how many packs?" last turn (see the offer-acceptance branch below) and
  // are waiting on a quantity. Parse the number deterministically (digit or number
  // word, EN + Roman-Urdu) — no Gemini call for a bare "2" — and draft that many of
  // the remembered product. A bare affirmation ("haan"/"ok") with no number → 1. If
  // the reply isn't a quantity at all (e.g. "actually do you have rice?"), fall
  // through to normal handling so we don't trap the customer in the question.
  if (lastIntent === "AWAITING_ORDER_QTY" && remembered) {
    const q = parseLeadingQuantity(rawContent);
    if (q != null || isBareAffirmation(rawContent)) {
      const t = await buildOrderDraftTurn(retailerId, customer.customer_id, sessionId, [
        { product_mention: remembered.product_name, quantity: q ?? 1, unit: null },
      ]);
      return {
        replyText: t.replyText,
        source: MessageSource.AI_AGENT,
        intentLabel: "ORDER",
        matchedProductIds: t.matchedProductIds,
        sessionContext: t.sessionContext,
        sessionClosed: false,
        draftAction: t.draftId ? "created" : "none",
        draftId: t.draftId,
      };
    }
  }

  // We asked "which variant?" last turn (Module 4) — try to resolve the customer's
  // reply ("medium") against the remembered parent, accumulating what they've said
  // across turns. Resolved → draft that variant (+ any carried items); still
  // ambiguous but progressing (or an unavailable combo) → re-ask; nothing new
  // understood → they changed topic, so clear the pending state and fall through.
  if (pendingVariant) {
    const res = await resolveVariant({
      retailerId,
      parentId: pendingVariant.parent_product_id,
      mention: pendingVariant.parent_name,
      quantity: pendingVariant.quantity,
      unit: pendingVariant.unit,
      text: rawContent,
      priorValues: pendingVariant.detected_values,
    });
    if (res.status === "matched") {
      const carryMatches = pendingVariant.carry_items.length
        ? await matchAll(retailerId, pendingVariant.carry_items)
        : [];
      const t = await finalizeDraftTurn(
        retailerId,
        customer.customer_id,
        sessionId,
        [res, ...carryMatches],
        true,
      );
      return {
        replyText: t.replyText,
        source: MessageSource.AI_AGENT,
        intentLabel: "ORDER",
        matchedProductIds: t.matchedProductIds,
        sessionContext: t.sessionContext,
        sessionClosed: false,
        draftAction: t.draftId ? "created" : "none",
        draftId: t.draftId,
      };
    }
    const vc = res.variant_context;
    const progressed =
      vc != null &&
      Object.keys(vc.detected_values).length >
        Object.keys(pendingVariant.detected_values).length;
    if (vc && (progressed || vc.candidate_count === 0)) {
      const t = buildVariantClarifyResult(
        res,
        pendingVariant.quantity,
        pendingVariant.unit,
        pendingVariant.carry_items,
      );
      return {
        replyText: t.replyText,
        source: MessageSource.AI_AGENT,
        intentLabel: "ORDER",
        matchedProductIds: [],
        sessionContext: t.sessionContext,
        sessionClosed: false,
        draftAction: "await_variant",
      };
    }
    // Reply didn't advance the variant choice → customer moved on. Clear the stale
    // pending state so it doesn't linger, then fall through to normal handling.
    await stripPendingVariant(sessionId, priorContext);
  }

  const alreadyGreeted = greetedAt != null;
  const kbEntry = await findMatchingEntry(rawContent);
  // A price/stock-inquiry KB hit deliberately does NOT short-circuit — it falls
  // through so the message reaches the live price/stock lookup below (otherwise
  // the customer just gets the "let me check, one moment" placeholder and nothing
  // more, because the KB reply is terminal and can't fetch live catalog data).
  if (
    kbEntry &&
    !KB_LIVE_LOOKUP_ACTIONS.has(kbEntry.agent_action.trim().toLowerCase())
  ) {
    const isGreeting = kbEntry.agent_action.trim().toLowerCase() === "greeting";
    // Greet only once per 30-min window: a greeting KB hit AFTER we've already
    // greeted this session falls through to answer the message content directly
    // instead of repeating the welcome. Non-greeting KB entries are unaffected.
    if (!(isGreeting && alreadyGreeted)) {
      return {
        replyText: kbEntry.agent_response,
        source: MessageSource.KNOWLEDGE_BASE,
        intentLabel: null,
        matchedProductIds: [],
        sessionClosed: false,
        markGreeted: isGreeting || undefined,
      };
    }
  }

  // Shop-info questions (hours / location / contact) → answer deterministically
  // from THIS retailer's profile, before the LLM, so the reply is always this
  // shop's real details (Module 2 per-tenant context).
  const shopInfo = await answerShopInfo(retailerId, rawContent);
  if (shopInfo) {
    return {
      replyText: shopInfo,
      source: MessageSource.AI_AGENT,
      intentLabel: "QUESTION",
      matchedProductIds: [],
      sessionClosed: false,
    };
  }

  // "Share catalog" (Module 5) — a catalog request is answered deterministically:
  // text for a small catalog, a one-per-retailer PDF attachment for a large one.
  if (isCatalogRequest(rawContent)) {
    return await buildCatalogTurn(retailerId);
  }

  let intent: Awaited<ReturnType<typeof extractOrderIntent>> | null = null;
  try {
    intent = await extractOrderIntent(rawContent);
  } catch (err) {
    console.error("[AGENT] intent extraction failed:", err);
  }
  // Deterministically recover units the NER may have dropped (e.g. "2kg" vs "3kg").
  if (intent) enrichUnitsFromText(intent.items, rawContent);
  // Resolve a bare follow-up ("ok do 1 pack") against the product just discussed.
  if (intent) intent.items = bindFollowUpReferences(intent.items, remembered);
  const label = intent?.intent ?? null;

  // ORDER → build+dispatch a DraftOrder (Phase D); AVAILABILITY → live stock reply.
  // Shared with the image path so both run the identical match→stock→draft pipeline.
  const routed = await routeOrderIntentToTurn(
    retailerId,
    customer,
    sessionId,
    intent?.intent ?? null,
    intent?.items ?? [],
    label,
  );
  if (routed) return routed;

  // The previous turn OFFERED a product without drafting it — an availability
  // answer, or a unit-mismatch "we have 5kg packs" reply. A bare "ok do it" /
  // "haan" / "theek hai" now means "order that" → ask HOW MANY (rather than
  // assuming 1) and set AWAITING_ORDER_QTY so the next number drafts it (handled at
  // the top of this function). Without this the affirmation fell through to the LLM,
  // which invented an "Order confirmed" reply for an order that never existed. Only
  // fires when we actually offered a product this session.
  const OFFER_INTENTS = new Set(["AVAILABILITY", "ORDER_NO_STOCK"]);
  if (
    remembered &&
    lastIntent &&
    OFFER_INTENTS.has(lastIntent) &&
    isBareAffirmation(rawContent)
  ) {
    const product = await prisma.product.findFirst({
      where: { product_id: remembered.product_id, retailer_id: retailerId, is_active: true },
      select: { product_name: true, unit: true, pack_size: true },
    });
    if (product) {
      const dn = displayProductName(product.product_name, product.unit, Number(product.pack_size));
      const u = normalizeUnit(product.unit);
      const packPhrase =
        u && u !== "unit"
          ? `${packLabel(product.unit, Number(product.pack_size))} packs of ${dn}`
          : dn;
      return {
        replyText: `Sure! How many ${packPhrase} would you like?`,
        source: MessageSource.AI_AGENT,
        intentLabel: "ORDER",
        matchedProductIds: [remembered.product_id],
        sessionClosed: false,
        draftAction: "await_qty",
        // Keep the product in `items` so lastReferencedProduct still finds it next
        // turn, and flag that we're waiting on a quantity.
        sessionContext: {
          last_intent: "AWAITING_ORDER_QTY",
          items: [{ product_id: remembered.product_id, product_name: remembered.product_name }],
        },
      };
    }
  }

  // GREETING already handled once this window → a brief direct prompt instead of
  // repeating the full welcome (greet-once rule; the KB greeting is caught above,
  // this covers greetings the KB didn't have a trigger for).
  if (intent && intent.intent === "GREETING" && alreadyGreeted) {
    return {
      replyText: "How can I help you with your order today? 😊",
      source: MessageSource.AI_AGENT,
      intentLabel: label,
      matchedProductIds: [],
      sessionClosed: false,
    };
  }

  // QUESTION / GREETING / COMPLAINT / OTHER (or extraction failed) → conversational,
  // now with the retailer's business context so shop-specific answers use real facts.
  // Off-topic messages are handled here too (NOT a canned redirect): the LLM gives
  // a warm, on-brand reply that gently steers back to ordering, using the shop
  // context — this reads far better than a rigid standardized line.
  try {
    const context = await buildContextPrompt(retailerId, alreadyGreeted);
    const r = await generateReply(rawContent, context);
    let replyText = r.reply;
    // For a general QUESTION (not an order), tack on 1-2 of the retailer's live
    // bundle offers so the answer doubles as gentle cross-sell (Module 8 × agent).
    // Best-effort — an offer-lookup failure never affects the answer itself.
    if (label === "QUESTION") {
      try {
        const offers = await getActiveOffersForReply(retailerId, rawContent, 2);
        if (offers.length > 0) {
          replyText += `\n\nWhile you're here, a couple of our deals:\n${offers.join("\n")}`;
        }
      } catch (offerErr) {
        console.error("[AGENT] offer lookup failed (ignored):", offerErr);
      }
    }
    return {
      replyText,
      source: MessageSource.AI_AGENT,
      intentLabel: label,
      matchedProductIds: [],
      sessionClosed: false,
      // A first-time GREETING answered conversationally still counts as the
      // window's greeting, so mark it (subsequent greetings take the branch above).
      markGreeted: intent?.intent === "GREETING" ? true : undefined,
    };
  } catch (err) {
    console.error("[AGENT] AI service call failed:", err);
    return {
      replyText: "Sorry, I'm having trouble responding right now. Please try again shortly.",
      source: MessageSource.SYSTEM,
      intentLabel: label,
      matchedProductIds: [],
      sessionClosed: false,
    };
  }
}

export interface ProcessOutcome {
  handled: boolean; // false when the event was missing or already processed
  source?: MessageSource; // where the reply came from, when handled
  resumedSession?: boolean;
  intent?: string | null; // classified intent, null on KB hit / failure
  matchedProductIds?: string[];
  draftAction?: string; // created / confirmed / cancelled / modified / expired / …
  orderId?: string; // set when a CONFIRM finalized an Order
  draftId?: string; // the draft created/updated this turn, when any
}

/**
 * Turn one inbound MessageEvent into a conversation turn (Module 5 Phases B–D):
 * resolve customer + session, log inbound, then —
 *   - a non-expired PENDING draft exists → classify the reply (CONFIRM finalizes
 *     an Order + deducts stock; REJECT/CANCEL cancels; MODIFY re-drafts),
 *   - an expired draft → lazily expire it, close its session, notify (FR-57),
 *   - otherwise → KB short-circuit, else intent: ORDER builds+dispatches a
 *     DraftOrder, anything else gets a conversational reply.
 * Then log + send the outbound reply and mark the event processed.
 *
 * Idempotent: a missing/already-processed event is a no-op; a double CONFIRM on a
 * finalized draft is a no-op (guarded in finalizeDraft).
 */
export async function processMessageEvent(
  eventId: string,
): Promise<ProcessOutcome> {
  const event = await prisma.messageEvent.findUnique({
    where: { event_id: eventId },
  });
  if (!event || event.is_processed) {
    return { handled: false };
  }

  const {
    retailer_id: retailerId,
    platform,
    platform_identifier: platformIdentifier,
    raw_content: rawContent,
    message_type: messageType,
    media_id: mediaId,
    media_url: mediaUrl,
    media_mime: mediaMime,
  } = event;

  const customer = await resolveOrCreateCustomer(
    retailerId,
    platformIdentifier,
    platform,
  );
  // Retailer-configurable session/draft expiry + post-order cancellation window
  // (replaces the previously hardcoded 30-minute constant). One PK lookup, reused
  // for session creation, window-sliding, draft expiry messaging, and cancellation.
  const timings = await getRetailerTimings(retailerId);
  const { sessionId, resumed, greetedAt } = await resolveOrCreateSession(
    retailerId,
    customer.customer_id,
    timings.sessionTtlMs,
  );

  // FE-2 self-heal: ensure every product has its auto-generated synonym mapping so
  // casual/Roman-Urdu phrasings ("anday" → Eggs) resolve even if the on-create
  // generation had failed (AI service down / Gemini quota). Runs at most once per
  // retailer per process; best-effort (never blocks the reply on failure).
  await ensureKeywordsBackfilled(retailerId);

  const inboundLogId = await logMessage(
    sessionId,
    retailerId,
    SenderType.CUSTOMER,
    rawContent,
  );

  let turn: TurnResult;
  const pendingDraft = await findPendingDraft(retailerId, customer.customer_id);

  // A co-purchase upsell offered on a prior turn (Module 8) is stashed here.
  const sessionRow = await prisma.agentSession.findUnique({
    where: { session_id: sessionId },
    select: { session_context: true },
  });
  const pendingUpsell =
    (
      sessionRow?.session_context as {
        pending_upsell?: { product_id: string; product_name: string };
      } | null
    )?.pending_upsell ?? null;
  // A bundle offer (Touchpoint 2) stashed on a prior turn ("this is also in our combo").
  const pendingBundleOffer =
    (
      sessionRow?.session_context as {
        pending_bundle_offer?: { bundle_id: string; bundle_name: string };
      } | null
    )?.pending_bundle_offer ?? null;
  // A "which variant?" question asked on a prior turn (Module 4) is stashed here.
  const pendingVariant = readPendingVariant(sessionRow?.session_context ?? null);
  const priorContext =
    (sessionRow?.session_context as Record<string, unknown> | null) ?? null;
  // The product most recently discussed this session — used to resolve a bare
  // follow-up ("ok do 1 pack") against it instead of matching "pack" literally.
  const remembered = lastReferencedProduct(sessionRow?.session_context ?? null);
  // The prior turn's intent — lets a bare "ok do it" accept a just-offered product.
  const lastIntent =
    (sessionRow?.session_context as { last_intent?: string } | null)?.last_intent ??
    null;

  if (pendingDraft && pendingDraft.expires_at <= new Date()) {
    // FR-57 lazy expiry: the draft lapsed before the customer replied. Mark it
    // EXPIRED, close its session, and tell the customer to restart. (Lazy — only
    // detected on the next message; a scheduled sweep could proactively notify.)
    await setDraftStatus(retailerId, pendingDraft.draft_id, DraftStatus.EXPIRED);
    const sameSession = pendingDraft.session_id === sessionId;
    await prisma.agentSession.updateMany({
      where: {
        session_id: pendingDraft.session_id,
        session_status: AgentSessionStatus.ACTIVE,
      },
      data: { session_status: AgentSessionStatus.EXPIRED, completed_at: new Date() },
    });
    turn = {
      replyText:
        `Your previous order draft expired (${timings.sessionExpiryMinutes}-minute ` +
        `limit). Please send your order again to start fresh.`,
      source: MessageSource.SYSTEM,
      intentLabel: null,
      matchedProductIds: [],
      sessionClosed: sameSession,
      draftAction: "expired",
    };
  } else if (pendingDraft && messageType === "image") {
    // An image sent while a draft is awaiting confirmation is an ADDITION to that
    // draft (Module 5) — extract its items via vision and merge them in. The image
    // only "wins" the turn when it yields a recognizable product; if extraction
    // fails (unreadable / nothing identified) we do NOT clear a pending co-purchase
    // upsell — we fall through to the normal text-based upsell / draft-reply path so
    // that unresolved question isn't silently dropped (the caption is the text).
    const attempt = await handleImageAddToDraft(
      retailerId,
      customer,
      sessionId,
      pendingDraft,
      platform,
      { mediaId, mediaUrl, mediaMime },
      rawContent,
    );
    if (attempt.handled || !pendingUpsell) {
      // Image extracted a product (wins), OR there's no upsell to protect → use the
      // image handler's result (the merge summary, or the graceful "couldn't read
      // the image" reply that leaves the draft untouched).
      turn = attempt.turn;
    } else if (isUpsellAcceptance(rawContent, pendingUpsell)) {
      // Extraction failed but the caption reads as accepting the pending upsell →
      // add the partner (the upsell is resolved, not dropped).
      turn = await handleUpsellAcceptance(
        retailerId,
        customer,
        sessionId,
        pendingUpsell,
        pendingDraft,
      );
    } else {
      // Extraction failed, an upsell is still pending → normal draft-reply handling,
      // which never overwrites session_context, so pending_upsell survives the turn.
      turn = await handlePendingDraftReply(
        retailerId,
        customer,
        sessionId,
        pendingDraft,
        rawContent,
        remembered,
      );
    }
  } else if (
    pendingBundleOffer &&
    isBundleOfferAcceptance(rawContent, pendingBundleOffer)
  ) {
    // Customer accepted a bundle offer → fold the combo into the draft (Touchpoint 2).
    // Checked before the normal draft-reply path so "add the bundle" isn't classified
    // as a MODIFY. A bare "yes" is NOT acceptance, so it still reaches CONFIRM below
    // (confirming the original single-product order) — same protection as the upsell.
    turn = await handleBundleOfferAcceptance(
      retailerId,
      sessionId,
      pendingBundleOffer,
      pendingDraft,
    );
  } else if (pendingUpsell && isUpsellAcceptance(rawContent, pendingUpsell)) {
    // Customer accepted a co-purchase upsell → add it to the draft (Module 8).
    // Checked before the normal draft-reply path so "add <name>" adds the item
    // instead of being classified as a MODIFY (full re-draft). A bare "yes" is
    // not acceptance, so it still reaches CONFIRM below.
    turn = await handleUpsellAcceptance(
      retailerId,
      customer,
      sessionId,
      pendingUpsell,
      pendingDraft,
    );
  } else if (pendingDraft) {
    turn = await handlePendingDraftReply(
      retailerId,
      customer,
      sessionId,
      pendingDraft,
      rawContent,
      remembered,
    );
  } else {
    turn = await handleNewMessage(
      retailerId,
      customer,
      sessionId,
      rawContent,
      greetedAt,
      { platform, messageType, mediaId, mediaUrl, mediaMime },
      remembered,
      lastIntent,
      {
        windowMs: timings.cancellationWindowMs,
        windowHours: timings.cancellationWindowHours,
      },
      pendingVariant,
      priorContext,
    );
  }

  // Common tail.
  if (turn.intentLabel) {
    await prisma.conversationLog.update({
      where: { log_id: inboundLogId },
      data: { intent_classified: turn.intentLabel },
    });
  }
  if (turn.sessionContext) {
    await prisma.agentSession.update({
      where: { session_id: sessionId },
      data: { session_context: turn.sessionContext },
    });
  }

  // Stamp the one-per-window greeting the first time we greet (guard on greetedAt
  // so a resumed session that was already greeted is never overwritten).
  if (turn.markGreeted && !greetedAt) {
    await prisma.agentSession.update({
      where: { session_id: sessionId },
      data: { greeted_at: new Date() },
    });
  }

  await logMessage(sessionId, retailerId, SenderType.AGENT, turn.replyText, turn.source);
  await sendReplyToCustomer({
    retailerId,
    platform,
    recipient: platformIdentifier,
    text: turn.replyText,
  });
  // "Share catalog" large-catalog path — send the PDF as a document attachment
  // after the intro text (best-effort; never blocks processing).
  if (turn.document) {
    await sendDocumentToCustomer({
      retailerId,
      platform,
      recipient: platformIdentifier,
      url: turn.document.url,
      filename: turn.document.filename,
    });
  }
  if (!turn.sessionClosed) {
    await touchSession(sessionId, new Date(), timings.sessionTtlMs);
  }

  await prisma.messageEvent.update({
    where: { event_id: eventId },
    data: { is_processed: true },
  });

  return {
    handled: true,
    source: turn.source,
    resumedSession: resumed,
    intent: turn.intentLabel,
    matchedProductIds: turn.matchedProductIds,
    draftAction: turn.draftAction,
    orderId: turn.orderId,
    draftId: turn.draftId,
  };
}
