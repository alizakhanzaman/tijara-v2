import { z } from "zod";
import {
  ReferenceType,
  StockChangeType,
} from "../../../generated/prisma/enums.ts";
import type {
  ReferenceType as ReferenceTypeT,
  StockChangeType as StockChangeTypeT,
} from "../../../generated/prisma/enums.ts";

const changeTypeValues = Object.values(StockChangeType) as [
  StockChangeTypeT,
  ...StockChangeTypeT[],
];
const referenceTypeValues = Object.values(ReferenceType) as [
  ReferenceTypeT,
  ...ReferenceTypeT[],
];

export const productIdParamSchema = z.object({
  id: z.string().trim().min(1, "id is required"),
});

export const listProductsQuerySchema = z.object({
  category: z.string().trim().min(1).optional(),
  search: z.string().trim().min(1).optional(),
});
export type ListProductsQuery = z.infer<typeof listProductsQuerySchema>;

// Product variants (Module 4). An attribute axis the retailer defines on a base
// product, e.g. { name: "Color", values: ["Blue", "Red"] }.
export const variantAttributeSchema = z.object({
  name: z.string().trim().min(1, "attribute name is required").max(40),
  values: z
    .array(z.string().trim().min(1).max(60))
    .min(1, "an attribute needs at least one value"),
});
export type VariantAttributeInput = z.infer<typeof variantAttributeSchema>;

// One concrete variant (a child Product) — its own SKU/price/stock/unit plus the
// selected value on each declared axis, e.g. { Color: "Blue", Size: "M" }.
export const variantChildSchema = z.object({
  sku: z.string().trim().min(1, "sku is required"),
  price: z.number().min(0, "price must be >= 0"),
  stock_quantity: z.number().int().min(0, "stock_quantity must be >= 0"),
  low_stock_threshold: z.number().int().min(0, "low_stock_threshold must be >= 0"),
  unit: z.string().trim().min(1).max(20).optional(),
  pack_size: z.number().positive("pack_size must be > 0").optional(),
  variant_values: z.record(
    z.string().trim().min(1),
    z.string().trim().min(1),
  ),
  image_url: z.url("image_url must be a valid URL").optional(),
});
export type VariantChildInput = z.infer<typeof variantChildSchema>;

/**
 * Cross-validates a set of variants against the declared attribute axes and
 * flags shape problems on the Zod ctx: every variant must specify EXACTLY the
 * declared axes with in-vocabulary values, no two variants may share the same
 * combination, and SKUs must be unique within the payload. Shared by the create
 * schema (below) and reused conceptually by the service for add-variant.
 */
function checkVariantSet(
  attributes: VariantAttributeInput[],
  variants: VariantChildInput[],
  parentSku: string,
  ctx: z.RefinementCtx,
): void {
  const axisNames = attributes.map((a) => a.name);
  const valueSets = new Map(
    attributes.map((a) => [a.name, new Set(a.values)] as const),
  );
  const seenCombos = new Set<string>();
  const seenSkus = new Set<string>([parentSku]);

  variants.forEach((v, i) => {
    if (seenSkus.has(v.sku)) {
      ctx.addIssue({
        code: "custom",
        path: ["variants", i, "sku"],
        message: `Duplicate SKU "${v.sku}" in this request`,
      });
    }
    seenSkus.add(v.sku);

    const keys = Object.keys(v.variant_values);
    // Must cover exactly the declared axes (no missing, no extra).
    for (const axis of axisNames) {
      if (!(axis in v.variant_values)) {
        ctx.addIssue({
          code: "custom",
          path: ["variants", i, "variant_values"],
          message: `Missing value for attribute "${axis}"`,
        });
      }
    }
    for (const key of keys) {
      const allowed = valueSets.get(key);
      if (!allowed) {
        ctx.addIssue({
          code: "custom",
          path: ["variants", i, "variant_values", key],
          message: `"${key}" is not a declared attribute`,
        });
        continue;
      }
      if (!allowed.has(v.variant_values[key]!)) {
        ctx.addIssue({
          code: "custom",
          path: ["variants", i, "variant_values", key],
          message: `"${v.variant_values[key]}" is not a declared value for "${key}"`,
        });
      }
    }

    // Duplicate combination (only meaningful once the axes line up).
    const combo = axisNames
      .map((a) => `${a}=${v.variant_values[a] ?? ""}`)
      .join("|");
    if (seenCombos.has(combo)) {
      ctx.addIssue({
        code: "custom",
        path: ["variants", i, "variant_values"],
        message: "Duplicate variant combination",
      });
    }
    seenCombos.add(combo);
  });
}

