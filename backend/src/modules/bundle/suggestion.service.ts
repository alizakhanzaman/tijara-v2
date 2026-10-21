import { Prisma } from "../../../generated/prisma/client.ts";
import { BundleSource, OrderStatus } from "../../../generated/prisma/enums.ts";
import { env } from "../../config/env.ts";
import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";
import { suggestBundles } from "./bundle.aiClient.ts";
import type { GenerateSuggestionsInput } from "./bundle.validators.ts";

/**
 * Module 8 Part 2 — AI-suggested bundles from co-purchase patterns.
 *
 * Node owns the data and tenant scoping: it builds one basket (set of product
 * ids) per CONFIRMED order, hands the anonymised baskets to the ai-service's
 * Apriori miner, and persists the returned combinations as Bundle rows.
 *
 * Default state = is_active=false (pending review). An AI suggestion is NOT a
 * live offer until the retailer approves it — approving flips is_active=true (so
 * it then shows up in GET /bundles like any manual bundle); rejecting hard-deletes
 * the suggestion (it never had order history to protect, unlike a manual bundle,
 * so the soft-delete rationale doesn't apply and we keep the pending list clean).
 */

const productSummarySelect = {
  product_id: true,
  product_name: true,
  sku: true,
  price: true,
  is_active: true,
} as const;

const bundleWithItems = {
  bundle_items: {
    include: { product: { select: productSummarySelect } },
  },
} as const;

function round2(n: number): number {
  return Math.round(n * 100) / 100;
}

/** A stable signature for a set of product ids, so we can dedupe by membership. */
function productSetKey(ids: string[]): string {
  return [...new Set(ids)].sort().join("|");
}

/**
 * Build co-purchase baskets from the retailer's CONFIRMED orders. Confirmed-only
 * mirrors the analytics convention (Module 6) — draft/cancelled orders aren't
 * real purchases and would pollute the signal. Each basket is the distinct set of
 * products in one order.
 */
async function loadTransactions(
  retailerId: string,
  lookbackDays: number,
): Promise<string[][]> {
  const since = new Date(Date.now() - lookbackDays * 24 * 60 * 60 * 1000);
  const orders = await prisma.order.findMany({
    where: {
      retailer_id: retailerId,
      order_status: OrderStatus.CONFIRMED,
      created_at: { gte: since },
    },
    select: { order_items: { select: { product_id: true } } },
  });
  return orders.map((o) => [...new Set(o.order_items.map((i) => i.product_id))]);
}

