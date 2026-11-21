import type { DraftOrder } from "../../../generated/prisma/client.ts";
import { Prisma } from "../../../generated/prisma/client.ts";
import {
  DraftStatus,
  type MessagePlatform,
  OrderStatus,
  ReferenceType,
  StockChangeType,
} from "../../../generated/prisma/enums.ts";
import { prisma } from "../../lib/prisma.ts";
import {
  type CopurchasePartner,
  findCopurchasePartners,
} from "../bundle/copurchase.service.ts";
import {
  notifyUnavailableDemand,
  type UnavailableDemandItem,
} from "../notification/notification.service.ts";
import { randomUUID } from "node:crypto";
import { applyStockChangeTx, StockConflictError } from "../product/stock.service.ts";
import { effectivePrice, isDiscountLive } from "../product/pricing.ts";
import type { BundleOffer } from "../bundle/offers.service.ts";
import type { MatchedProduct, MentionMatch } from "./matching.service.ts";
import { getRetailerTimings } from "./timings.ts";
import { amountLabel, displayProductName, normalizeUnit, packLabel } from "./units.ts";

// FR-57: drafts expire after the retailer's configured session/draft window
// (Retailer.session_expiry_minutes, default 30) — same window as the AgentSession.
// Enforced lazily (checked when the next message for the session arrives) — no
// scheduler in the stack yet.
async function draftExpiresAt(retailerId: string): Promise<Date> {
  const { sessionTtlMs } = await getRetailerTimings(retailerId);
  return new Date(Date.now() + sessionTtlMs);
}

export interface DraftLine {
  product_id: string;
  product_name: string;
  quantity: number; // number of stock items (packs)
  unit_price: string; // EFFECTIVE (discounted when a promotion is live) per-item price
  line_total: string;
  // Pack descriptor (Module 5 unit-aware ordering) — snapshotted so the summary
  // can show "2 × Rice (5kg each)". Absent/"unit" for plain countable items.
  unit?: string;
  pack_size?: number;
  // Applied-promotion snapshot (Module 8) so the summary can show "🏷️ 20% OFF
  // (was Rs. X)". Only set/shown when a discount was live at draft time.
  original_price?: string;
  discount_percent?: number | null;
}
export interface DraftContent {
  items: DraftLine[];
  total: string;
}

/** A draft line rendered for a reply. Appends the pack descriptor for packaged
 *  products ("(5kg each)") so a quantity of stock items reads unambiguously. */
function draftLineText(l: DraftLine, withUnitPrice = true): string {
  const u = normalizeUnit(l.unit ?? null);
  const pack =
    u && u !== "unit" ? ` (${packLabel(l.unit!, l.pack_size ?? 1)} each)` : "";
  const name = displayProductName(l.product_name, l.unit, l.pack_size);
  const money = withUnitPrice
    ? `@ Rs. ${l.unit_price} = Rs. ${l.line_total}`
    : `= Rs. ${l.line_total}`;
  const disc =
    l.discount_percent && l.original_price
      ? ` 🏷️ ${l.discount_percent}% OFF (was Rs. ${l.original_price})`
      : "";
  return `• ${l.quantity} × ${name}${pack} ${money}${disc}`;
}

// Money math via Prisma.Decimal so line totals / sums are exact (no float drift).
// Exported so the Module 4 manual-order path snapshots prices the same way.
export function lineTotal(unitPrice: string, qty: number): string {
  return new Prisma.Decimal(unitPrice).mul(qty).toFixed(2);
}
export function sumTotal(lines: { line_total: string }[]): string {
  return lines
    .reduce(
      (acc, l) => acc.plus(new Prisma.Decimal(l.line_total)),
      new Prisma.Decimal(0),
    )
    .toFixed(2);
}

/** The latest PENDING draft for a customer-retailer pair (or null). */
export function findPendingDraft(retailerId: string, customerId: string) {
  return prisma.draftOrder.findFirst({
    where: {
      retailer_id: retailerId,
      customer_id: customerId,
      draft_status: DraftStatus.PENDING,
    },
    orderBy: { created_at: "desc" },
  });
}

export interface DraftBuildResult {
  draftId: string | null; // null when nothing was in stock to draft
  dispatchText: string;
  draftedLineCount: number;
  // Module 8: an "often bought together" partner offered this turn because a
  // requested item was out of stock. The caller stashes it in session_context so
  // an affirmative next reply can add it to the draft.
  upsell?: { product_id: string; product_name: string };
}

/**
 * Build + persist a PENDING DraftOrder from Phase C matches and return the
 * confirmation-request text.
 *
 * FR-44 partial-stock policy: draft the IN-STOCK subset and clearly flag the
 * out-of-stock / insufficient / unmatched lines in the reply, rather than
 * refusing the whole order — this keeps the conversation moving. Flagged lines
 * are surfaced to the customer but never silently added to the draft.
 */
