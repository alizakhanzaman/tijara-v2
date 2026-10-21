import { BundleSource } from "../../../generated/prisma/enums.ts";
import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";
import type {
  AddBundleItemInput,
  CreateBundleInput,
  UpdateBundleInput,
} from "./bundle.validators.ts";

/**
 * Module 8 — manual bundle management. Bundles are retailer-scoped and follow the
 * platform soft-delete convention (DELETE flips is_active=false; a separate
 * reactivate finds inactive rows). Bundles reference products (via BundleItem)
 * that carry order/stock history, so hard deletion is avoided.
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

/**
 * Fetch an active bundle owned by the retailer, with its items. 404 (never 403)
 * when it doesn't exist, belongs to another retailer, or is soft-deleted — so
 * another tenant's data is never confirmed.
 */
export async function getOwnedBundleOr404(retailerId: string, bundleId: string) {
  const bundle = await prisma.bundle.findFirst({
    where: { bundle_id: bundleId, retailer_id: retailerId, is_active: true },
    include: bundleWithItems,
  });
  if (!bundle) {
    throw new AppError("Bundle not found", 404);
  }
  return bundle;
}

/**
 * List the retailer's active bundles. This includes MANUAL bundles and any
 * AI_GENERATED ones the retailer has *approved* (approval sets is_active=true);
 * pending AI suggestions (AI_GENERATED + inactive) are excluded here and listed
 * by GET /bundles/suggestions instead.
 */
export async function listBundles(retailerId: string) {
  const bundles = await prisma.bundle.findMany({
    where: { retailer_id: retailerId, is_active: true },
    include: bundleWithItems,
    orderBy: { created_at: "desc" },
  });
  return { bundles };
}

export async function getBundle(retailerId: string, bundleId: string) {
  return getOwnedBundleOr404(retailerId, bundleId);
}

/**
 * Assert every product id belongs to the retailer and is active. Returns 404 for
 * any id that isn't the retailer's own active product (never confirms another
 * tenant's product). Used when building/extending a bundle.
 */
async function assertOwnedActiveProducts(retailerId: string, productIds: string[]) {
  const found = await prisma.product.findMany({
    where: { product_id: { in: productIds }, retailer_id: retailerId, is_active: true },
    select: { product_id: true },
  });
  if (found.length !== productIds.length) {
    throw new AppError("One or more products not found", 404);
  }
}

/** Create a manual bundle and its item links atomically (source = MANUAL). */
export async function createBundle(retailerId: string, input: CreateBundleInput) {
  await assertOwnedActiveProducts(
    retailerId,
    input.items.map((i) => i.product_id),
  );

  const bundle = await prisma.bundle.create({
    data: {
      retailer_id: retailerId,
      bundle_name: input.bundle_name,
      bundle_price: input.bundle_price,
      source: BundleSource.MANUAL,
      bundle_items: {
        create: input.items.map((i) => ({
          product_id: i.product_id,
          quantity: i.quantity,
        })),
      },
    },
    include: bundleWithItems,
  });
  return bundle;
}

export async function updateBundle(
  retailerId: string,
  bundleId: string,
  input: UpdateBundleInput,
) {
  await getOwnedBundleOr404(retailerId, bundleId);
  return prisma.bundle.update({
    where: { bundle_id: bundleId },
    data: input,
    include: bundleWithItems,
  });
}

/** Soft-delete (deactivate) a bundle. Items are kept for audit. */
export async function deactivateBundle(retailerId: string, bundleId: string) {
  await getOwnedBundleOr404(retailerId, bundleId);
  return prisma.bundle.update({
    where: { bundle_id: bundleId },
    data: { is_active: false },
    include: bundleWithItems,
  });
}

/**
 * Reactivate a soft-deleted bundle. Scopes by (bundle_id, retailer_id) WITHOUT
 * the active filter so it can find deactivated rows (mirrors vendor/product).
 */
export async function reactivateBundle(retailerId: string, bundleId: string) {
  const bundle = await prisma.bundle.findFirst({
    where: { bundle_id: bundleId, retailer_id: retailerId },
  });
  if (!bundle) {
    throw new AppError("Bundle not found", 404);
  }
  return prisma.bundle.update({
    where: { bundle_id: bundleId },
    data: { is_active: true },
    include: bundleWithItems,
  });
}

export async function listBundleItems(retailerId: string, bundleId: string) {
  await getOwnedBundleOr404(retailerId, bundleId);
  const items = await prisma.bundleItem.findMany({
    where: { bundle_id: bundleId },
    include: { product: { select: productSummarySelect } },
  });
  return { items };
}

/**
 * Add a product to an existing bundle. The product must be the retailer's own
 * active product (404 otherwise). One row per (bundle, product) — a duplicate is
 * rejected with 409 (the schema has no unique constraint; enforced here, matching
 * the vendor-product link rule).
 */
export async function addBundleItem(
  retailerId: string,
  bundleId: string,
  input: AddBundleItemInput,
) {
  await getOwnedBundleOr404(retailerId, bundleId);
  await assertOwnedActiveProducts(retailerId, [input.product_id]);

  const duplicate = await prisma.bundleItem.findFirst({
    where: { bundle_id: bundleId, product_id: input.product_id },
  });
  if (duplicate) {
    throw new AppError("This product is already in the bundle", 409);
  }

  await prisma.bundleItem.create({
    data: {
      bundle_id: bundleId,
      product_id: input.product_id,
      quantity: input.quantity,
    },
  });
  // Return the refreshed bundle so the caller sees the full item list.
  return getOwnedBundleOr404(retailerId, bundleId);
}

/**
 * Remove a product from a bundle. A bundle must keep at least one product, so
 * removing the last item is rejected (400) — deactivate the whole bundle instead.
 */
export async function removeBundleItem(
  retailerId: string,
  bundleId: string,
  itemId: string,
) {
  await getOwnedBundleOr404(retailerId, bundleId);
  const item = await prisma.bundleItem.findFirst({
    where: { bundle_item_id: itemId, bundle_id: bundleId },
  });
  if (!item) {
    throw new AppError("Bundle item not found", 404);
  }
  const count = await prisma.bundleItem.count({ where: { bundle_id: bundleId } });
  if (count <= 1) {
    throw new AppError(
      "A bundle must contain at least one product; deactivate the bundle instead",
      400,
    );
  }
  await prisma.bundleItem.delete({ where: { bundle_item_id: itemId } });
  return getOwnedBundleOr404(retailerId, bundleId);
}