export async function generateSuggestions(
  retailerId: string,
  input: GenerateSuggestionsInput,
) {
  const lookbackDays = input.lookback_days ?? env.BUNDLE_LOOKBACK_DAYS;
  const transactions = await loadTransactions(retailerId, lookbackDays);

  const result = await suggestBundles({
    retailer_id: retailerId,
    transactions,
    min_orders: input.min_orders,
    min_support: input.min_support,
    min_confidence: input.min_confidence,
    min_lift: input.min_lift,
    max_suggestions: input.max_suggestions,
    max_bundle_size: input.max_bundle_size,
  });

  if (!result.sufficient_data) {
    return {
      sufficient_data: false as const,
      reason: result.reason ?? "Not enough order history to suggest bundles yet.",
      transaction_count: result.transaction_count,
      lookback_days: lookbackDays,
      created: [],
      skipped: 0,
    };
  }

  // Existing membership signatures (active manual/AI bundles + still-pending AI
  // suggestions) so re-running generation doesn't create duplicates.
  const existing = await prisma.bundle.findMany({
    where: { retailer_id: retailerId },
    include: { bundle_items: { select: { product_id: true } } },
  });
  const existingKeys = new Set(
    existing.map((b) => productSetKey(b.bundle_items.map((i) => i.product_id))),
  );

  const created: unknown[] = [];
  let skipped = 0;

  for (const s of result.bundles) {
    const key = productSetKey(s.product_ids);
    if (existingKeys.has(key)) {
      skipped += 1;
      continue;
    }

    // Members must still be the retailer's own ACTIVE products — a product may
    // have been deactivated since the orders that formed this pattern. Skip the
    // suggestion if any member is gone (can't offer a bundle of dead products).
    const products = await prisma.product.findMany({
      where: {
        product_id: { in: s.product_ids },
        retailer_id: retailerId,
        is_active: true,
      },
      select: { product_id: true, product_name: true, price: true },
    });
    if (products.length !== s.product_ids.length) {
      skipped += 1;
      continue;
    }

    const total = products.reduce((sum, p) => sum + Number(p.price), 0);
    const bundlePrice = round2(total * (1 - env.AI_BUNDLE_DISCOUNT));
    const names = products.map((p) => p.product_name);
    const bundleName = `${names.join(" + ")} Bundle`.slice(0, 150);

    const aiMetadata = {
      method: "apriori",
      support: s.support,
      confidence: s.confidence,
      lift: s.lift,
      size: s.size,
      order_count: s.order_count,
      discount_pct: round2(env.AI_BUNDLE_DISCOUNT * 100),
      full_price: round2(total),
      member_product_ids: s.product_ids,
      generated_at: new Date().toISOString(),
    };

    const bundle = await prisma.bundle.create({
      data: {
        retailer_id: retailerId,
        bundle_name: bundleName,
        bundle_price: bundlePrice,
        source: BundleSource.AI_GENERATED,
        is_active: false, // pending retailer review
        ai_metadata: aiMetadata as unknown as Prisma.InputJsonValue,
        bundle_items: {
          create: s.product_ids.map((pid) => ({ product_id: pid, quantity: 1 })),
        },
      },
      include: bundleWithItems,
    });
    created.push(bundle);
    existingKeys.add(key); // guard against duplicates within this same run
  }

  return {
    sufficient_data: true as const,
    transaction_count: result.transaction_count,
    multi_item_transaction_count: result.multi_item_transaction_count,
    lookback_days: lookbackDays,
    analyzed: result.bundles.length,
    created,
    skipped,
  };
}

/** List AI-generated bundles pending retailer review (AI_GENERATED + inactive). */
export async function listSuggestions(retailerId: string) {
  const suggestions = await prisma.bundle.findMany({
    where: {
      retailer_id: retailerId,
      source: BundleSource.AI_GENERATED,
      is_active: false,
    },
    include: bundleWithItems,
    orderBy: { created_at: "desc" },
  });
  return { suggestions };
}

/**
 * Find a pending AI suggestion owned by the retailer (AI_GENERATED + inactive).
 * 404 for anything else — a manual bundle, an already-approved one, another
 * tenant's, or a non-existent id.
 */
async function getPendingSuggestionOr404(retailerId: string, bundleId: string) {
  const bundle = await prisma.bundle.findFirst({
    where: {
      bundle_id: bundleId,
      retailer_id: retailerId,
      source: BundleSource.AI_GENERATED,
      is_active: false,
    },
  });
  if (!bundle) {
    throw new AppError("Bundle suggestion not found", 404);
  }
  return bundle;
}

/** Approve a suggestion → activate it as a real bundle (is_active=true). */
export async function approveSuggestion(retailerId: string, bundleId: string) {
  await getPendingSuggestionOr404(retailerId, bundleId);
  return prisma.bundle.update({
    where: { bundle_id: bundleId },
    data: { is_active: true },
    include: bundleWithItems,
  });
}

/**
 * Reject a suggestion → hard-delete it (and its items). Safe because an
 * unapproved AI suggestion was never a live offer and is referenced by no order,
 * so there's no history to preserve; this also keeps the pending list clean.
 */
export async function rejectSuggestion(retailerId: string, bundleId: string) {
  const bundle = await getPendingSuggestionOr404(retailerId, bundleId);
  await prisma.$transaction([
    prisma.bundleItem.deleteMany({ where: { bundle_id: bundle.bundle_id } }),
    prisma.bundle.delete({ where: { bundle_id: bundle.bundle_id } }),
  ]);
  return { bundle_id: bundle.bundle_id };
}