export async function createDraftForMatches(params: {
  retailerId: string;
  customerId: string;
  sessionId: string;
  matches: MentionMatch[];
}): Promise<DraftBuildResult> {
  const lines: DraftLine[] = [];
  const problems: string[] = [];

  // Track stock-based out-of-stock lines (matched product, but not enough stock)
  // — these anchor a co-purchase upsell. Unmatched/"we don't stock that" lines
  // don't (no product to key co-purchase data on).
  const oosProductIds: string[] = [];
  const oosNames: string[] = [];
  // Module 4 FE-10 — matched-but-unavailable lines the retailer should be told
  // about (a customer wanted something the shop carries but is out of/short on).
  const unavailable: UnavailableDemandItem[] = [];
  for (const mm of params.matches) {
    // Unit/pack mismatch (e.g. 2 kg requested, only 5 kg packs) — tell the customer
    // what IS available; don't add it and don't count it as out-of-stock demand.
    if (mm.status === "matched" && mm.product && mm.unit_issue) {
      problems.push(problemLine(mm));
      continue;
    }
    if (
      mm.status === "matched" &&
      mm.product &&
      mm.quantity >= 1 &&
      mm.product.stock_quantity >= mm.quantity
    ) {
      lines.push({
        product_id: mm.product.product_id,
        product_name: mm.product.product_name,
        quantity: mm.quantity,
        unit_price: mm.product.price,
        line_total: lineTotal(mm.product.price, mm.quantity),
        unit: mm.product.unit,
        pack_size: mm.product.pack_size,
        original_price: mm.product.original_price,
        discount_percent: mm.product.discount_percent,
      });
    } else {
      problems.push(problemLine(mm));
      if (mm.status === "matched" && mm.product) {
        oosProductIds.push(mm.product.product_id);
        oosNames.push(mm.product.product_name);
        unavailable.push({
          product_id: mm.product.product_id,
          product_name: mm.product.product_name,
          requested: mm.quantity,
          available: mm.product.stock_quantity,
        });
      }
    }
  }

  // FE-10: tell the retailer about the unavailable items (best-effort, de-duped;
  // never blocks the customer-facing reply if it fails).
  if (unavailable.length > 0) {
    await notifyUnavailableDemand(params.retailerId, unavailable);
  }

  // Module 8 upsell: on an out-of-stock item, offer an in-stock "often bought
  // together" partner (anchored on the OOS item + what's being drafted now).
  // Read-only against existing bundle data; [] when there's no relevant pairing
  // → we just send the normal out-of-stock reply (no forced upsell).
  let upsell: { product_id: string; product_name: string } | undefined;
  let upsellText = "";
  if (oosProductIds.length > 0) {
    const allMatchedIds = params.matches
      .map((mm) => mm.product?.product_id)
      .filter((id): id is string => Boolean(id));
    const anchors = [...new Set([...oosProductIds, ...lines.map((l) => l.product_id)])];
    const partners = await findCopurchasePartners(params.retailerId, anchors, {
      excludeProductIds: allMatchedIds,
      inStockOnly: true,
    });
    if (partners[0]) {
      upsell = {
        product_id: partners[0].product_id,
        product_name: partners[0].product_name,
      };
      upsellText = composeUpsellText(oosNames[0], partners[0]);
    }
  }

  if (lines.length === 0) {
    let text = `Sorry, I couldn't add any of that right now:\n${problems.join("\n")}`;
    if (upsellText) text += `\n\n${upsellText}`;
    return { draftId: null, draftedLineCount: 0, dispatchText: text, upsell };
  }

  const content: DraftContent = { items: lines, total: sumTotal(lines) };
  const draft = await prisma.draftOrder.create({
    data: {
      retailer_id: params.retailerId,
      customer_id: params.customerId,
      session_id: params.sessionId,
      draft_status: DraftStatus.PENDING,
      draft_content: content as unknown as Prisma.InputJsonValue,
      expires_at: await draftExpiresAt(params.retailerId),
    },
    select: { draft_id: true },
  });

  return {
    draftId: draft.draft_id,
    draftedLineCount: lines.length,
    dispatchText: composeDispatchText(content, problems, upsellText, orderRef(draft.draft_id)),
    upsell,
  };
}

/** Soft, deterministic co-purchase upsell line (no Gemini) — names the item so
 *  the customer can accept with "add <name>" (a bare "yes" stays = confirm). */
