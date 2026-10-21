import { Prisma } from "../../../generated/prisma/client.ts";
import {
  ReferenceType,
  StockChangeType,
} from "../../../generated/prisma/enums.ts";
import { extensionForMime } from "../../middleware/upload.ts";
import { prisma } from "../../lib/prisma.ts";
import { storage } from "../../lib/storage/index.ts";
import { AppError } from "../../utils/AppError.ts";
import { generateKeywordsSafe, markIndexStale } from "./keyword.service.ts";
import { revertExpiredDiscounts } from "./pricing.ts";
import type {
  AddVariantInput,
  CreateProductInput,
  ListProductsQuery,
  UpdateProductInput,
  VariantAttributeInput,
  VariantChildInput,
} from "./product.validators.ts";

// ---------------------------------------------------------------------------
// Product variants (Module 4) — helpers
// ---------------------------------------------------------------------------

type StoredAttribute = { name: string; values: string[] };
type VariantValues = Record<string, string>;

/** Reads the parent's stored `variant_attributes` JSON back as a typed array. */
export function parseVariantAttributes(json: unknown): StoredAttribute[] {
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

/**
 * Composes a variant child's display name from the base name + its selected
 * values, ordered by the attribute declaration (e.g. `T-Shirt (Blue / M)`). This
 * denormalized name lets every existing name-based reply/marketing/forecast path
 * show a sensible label with zero downstream change; it is recomposed if the
 * parent is renamed (see updateProduct).
 */
export function composeVariantName(
  baseName: string,
  attributes: StoredAttribute[],
  values: VariantValues,
): string {
  const ordered =
    attributes.length > 0
      ? attributes.map((a) => values[a.name]).filter((v): v is string => Boolean(v))
      : Object.values(values);
  return ordered.length > 0 ? `${baseName} (${ordered.join(" / ")})` : baseName;
}

/** Stable key for a value combination, so duplicates can be detected. */
function comboKey(attributes: StoredAttribute[], values: VariantValues): string {
  const axes =
    attributes.length > 0 ? attributes.map((a) => a.name) : Object.keys(values).sort();
  return axes.map((a) => `${a}=${values[a] ?? ""}`).join("|");
}

/**
 * Validates one variant's `variant_values` against a parent's declared axes
 * (used by the add-variant path, where the axes come from the stored parent).
 * Throws 400 on any missing/unknown axis or out-of-vocabulary value.
 */
function assertVariantValuesValid(
  attributes: StoredAttribute[],
  values: VariantValues,
): void {
  const valueSets = new Map(attributes.map((a) => [a.name, new Set(a.values)] as const));
  for (const a of attributes) {
    if (!(a.name in values)) {
      throw new AppError(`Missing value for attribute "${a.name}"`, 400);
    }
  }
  for (const [key, val] of Object.entries(values)) {
    const allowed = valueSets.get(key);
    if (!allowed) {
      throw new AppError(`"${key}" is not a declared attribute of this product`, 400);
    }
    if (!allowed.has(val)) {
      throw new AppError(`"${val}" is not a declared value for "${key}"`, 400);
    }
  }
}

/**
 * Fetches a product owned by the retailer. 404 (never 403) when it doesn't exist
 * or belongs to another retailer, so another tenant's data is never confirmed.
 * Soft-deleted (is_active=false) products are treated as not found.
 */
export async function getOwnedProductOr404(
  retailerId: string,
  productId: string,
) {
  const product = await prisma.product.findFirst({
    where: { product_id: productId, retailer_id: retailerId, is_active: true },
  });
  if (!product) {
    throw new AppError("Product not found", 404);
  }
  return product;
}

export async function listProducts(
  retailerId: string,
  query: ListProductsQuery,
) {
  // Reflect any just-expired applied discounts before returning prices (Module 8).
  await revertExpiredDiscounts(retailerId);
  // Exclude variant children (parent_product_id != null) — the list shows simple
  // products + variant parents only; each parent carries a variant_count so the
  // UI can render it as a group. Children are viewed via GET /:id/variants.
  const products = await prisma.product.findMany({
    where: {
      retailer_id: retailerId,
      is_active: true,
      parent_product_id: null,
      category: query.category,
      // MySQL's default collation is case-insensitive, so `contains` matches
      // regardless of case. Full semantic/AI search arrives with the AI service.
      product_name: query.search ? { contains: query.search } : undefined,
    },
    include: {
      _count: { select: { variants: { where: { is_active: true } } } },
    },
    orderBy: { created_at: "desc" },
  });
  return products.map(({ _count, ...p }) => ({
    ...p,
    variant_count: _count.variants,
  }));
}

export async function getProduct(retailerId: string, productId: string) {
  // Reflect a just-expired discount before returning (Module 8 lazy revert).
  await revertExpiredDiscounts(retailerId);
  // Include the auto-generated keyword/synonym mapping (FE-2) so the detail view can
  // display + regenerate it. 404 (never 403) for another tenant's / inactive product.
  const product = await prisma.product.findFirst({
    where: { product_id: productId, retailer_id: retailerId, is_active: true },
    include: {
      keyword_mapping: {
        select: { keywords: true, language: true, last_updated_at: true },
      },
      // A parent's active variants; a child's parent summary (Module 4).
      variants: {
        where: { is_active: true },
        orderBy: { created_at: "asc" },
      },
      parent: {
        select: { product_id: true, product_name: true, variant_attributes: true },
      },
    },
  });
  if (!product) {
    throw new AppError("Product not found", 404);
  }
  return product;
}

/**
 * Creates a product. If it opens with stock > 0, an opening-balance StockLedger
 * row is written in the same transaction so the audit trail is complete from the
 * first unit (change_type ADJUSTMENT / reference MANUAL).
 */
export async function createProduct(
  retailerId: string,
  input: CreateProductInput,
) {
  // Variant parent path: create the (non-sellable) parent grouping row plus one
  // child Product per variant, all in one transaction.
  if (input.variants && input.variant_attributes) {
    return createVariantParent(retailerId, input, input.variants, input.variant_attributes);
  }

  let product;
  try {
    product = await prisma.$transaction(async (tx) => {
      const created = await tx.product.create({
        data: {
          retailer_id: retailerId,
          product_name: input.product_name,
          category: input.category,
          description: input.description,
          sku: input.sku,
          price: input.price,
          stock_quantity: input.stock_quantity,
          low_stock_threshold: input.low_stock_threshold,
          unit: input.unit ?? "unit",
          pack_size: input.pack_size ?? 1,
          image_url: input.image_url ?? null,
        },
      });

      if (input.stock_quantity > 0) {
        await tx.stockLedger.create({
          data: {
            product_id: created.product_id,
            retailer_id: retailerId,
            change_type: StockChangeType.ADJUSTMENT,
            quantity_changed: input.stock_quantity,
            reference_type: ReferenceType.MANUAL,
          },
        });
      }

      return created;
    });
  } catch (err) {
    if (isUniqueConstraintError(err)) {
      throw new AppError("A product with this SKU already exists", 409);
    }
    throw err;
  }

  // Module 5 Phase C: auto-generate keyword mappings (fire-and-forget, non-blocking
  // — a Gemini failure must not fail the create; retailer can regenerate manually).
  void generateKeywordsSafe(retailerId, product.product_id);
  return product;
}

/**
 * Creates a variant parent + its child variants atomically. The parent is a
 * non-sellable grouping row (is_variant_parent, stock 0) holding the axis
 * definitions; each child is a real Product with its own SKU/price/stock and a
 * composed display name. Only the parent gets keyword generation — children are
 * excluded from the agent's matching candidate set (they are reached through
 * variant resolution), so generating keywords for them would be wasted Gemini
 * calls. Returns the parent with its variants included.
 */
async function createVariantParent(
  retailerId: string,
  input: CreateProductInput,
  variants: VariantChildInput[],
  attributes: VariantAttributeInput[],
) {
  let parentId: string;
  try {
    parentId = await prisma.$transaction(async (tx) => {
      const parent = await tx.product.create({
        data: {
          retailer_id: retailerId,
          product_name: input.product_name,
          category: input.category,
          description: input.description,
          sku: input.sku,
          // A parent is not directly sellable — it has no price/stock of its own.
          price: 0,
          stock_quantity: 0,
          low_stock_threshold: 0,
          unit: input.unit ?? "unit",
          pack_size: input.pack_size ?? 1,
          image_url: input.image_url ?? null,
          is_variant_parent: true,
          variant_attributes: attributes as unknown as Prisma.InputJsonValue,
        },
      });

      for (const v of variants) {
        await createChildVariantTx(tx, retailerId, {
          parentId: parent.product_id,
          baseName: input.product_name,
          category: input.category,
          description: input.description,
          attributes,
          variant: v,
        });
      }
      return parent.product_id;
    });
  } catch (err) {
    if (isUniqueConstraintError(err)) {
      throw new AppError("A product with this SKU already exists", 409);
    }
    throw err;
  }

  // Only the parent is indexed/keyworded (children are reached via resolution).
  void generateKeywordsSafe(retailerId, parentId);
  return getProduct(retailerId, parentId);
}

/**
 * Creates one child variant Product inside a caller-supplied transaction, with a
 * composed display name and (if it opens with stock) an opening-balance ledger
 * row — the same convention as a simple product's create.
 */
async function createChildVariantTx(
  tx: Prisma.TransactionClient,
  retailerId: string,
  params: {
    parentId: string;
    baseName: string;
    category: string;
    description: string;
    attributes: StoredAttribute[];
    variant: VariantChildInput;
  },
) {
  const { variant } = params;
  const child = await tx.product.create({
    data: {
      retailer_id: retailerId,
      product_name: composeVariantName(
        params.baseName,
        params.attributes,
        variant.variant_values,
      ),
      category: params.category,
      description: params.description,
      sku: variant.sku,
      price: variant.price,
      stock_quantity: variant.stock_quantity,
      low_stock_threshold: variant.low_stock_threshold,
      unit: variant.unit ?? "unit",
      pack_size: variant.pack_size ?? 1,
      image_url: variant.image_url ?? null,
      parent_product_id: params.parentId,
      variant_values: variant.variant_values as unknown as Prisma.InputJsonValue,
    },
  });

  if (variant.stock_quantity > 0) {
    await tx.stockLedger.create({
      data: {
        product_id: child.product_id,
        retailer_id: retailerId,
        change_type: StockChangeType.ADJUSTMENT,
        quantity_changed: variant.stock_quantity,
        reference_type: ReferenceType.MANUAL,
      },
    });
  }
  return child;
}

/**
 * Adds one variant to an existing parent. Validates the values against the
 * parent's stored axes and rejects a duplicate combination (409). Returns the
 * new child.
 */
export async function addVariant(
  retailerId: string,
  parentId: string,
  input: AddVariantInput,
) {
  const parent = await getOwnedProductOr404(retailerId, parentId);
  if (!parent.is_variant_parent) {
    throw new AppError("This product does not have variants", 400);
  }
  const attributes = parseVariantAttributes(parent.variant_attributes);
  assertVariantValuesValid(attributes, input.variant_values);

  // Reject a duplicate combination among the parent's existing active variants.
  const existing = await prisma.product.findMany({
    where: { parent_product_id: parentId, retailer_id: retailerId, is_active: true },
    select: { variant_values: true },
  });
  const newKey = comboKey(attributes, input.variant_values);
  const clash = existing.some(
    (e) => comboKey(attributes, (e.variant_values ?? {}) as VariantValues) === newKey,
  );
  if (clash) {
    throw new AppError("A variant with this combination already exists", 409);
  }

  try {
    return await prisma.$transaction((tx) =>
      createChildVariantTx(tx, retailerId, {
        parentId,
        baseName: parent.product_name,
        category: parent.category,
        description: parent.description,
        attributes,
        variant: input,
      }),
    );
  } catch (err) {
    if (isUniqueConstraintError(err)) {
      throw new AppError("A product with this SKU already exists", 409);
    }
    throw err;
  }
}

/** Lists a parent's active variants (404 if not a variant parent). */
export async function listVariants(retailerId: string, parentId: string) {
  const parent = await getOwnedProductOr404(retailerId, parentId);
  if (!parent.is_variant_parent) {
    throw new AppError("This product does not have variants", 400);
  }
  return prisma.product.findMany({
    where: { parent_product_id: parentId, retailer_id: retailerId, is_active: true },
    orderBy: { created_at: "asc" },
  });
}

export async function updateProduct(
  retailerId: string,
  productId: string,
  input: UpdateProductInput,
) {
  const existing = await getOwnedProductOr404(retailerId, productId);
  let updated;
  try {
    updated = await prisma.product.update({
      where: { product_id: productId },
      data: input,
    });
  } catch (err) {
    if (isUniqueConstraintError(err)) {
      throw new AppError("A product with this SKU already exists", 409);
    }
    throw err;
  }
  // A variant parent was renamed — recompose its children's denormalized display
  // names from the new base name so replies/marketing/forecasts stay consistent.
  if (
    existing.is_variant_parent &&
    input.product_name !== undefined &&
    input.product_name !== existing.product_name
  ) {
    await recomposeVariantChildNames(retailerId, updated);
  }
  // Only name/description feed the embeddings — mark the index stale so tier-2
  // reflects the edit on the next match (keywords are refreshed via the manual
  // regenerate endpoint). Price/stock changes don't affect matching.
  if (input.product_name !== undefined || input.description !== undefined) {
    await markIndexStale(retailerId);
  }
  return updated;
}

/** Rebuilds every active child's composed name after a parent rename. */
async function recomposeVariantChildNames(
  retailerId: string,
  parent: { product_id: string; product_name: string; variant_attributes: unknown },
) {
  const attributes = parseVariantAttributes(parent.variant_attributes);
  const children = await prisma.product.findMany({
    where: {
      parent_product_id: parent.product_id,
      retailer_id: retailerId,
      is_active: true,
    },
    select: { product_id: true, variant_values: true },
  });
  await prisma.$transaction(
    children.map((c) =>
      prisma.product.update({
        where: { product_id: c.product_id },
        data: {
          product_name: composeVariantName(
            parent.product_name,
            attributes,
            (c.variant_values ?? {}) as VariantValues,
          ),
        },
      }),
    ),
  );
}

/**
 * Soft-deletes (deactivates) a product. Hard delete is avoided: a product is
 * FK-referenced by OrderItem, StockLedger, VendorProduct, Notification and more,
 * so removing the row would break order/stock history. Same convention as Vendor.
 */
export async function deactivateProduct(retailerId: string, productId: string) {
  await getOwnedProductOr404(retailerId, productId);
  const deactivated = await prisma.product.update({
    where: { product_id: productId },
    data: { is_active: false },
  });
  await markIndexStale(retailerId); // catalog membership changed
  return deactivated;
}

/**
 * Reactivates a soft-deleted product. Must find inactive products too, so it
 * scopes by (product_id, retailer_id) directly rather than via
 * getOwnedProductOr404 (which is active-only). 404 for another tenant's product.
 * Idempotent if already active. Mirrors the vendor reactivate endpoint.
 */
export async function reactivateProduct(retailerId: string, productId: string) {
  const product = await prisma.product.findFirst({
    where: { product_id: productId, retailer_id: retailerId },
  });
  if (!product) {
    throw new AppError("Product not found", 404);
  }
  const reactivated = await prisma.product.update({
    where: { product_id: productId },
    data: { is_active: true },
  });
  await markIndexStale(retailerId); // catalog membership changed
  return reactivated;
}

/**
 * Module 4 — upload/replace a product's photo. The bytes go to the storage
 * driver (Cloudinary in the demo, local disk in tests) under a retailer-scoped
 * "products" folder, and Product.image_url is updated to the returned URL. If the
 * product already had an image we stored, the old file is removed (best-effort).
 * 404 for a product that isn't the retailer's own active product.
 */
export async function setProductImage(
  retailerId: string,
  productId: string,
  file: { buffer: Buffer; mimetype: string },
) {
  const product = await getOwnedProductOr404(retailerId, productId);

  const url = await storage.upload({
    retailerId,
    category: "products",
    bytes: file.buffer,
    extension: extensionForMime(file.mimetype),
    contentType: file.mimetype,
  });

  const updated = await prisma.product.update({
    where: { product_id: productId },
    data: { image_url: url },
  });

  // Clean up the previously-stored image (the driver no-ops on URLs it doesn't
  // own, so a retailer-typed external URL is never touched).
  if (product.image_url && product.image_url !== url) {
    await storage.deleteByUrls([product.image_url]).catch(() => {});
  }
  return updated;
}

function isUniqueConstraintError(err: unknown): boolean {
  return (
    typeof err === "object" &&
    err !== null &&
    "code" in err &&
    (err as { code?: string }).code === "P2002"
  );
}