export const createProductSchema = z
  .object({
    product_name: z.string().trim().min(1, "product_name is required"),
    category: z.string().trim().min(1, "category is required"),
    description: z.string().trim().min(1, "description is required"),
    sku: z.string().trim().min(1, "sku is required"),
    price: z.number().min(0, "price must be >= 0"),
    stock_quantity: z.number().int().min(0, "stock_quantity must be >= 0"),
    low_stock_threshold: z.number().int().min(0, "low_stock_threshold must be >= 0"),
    // Generic unit/pack model (Module 5 unit-aware ordering). Optional — omitting
    // them keeps the defaults (unit "unit", pack_size 1 = a plain countable item).
    unit: z.string().trim().min(1).max(20).optional(),
    pack_size: z.number().positive("pack_size must be > 0").optional(),
    image_url: z.url("image_url must be a valid URL").optional(),
    // Product variants (Module 4). Supplying `variants` makes this a variant
    // PARENT: `variant_attributes` declares the axes and each variant is created
    // as a child Product. Omitting both keeps the classic simple-product path.
    variant_attributes: z.array(variantAttributeSchema).min(1).optional(),
    variants: z.array(variantChildSchema).min(1).optional(),
  })
  .superRefine((data, ctx) => {
    const hasAttrs = data.variant_attributes !== undefined;
    const hasVariants = data.variants !== undefined;
    if (hasVariants && !hasAttrs) {
      ctx.addIssue({
        code: "custom",
        path: ["variant_attributes"],
        message: "variant_attributes is required when variants are provided",
      });
      return;
    }
    if (hasAttrs && !hasVariants) {
      ctx.addIssue({
        code: "custom",
        path: ["variants"],
        message: "at least one variant is required when variant_attributes are declared",
      });
      return;
    }
    if (hasAttrs && hasVariants) {
      checkVariantSet(data.variant_attributes!, data.variants!, data.sku, ctx);
    }
  });
export type CreateProductInput = z.infer<typeof createProductSchema>;

// Add a single variant to an existing parent. Its values are validated against
// the parent's stored attributes in the service (see product.service.ts).
export const addVariantSchema = variantChildSchema;
export type AddVariantInput = z.infer<typeof addVariantSchema>;

// Partial update. Note: stock_quantity is deliberately NOT here — all stock
// changes must go through /adjust-stock so they are ledgered (see service).
export const updateProductSchema = z
  .object({
    product_name: z.string().trim().min(1).optional(),
    category: z.string().trim().min(1).optional(),
    description: z.string().trim().min(1).optional(),
    sku: z.string().trim().min(1).optional(),
    price: z.number().min(0).optional(),
    low_stock_threshold: z.number().int().min(0).optional(),
    unit: z.string().trim().min(1).max(20).optional(),
    pack_size: z.number().positive("pack_size must be > 0").optional(),
    image_url: z.url("image_url must be a valid URL").nullable().optional(),
  })
  .refine((data) => Object.keys(data).length > 0, {
    message: "At least one field must be provided",
  });
export type UpdateProductInput = z.infer<typeof updateProductSchema>;

export const adjustStockSchema = z.object({
  change_type: z.enum(changeTypeValues),
  // Signed delta: positive adds stock (RESTOCK/RETURN), negative removes (SALE).
  quantity_changed: z
    .number()
    .int("quantity_changed must be a whole number")
    .refine((n) => n !== 0, "quantity_changed cannot be zero"),
  reference_type: z.enum(referenceTypeValues).optional(),
  reference_id: z.string().trim().min(1).optional(),
});
export type AdjustStockInput = z.infer<typeof adjustStockSchema>;