function composeUpsellText(oosName: string, partner: CopurchasePartner): string {
  return (
    `💡 We're out of ${oosName} right now — customers often add ` +
    `${partner.product_name} (Rs. ${partner.price}) to orders like this. ` +
    `Want it? Reply "add ${partner.product_name}".`
  );
}

/** A matched line the shop can't fulfill AS ASKED because of the unit/pack size —
 *  reply with what IS available instead of rejecting (Module 5 unit-aware). */
function unitIssueLine(mm: MentionMatch): string {
  const p = mm.product!;
  const name = displayProductName(p.product_name, p.unit, p.pack_size);
  const pack = packLabel(p.unit, p.pack_size);
  if (mm.unit_issue === "incompatible_unit") {
    return `• ${name} isn't sold by ${mm.requested_unit} — it comes in ${pack} packs.`;
  }
  // amount_not_in_packs — e.g. "We don't have 2kg packs …, but we do have 5kg packs".
  const req = amountLabel(mm.requested_amount ?? mm.quantity, mm.requested_unit);
  return `• We don't have ${req} packs of ${name}, but we do have ${pack} packs available.`;
}

function problemLine(mm: MentionMatch): string {
  if (mm.status === "matched" && mm.product) {
    if (mm.unit_issue) return unitIssueLine(mm);
    const name = displayProductName(mm.product.product_name, mm.product.unit, mm.product.pack_size);
    // Requested descriptor: the customer's own amount+unit when they gave one,
    // else the plain pack count.
    const req = mm.requested_unit
      ? amountLabel(mm.requested_amount ?? mm.quantity, mm.requested_unit)
      : String(mm.quantity);
    if (mm.product.stock_quantity <= 0) {
      return `• ${name} — out of stock, not added.`;
    }
    return `• ${name} — only ${mm.product.stock_quantity} in stock (you asked for ${req}), not added.`;
  }
  if (mm.status === "clarify" && mm.product) {
    return `• "${mm.mention}" — did you mean ${mm.product.product_name}? Not added yet.`;
  }
  return `• "${mm.mention}" — we don't stock that, not added.`;
}

/**
 * A short, human-friendly order reference derived from the draft id, shown when
 * asking the customer to confirm. The draft id IS the order's identity end-to-end
 * (Order.draft_id is unique and links the final Order back to this draft), so this
 * same reference tracks the order from confirmation request → confirmed Order.
 */
export function orderRef(draftId: string): string {
  return `#${draftId.replace(/-/g, "").slice(0, 8).toUpperCase()}`;
}

function composeDispatchText(
  content: DraftContent,
  problems: string[],
  upsellText = "",
  ref = "",
): string {
  const itemLines = content.items.map((l) => draftLineText(l));
  let text = `Your order:\n${itemLines.join("\n")}\nTotal: Rs. ${content.total}`;
  if (problems.length) text += `\n\nNote:\n${problems.join("\n")}`;
  if (upsellText) text += `\n\n${upsellText}`;
  if (ref) text += `\n\nOrder ref: ${ref}`;
  text += "\n\nReply YES to confirm, or tell me any changes.";
  return text;
}

/**
 * Add a product to an existing PENDING draft (Module 8 upsell acceptance). Bumps
 * the quantity if the product is already a line, else appends it; recomputes the
 * total. Returns the refreshed confirmation text. Reuses the same DraftOrder — no
 * new order type (FR reuse).
 */
export async function addProductToExistingDraft(
  retailerId: string,
  draft: DraftOrder,
  product: MatchedProduct,
  quantity: number,
): Promise<{ dispatchText: string; draftId: string }> {
  const content = draft.draft_content as unknown as DraftContent;
  const existing = content.items.find((l) => l.product_id === product.product_id);
  if (existing) {
    existing.quantity += quantity;
    existing.line_total = lineTotal(existing.unit_price, existing.quantity);
  } else {
    content.items.push({
      product_id: product.product_id,
      product_name: product.product_name,
      quantity,
      unit_price: product.price,
      line_total: lineTotal(product.price, quantity),
      unit: product.unit,
      pack_size: product.pack_size,
      original_price: product.original_price,
      discount_percent: product.discount_percent,
    });
  }
  content.total = sumTotal(content.items);
  // `draft` came from findPendingDraft (already retailer-scoped), so keying the
  // update by its id alone is tenant-safe.
  void retailerId;
  await prisma.draftOrder.update({
    where: { draft_id: draft.draft_id },
    data: { draft_content: content as unknown as Prisma.InputJsonValue },
  });
  const itemLines = content.items.map((l) => draftLineText(l));
  const addedName = displayProductName(product.product_name, product.unit, product.pack_size);
  return {
    draftId: draft.draft_id,
    dispatchText:
      `Added ${addedName}! Your order:\n${itemLines.join("\n")}\n` +
      `Total: Rs. ${content.total}\n\nOrder ref: ${orderRef(draft.draft_id)}\n\n` +
      `Reply YES to confirm, or tell me any changes.`,
  };
}

