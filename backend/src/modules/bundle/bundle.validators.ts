import { z } from "zod";

/**
 * Module 8 — Bundling. Manual bundles are retailer-authored (source = MANUAL);
 * bundle_price is the retailer's chosen combined price. Items are (product,
 * quantity) links; a product may appear once per bundle (duplicates rejected).
 */

export const bundleIdParamSchema = z.object({
  id: z.string().uuid(),
});

const bundleItemInputSchema = z.object({
  product_id: z.string().uuid(),
  quantity: z.number().int().min(1, "quantity must be at least 1").default(1),
});

export const createBundleSchema = z.object({
  bundle_name: z.string().trim().min(1, "bundle_name is required").max(150),
  bundle_price: z.number().positive("bundle_price must be greater than 0"),
  items: z
    .array(bundleItemInputSchema)
    .min(1, "a bundle needs at least one product")
    .refine(
      (items) =>
        new Set(items.map((i) => i.product_id)).size === items.length,
      { message: "a product can only appear once in a bundle" },
    ),
});
export type CreateBundleInput = z.infer<typeof createBundleSchema>;

export const updateBundleSchema = z
  .object({
    bundle_name: z.string().trim().min(1).max(150).optional(),
    bundle_price: z.number().positive("bundle_price must be greater than 0").optional(),
    is_active: z.boolean().optional(),
  })
  .refine((data) => Object.keys(data).length > 0, {
    message: "At least one field must be provided",
  });
export type UpdateBundleInput = z.infer<typeof updateBundleSchema>;

export const addBundleItemSchema = bundleItemInputSchema;
export type AddBundleItemInput = z.infer<typeof addBundleItemSchema>;

export const bundleItemIdParamSchema = z.object({
  id: z.string().uuid(),
  itemId: z.string().uuid(),
});

/**
 * Optional tuning for AI bundle generation. Everything is optional — omitted
 * fields fall back to the ai-service's tuned defaults (see bundling.py). A
 * retailer/app normally posts an empty body.
 */
export const generateSuggestionsSchema = z.object({
  lookback_days: z.number().int().min(1).max(730).optional(),
  min_orders: z.number().int().min(2).max(1000).optional(),
  min_support: z.number().gt(0).lte(1).optional(),
  min_confidence: z.number().gt(0).lte(1).optional(),
  min_lift: z.number().gt(0).optional(),
  max_suggestions: z.number().int().min(1).max(20).optional(),
  max_bundle_size: z.number().int().min(2).max(5).optional(),
});
export type GenerateSuggestionsInput = z.infer<typeof generateSuggestionsSchema>;