/**
 * Touchpoint 2 — fold an ACCEPTED bundle offer into the existing PENDING draft. The
 * bundle's member products REPLACE any standalone draft line for those same products
 * (so the anchor product isn't double-charged), added at the bundle's discounted
 * combo price — `bundle_price` distributed across members by list price, the last
 * line absorbing the rounding residual so the member line totals sum EXACTLY to
 * `bundle_price`. A combo is all-or-nothing: if any member is out of stock the draft
 * is left untouched and `ok:false` is returned. Same DraftOrder (id + ref unchanged).
 */
export async function addBundleToExistingDraft(
  retailerId: string,
  draft: DraftOrder,
  bundle: BundleOffer,
): Promise<{ ok: boolean; dispatchText: string; draftId: string; reason?: string }> {
  void retailerId; // draft came from findPendingDraft (retailer-scoped)
  const oos = bundle.members.find((m) => m.stock_quantity < m.quantity);
  if (oos) {
    return {
      ok: false,
      draftId: draft.draft_id,
      reason: oos.product_name,
      dispatchText:
        `Sorry, the ${bundle.bundle_name} combo isn't fully available right now ` +
        `(${displayProductName(oos.product_name, oos.unit, oos.pack_size)} is out of stock). ` +
        `Your current order still stands — reply YES to confirm, or tell me any changes.`,
    };
  }

  const content = draft.draft_content as unknown as DraftContent;
  const memberIds = new Set(bundle.members.map((m) => m.product_id));
  // Fold: drop any existing standalone line the bundle already covers.
  content.items = content.items.filter((l) => !memberIds.has(l.product_id));

  // Distribute the combo price across members proportional to list price.
  const listSum = bundle.members.reduce(
    (a, m) => new Prisma.Decimal(m.price).mul(m.quantity).plus(a),
    new Prisma.Decimal(0),
  );
  const total = new Prisma.Decimal(bundle.bundle_price);
  let allocated = new Prisma.Decimal(0);
  bundle.members.forEach((m, i) => {
    const isLast = i === bundle.members.length - 1;
    const memberList = new Prisma.Decimal(m.price).mul(m.quantity);
    const lineTot = isLast
      ? total.minus(allocated)
      : listSum.greaterThan(0)
        ? total.mul(memberList).div(listSum).toDecimalPlaces(2)
        : total.div(bundle.members.length).toDecimalPlaces(2);
    allocated = allocated.plus(lineTot);
    const unit = lineTot.div(m.quantity).toDecimalPlaces(2).toFixed(2);
    content.items.push({
      product_id: m.product_id,
      product_name: m.product_name,
      quantity: m.quantity,
      unit_price: unit,
      line_total: lineTot.toFixed(2),
      unit: m.unit,
      pack_size: m.pack_size,
      original_price: m.price,
      discount_percent: bundle.saving_percent,
    });
  });
  content.total = sumTotal(content.items);

  await prisma.draftOrder.update({
    where: { draft_id: draft.draft_id },
    data: { draft_content: content as unknown as Prisma.InputJsonValue },
  });

  const itemLines = content.items.map((l) => draftLineText(l));
  return {
    ok: true,
    draftId: draft.draft_id,
    dispatchText:
      `Added the ${bundle.bundle_name}! 🎁 Your order:\n${itemLines.join("\n")}\n` +
      `Total: Rs. ${content.total}\n\nOrder ref: ${orderRef(draft.draft_id)}\n\n` +
      `Reply YES to confirm, or tell me any changes.`,
  };
}

/**
 * Merge a set of Phase-C matches INTO an existing PENDING draft (Module 5 — an
 * image sent while a draft is awaiting confirmation, OR a text follow-up that names
 * more items like "aur 5kg atta bhi" → add to the SAME draft, don't start a new
 * one). Same partial-stock policy as createDraftForMatches: an in-stock matched
 * item is added, out-of-stock / insufficient / unmatched items are flagged in the
 * reply and never silently added. Stock is validated against the resulting
 * quantity; the confirm-time finalizeDraft re-checks atomically. Fires the FE-10
 * unavailable-demand notification like the new-draft path.
 *
 * `existingQtyMode` controls what happens when a product is ALREADY a line:
 *   - "add" (default): bump the line by the new quantity ("aur 1 sugar bhi", or an
 *     image showing more of the same) — the additive intent.
 *   - "set": replace the line's quantity with the stated amount ("make it 2 sugar")
 *     — a quantity change, not a top-up.
 * A product not yet in the draft is always appended, regardless of mode.
 * Returns the refreshed order summary (for re-confirmation) and which products changed.
 */
export async function addMatchesToExistingDraft(
  retailerId: string,
  draft: DraftOrder,
  matches: MentionMatch[],
  opts: { existingQtyMode?: "add" | "set" } = {},
): Promise<{ dispatchText: string; draftId: string; addedProductIds: string[] }> {
  const existingQtyMode = opts.existingQtyMode ?? "add";
  const content = draft.draft_content as unknown as DraftContent;
  const problems: string[] = [];
  const addedProductIds: string[] = [];
  const unavailable: UnavailableDemandItem[] = [];

  for (const mm of matches) {
    // Unit/pack mismatch → inform what's available; don't add, don't flag as OOS.
    if (mm.status === "matched" && mm.product && mm.unit_issue) {
      problems.push(problemLine(mm));
      continue;
    }
    if (mm.status === "matched" && mm.product && mm.quantity >= 1) {
      const existing = content.items.find(
        (l) => l.product_id === mm.product!.product_id,
      );
      // "add" → existing + new; "set" → just the new quantity. New product → its own qty.
      const combined = existing
        ? existingQtyMode === "set"
          ? mm.quantity
          : existing.quantity + mm.quantity
        : mm.quantity;
      if (mm.product.stock_quantity >= combined) {
        if (existing) {
          existing.quantity = combined;
          existing.line_total = lineTotal(existing.unit_price, combined);
        } else {
          content.items.push({
            product_id: mm.product.product_id,
            product_name: mm.product.product_name,
            quantity: mm.quantity,
            unit_price: mm.product.price,
            line_total: lineTotal(mm.product.price, mm.quantity),
            unit: mm.product.unit,
            pack_size: mm.product.pack_size,
            original_price: mm.product.original_price,
            discount_percent: mm.product.discount_percent,
          });
        }
        addedProductIds.push(mm.product.product_id);
        continue;
      }
    }
    // Not added — flag it (and record matched-but-unavailable demand for FE-10).
    problems.push(problemLine(mm));
    if (mm.status === "matched" && mm.product) {
      unavailable.push({
        product_id: mm.product.product_id,
        product_name: mm.product.product_name,
        requested: mm.quantity,
        available: mm.product.stock_quantity,
      });
    }
  }

  if (unavailable.length > 0) {
    await notifyUnavailableDemand(retailerId, unavailable);
  }

  // Only write when something actually changed (nothing added → draft untouched).
  if (addedProductIds.length > 0) {
    content.total = sumTotal(content.items);
    // `draft` came from findPendingDraft (retailer-scoped) so keying by id is safe.
    void retailerId;
    await prisma.draftOrder.update({
      where: { draft_id: draft.draft_id },
      data: { draft_content: content as unknown as Prisma.InputJsonValue },
    });
  }

  return {
    draftId: draft.draft_id,
    addedProductIds,
    dispatchText: composeDispatchText(content, problems, "", orderRef(draft.draft_id)),
  };
}

/**
 * Remove one or more product lines from a PENDING draft (Module 5 — "remove sugar"
 * / "sugar hata do" / partial "cancel the atta"). Reuses the SAME draft (id + order
 * ref unchanged), recomputes the total. When it empties the order it cancels the
 * draft and returns `emptied:true` (the caller closes the session); otherwise it
 * returns the refreshed summary (prefixed "Removed X.") + the remaining lines.
 * Only the products in `productIds` are dropped; unknown ids are ignored.
 */
export async function removeLinesFromDraft(
  retailerId: string,
  draft: DraftOrder,
  productIds: string[],
): Promise<{
  dispatchText: string;
  draftId: string;
  removedProductIds: string[];
  emptied: boolean;
  remaining: DraftLine[];
}> {
  const content = draft.draft_content as unknown as DraftContent;
  const toRemove = new Set(productIds);
  const removedLines = content.items.filter((l) => toRemove.has(l.product_id));
  const removedNames = removedLines.map((l) =>
    displayProductName(l.product_name, l.unit, l.pack_size),
  );
  content.items = content.items.filter((l) => !toRemove.has(l.product_id));

  if (content.items.length === 0) {
    // Nothing left — cancel the draft (the caller closes the session).
    await setDraftStatus(retailerId, draft.draft_id, DraftStatus.CANCELLED);
    return {
      draftId: draft.draft_id,
      removedProductIds: removedLines.map((l) => l.product_id),
      emptied: true,
      remaining: [],
      dispatchText: "",
    };
  }

  content.total = sumTotal(content.items);
  // `draft` came from findPendingDraft (retailer-scoped) so keying by id is safe.
  void retailerId;
  await prisma.draftOrder.update({
    where: { draft_id: draft.draft_id },
    data: { draft_content: content as unknown as Prisma.InputJsonValue },
  });
  const note = removedNames.length ? `Removed ${removedNames.join(", ")}.\n\n` : "";
  return {
    draftId: draft.draft_id,
    removedProductIds: removedLines.map((l) => l.product_id),
    emptied: false,
    remaining: content.items,
    dispatchText: note + composeDispatchText(content, [], "", orderRef(draft.draft_id)),
  };
}

/** Confirmation message sent after a successful finalization (FR-49). `ref` is the
 *  same order reference shown at confirmation time, so it tracks end-to-end. */
export function composeConfirmationText(content: DraftContent, ref = ""): string {
  return (
    `Order confirmed! ✅\n` +
    (ref ? `Order ref: ${ref}\n` : "") +
    content.items.map((l) => draftLineText(l, false)).join("\n") +
    `\nTotal: Rs. ${content.total}\nThank you — we'll be in touch shortly.`
  );
}

/** Flip a draft to a terminal non-confirmed status (CANCELLED/EXPIRED). Tenant-scoped. */
export function setDraftStatus(
  retailerId: string,
  draftId: string,
  status: DraftStatus,
) {
  return prisma.draftOrder.updateMany({
    where: { draft_id: draftId, retailer_id: retailerId, draft_status: DraftStatus.PENDING },
    data: { draft_status: status },
  });
}

// Sentinels for the finalization transaction control flow.
class AlreadyFinalized extends Error {}
/**
 * Thrown inside createConfirmedOrderTx when a line's stock no longer covers the
 * quantity, to roll the whole transaction back. Exported so the Module 4 manual-
 * order path can distinguish a lost stock race (→ 409) from a real error.
 */
export class InsufficientStockError extends Error {}

/** True if `err` is the insufficient-stock rollback sentinel (across module edges). */
export function isInsufficientStockError(err: unknown): boolean {
  return err instanceof InsufficientStockError;
}

function isUniqueViolation(err: unknown): boolean {
  return (
    typeof err === "object" &&
    err !== null &&
    "code" in err &&
    (err as { code?: string }).code === "P2002"
  );
}

export interface OrderLineInput {
  product_id: string;
  quantity: number;
  unit_price: string;
  line_total: string;
}

export interface CreateOrderTxParams {
  originChannel: MessagePlatform;
  total: string;
  items: OrderLineInput[];
  // Null for a manually-created order (Module 4 FE-6); set for agent orders.
  customerId?: string | null;
  sessionId?: string | null;
  draftId?: string | null;
}

/**
 * Create a CONFIRMED Order + its OrderItems and deduct each line's stock through
 * the shared ledgered path (SALE / ORDER / order_id), INSIDE the caller's
 * transaction — so the whole thing is atomic and low-stock notifications still
 * fire.
 *
 * Race guard (SRS FR-48 / Algorithm 4 / BR-23): stock is deducted FIRST, before
 * the Order row exists, with applyStockChangeTx's conditional atomic update
 * (`... WHERE stock_quantity >= q`). If two customers confirm the last unit at
 * once, the first takes the row's write lock and succeeds; the second's update
 * matches 0 rows → InsufficientStockError → its whole transaction rolls back
 * (its draft stays PENDING) and the caller falls back to re-drafting the still-
 * available items. Deducting before inserting the Order/OrderItems matters: the
 * OrderItem → Product FK check takes a shared lock on the product row, and two
 * transactions holding that shared lock and then both requesting the write lock
 * deadlock (P2034) instead of resolving cleanly. Lines are processed in
 * product_id order so multi-item orders always lock rows in the same order.
 * The order_id is pre-generated so the SALE ledger rows can reference it.
 *
 * The single place an Order row is created. Shared by Module 5 Phase D's
 * finalizeDraft (draft-backed order) and Module 4's manual order (customer /
 * session / draft all null, origin_channel = DIRECT) so both go through the exact
 * same atomic + ledgered path rather than duplicating it.
 */
export async function createConfirmedOrderTx(
  tx: Prisma.TransactionClient,
  retailerId: string,
  params: CreateOrderTxParams,
): Promise<string> {
  const orderId = randomUUID();

  const byProduct = [...params.items].sort((a, b) => a.product_id.localeCompare(b.product_id));
  for (const line of byProduct) {
    const p = await tx.product.findFirst({
      where: { product_id: line.product_id, retailer_id: retailerId },
    });
    if (!p || !p.is_active) throw new InsufficientStockError();
    try {
      await applyStockChangeTx(tx, retailerId, p, {
        change_type: StockChangeType.SALE,
        quantity_changed: -line.quantity,
        reference_type: ReferenceType.ORDER,
        reference_id: orderId,
      });
    } catch (err) {
      if (err instanceof StockConflictError) throw new InsufficientStockError();
      throw err;
    }
  }

  const created = await tx.order.create({
    data: {
      order_id: orderId,
      retailer_id: retailerId,
      customer_id: params.customerId ?? null,
      session_id: params.sessionId ?? null,
      draft_id: params.draftId ?? null,
      order_status: OrderStatus.CONFIRMED,
      origin_channel: params.originChannel,
      total_amount: params.total,
      order_items: {
        create: params.items.map((l) => ({
          product_id: l.product_id,
          quantity: l.quantity,
          unit_price: l.unit_price,
          line_total: l.line_total,
        })),
      },
    },
    select: { order_id: true },
  });
  return created.order_id;
}

export type FinalizeResult =
  | { status: "finalized"; orderId: string; total: string; content: DraftContent }
  | { status: "noop" } // draft missing / not PENDING / already finalized (idempotent)
  | { status: "restock_needed" }; // stock dropped below the draft since drafting

/**
 * Finalize a PENDING draft into a confirmed Order (FR-47/48/51/52), atomically.
 *
 * Re-validates stock at confirm time (it may have dropped since drafting). If a
 * line is no longer covered, does NOT finalize — returns `restock_needed` so the
 * caller re-drafts the still-available subset. Otherwise, in ONE transaction:
 * flip draft → CONFIRMED, create Order (CONFIRMED, origin_channel = customer's
 * platform) + OrderItems, and deduct each line's stock through the shared
 * ledgered path (SALE / ORDER / order_id) so low-stock notifications still fire.
 * Any failure rolls the whole thing back.
 *
 * Idempotent (mirrors the is_processed pattern): a second CONFIRM on an already-
 * finalized draft is a no-op, guarded by the PENDING-status check AND the unique
 * Order.draft_id (a concurrent double-finalize hits P2002 and resolves to noop).
 */
export async function finalizeDraft(
  retailerId: string,
  draftId: string,
): Promise<FinalizeResult> {
  const draft = await prisma.draftOrder.findFirst({
    where: { draft_id: draftId, retailer_id: retailerId },
  });
  if (!draft || draft.draft_status !== DraftStatus.PENDING) return { status: "noop" };
  if (draft.expires_at <= new Date()) return { status: "noop" };

  const content = draft.draft_content as unknown as DraftContent;

  // Pre-check stock (non-tx) to decide finalize vs re-draft; the tx re-checks
  // authoritatively as the race guard.
  for (const line of content.items) {
    const p = await prisma.product.findFirst({
      where: { product_id: line.product_id, retailer_id: retailerId, is_active: true },
      select: { stock_quantity: true },
    });
    if (!p || p.stock_quantity < line.quantity) return { status: "restock_needed" };
  }

  const customer = await prisma.customer.findUnique({
    where: { customer_id: draft.customer_id },
    select: { platform: true },
  });
  if (!customer) return { status: "noop" };

  try {
    const order = await prisma.$transaction(async (tx) => {
      const fresh = await tx.draftOrder.findUnique({ where: { draft_id: draftId } });
      if (!fresh || fresh.draft_status !== DraftStatus.PENDING) {
        throw new AlreadyFinalized();
      }
      await tx.draftOrder.update({
        where: { draft_id: draftId },
        data: { draft_status: DraftStatus.CONFIRMED },
      });

      // Shared atomic + ledgered create (identical path as manual orders).
      const orderId = await createConfirmedOrderTx(tx, retailerId, {
        originChannel: customer.platform,
        total: content.total,
        items: content.items,
        customerId: draft.customer_id,
        sessionId: draft.session_id,
        draftId,
      });
      return { order_id: orderId };
    });
    return {
      status: "finalized",
      orderId: order.order_id,
      total: content.total,
      content,
    };
  } catch (err) {
    if (err instanceof AlreadyFinalized || isUniqueViolation(err)) {
      return { status: "noop" };
    }
    if (err instanceof InsufficientStockError) {
      return { status: "restock_needed" }; // lost a race; caller re-drafts
    }
    throw err;
  }
}

/**
 * On a confirm-time stock shortfall: supersede the old draft (→ CANCELLED) and
 * build a fresh PENDING draft from only the currently-coverable lines, with an
 * updated confirmation request. Returns newDraftId=null when nothing is left.
 */
export async function supersedeAndRedraftAvailable(
  retailerId: string,
  oldDraft: DraftOrder,
): Promise<{ dispatchText: string; newDraftId: string | null }> {
  const content = oldDraft.draft_content as unknown as DraftContent;
  const lines: DraftLine[] = [];
  const dropped: string[] = [];

  for (const line of content.items) {
    const p = await prisma.product.findFirst({
      where: { product_id: line.product_id, retailer_id: retailerId, is_active: true },
      select: {
        product_id: true, product_name: true, price: true, stock_quantity: true,
        discount_percent: true, discounted_price: true, discount_expires_at: true,
      },
    });
    if (p && p.stock_quantity >= line.quantity) {
      // Re-price at the CURRENT effective price (a live discount still applies).
      const live = isDiscountLive(p);
      const unit = effectivePrice(p).toString();
      lines.push({
        product_id: p.product_id,
        product_name: p.product_name,
        quantity: line.quantity,
        unit_price: unit,
        line_total: lineTotal(unit, line.quantity),
        original_price: p.price.toString(),
        discount_percent: live && p.discount_percent != null ? Number(p.discount_percent) : null,
      });
    } else {
      dropped.push(
        `• ${line.product_name} — no longer available in that quantity (${p?.stock_quantity ?? 0} left).`,
      );
    }
  }

  await setDraftStatus(retailerId, oldDraft.draft_id, DraftStatus.CANCELLED);

  if (lines.length === 0) {
    return {
      newDraftId: null,
      dispatchText: `Sorry — stock changed and none of your items are available now:\n${dropped.join("\n")}\nPlease start a new order.`,
    };
  }

  const newContent: DraftContent = { items: lines, total: sumTotal(lines) };
  const newDraft = await prisma.draftOrder.create({
    data: {
      retailer_id: retailerId,
      customer_id: oldDraft.customer_id,
      session_id: oldDraft.session_id,
      draft_status: DraftStatus.PENDING,
      draft_content: newContent as unknown as Prisma.InputJsonValue,
      expires_at: await draftExpiresAt(retailerId),
    },
    select: { draft_id: true },
  });

  let text =
    `Stock changed since your draft, so I've updated it:\n` +
    lines
      .map((l) => `• ${l.quantity} × ${l.product_name} @ Rs. ${l.unit_price} = Rs. ${l.line_total}`)
      .join("\n") +
    `\nTotal: Rs. ${newContent.total}`;
  if (dropped.length) text += `\n\nRemoved:\n${dropped.join("\n")}`;
  text += `\n\nOrder ref: ${orderRef(newDraft.draft_id)}\n\nReply YES to confirm.`;

  return { dispatchText: text, newDraftId: newDraft.draft_id };
}

export interface CancelledOrderInfo {
  orderId: string;
  ref: string;
  total: string;
  itemCount: number;
  firstProductId: string | null;
}
export type CancelOrderResult =
  | { status: "cancelled"; order: CancelledOrderInfo }
  | { status: "noop" }; // order missing / not CONFIRMED (already cancelled/completed)

/**
 * Reverse a CONFIRMED order (Module 5 post-order cancellation, within the
 * retailer's `cancellation_window_hours`). In ONE transaction: flip the order to
 * CANCELLED and restore every line's stock through the SAME ledgered path used to
 * deduct it (a RETURN entry per item, reference ORDER / order_id) so the stock
 * ledger stays the audit trail. Idempotent: a second cancel (order no longer
 * CONFIRMED) is a no-op, so stock is never double-restored. Tenant-scoped by
 * retailer_id. A product deleted since the order is skipped for the stock restore
 * (its line stays on the cancelled order for history).
 */
export async function cancelConfirmedOrder(
  retailerId: string,
  orderId: string,
): Promise<CancelOrderResult> {
  return prisma.$transaction(async (tx) => {
    const order = await tx.order.findFirst({
      where: { order_id: orderId, retailer_id: retailerId },
      include: { order_items: true },
    });
    if (!order || order.order_status !== OrderStatus.CONFIRMED) {
      return { status: "noop" };
    }

    await tx.order.update({
      where: { order_id: orderId },
      data: { order_status: OrderStatus.CANCELLED },
    });

    for (const item of order.order_items) {
      const product = await tx.product.findFirst({
        where: { product_id: item.product_id, retailer_id: retailerId },
      });
      if (!product) continue; // product deleted since the order — skip restore
      await applyStockChangeTx(tx, retailerId, product, {
        change_type: StockChangeType.RETURN,
        quantity_changed: item.quantity, // positive → add the stock back
        reference_type: ReferenceType.ORDER,
        reference_id: orderId,
      });
    }

    return {
      status: "cancelled",
      order: {
        orderId: order.order_id,
        ref: orderRef(order.draft_id ?? order.order_id),
        total: order.total_amount.toString(),
        itemCount: order.order_items.length,
        firstProductId: order.order_items[0]?.product_id ?? null,
      },
    };
  });
}
