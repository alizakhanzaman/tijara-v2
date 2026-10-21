import { z } from "zod";

/**
 * Module 7 request validation. `content_type` selects what to generate
 * (CAPTION / IMAGE / BOTH) and maps directly onto the MarketingContent.ContentType
 * enum. `campaign_type` is free-form (the SRS/scope doc doesn't fix a set) but
 * length-bounded. `num_variations` is capped to keep generation cheap.
 */
export const createMarketingRequestSchema = z.object({
  product_id: z.string().uuid(),
  campaign_type: z.string().trim().min(1).max(100),
  additional_instructions: z.string().trim().max(1000).optional(),
  content_type: z.enum(["CAPTION", "IMAGE", "BOTH"]).default("BOTH"),
  // Optional event/season for style selection (Eid, Independence Day, …). When
  // omitted the service infers it from campaign_type — so no client change is
  // required, but a retailer/app can pass it explicitly.
  event_season: z.string().trim().max(50).optional(),
  // SRS UC-56 A-1: variation count is an unspecified implementation detail.
  num_variations: z.coerce.number().int().min(1).max(5).default(3),
});
export type CreateMarketingRequestInput = z.infer<
  typeof createMarketingRequestSchema
>;

export const contentIdParamSchema = z.object({
  id: z.string().uuid(),
});

/**
 * Module 7 FE-3 — edit a generated caption before saving/using it. Targets one
 * caption variation by index (default 0 = the primary) and replaces its text.
 * Only the caption text is editable; images/styles/prompts are left untouched.
 */
export const editContentSchema = z.object({
  variation_index: z.coerce.number().int().min(0).default(0),
  caption_text: z.string().trim().min(1).max(2000),
});
export type EditContentInput = z.infer<typeof editContentSchema>;

/**
 * Module 7 FE-4 — download one generated image variant. `variant` selects which
 * image (default 0 = the primary); the endpoint streams the bytes as an
 * attachment so the client saves an actual file (distinct from copy-to-clipboard).
 */
export const downloadImageQuerySchema = z.object({
  variant: z.coerce.number().int().min(0).default(0),
});

/**
 * Module 8 — bundle-combo promo request. Same knobs as a single-product request
 * but targets a formalized bundle by id. campaign_type defaults to a bundle-y
 * value; the retailer can still override it.
 */
export const createBundleMarketingRequestSchema = z.object({
  bundle_id: z.string().uuid(),
  campaign_type: z.string().trim().min(1).max(100).default("bundle offer"),
  additional_instructions: z.string().trim().max(1000).optional(),
  content_type: z.enum(["CAPTION", "IMAGE", "BOTH"]).default("BOTH"),
  num_variations: z.coerce.number().int().min(1).max(5).default(3),
});
export type CreateBundleMarketingRequestInput = z.infer<
  typeof createBundleMarketingRequestSchema
>;

/**
 * Module 8 — marketing content for an APPLIED promotion. Targets a promotion
 * suggestion by id; the discount figures (percent, was/now price) are read from the
 * live product server-side, so the client only picks campaign/content knobs.
 */
export const createPromotionMarketingRequestSchema = z.object({
  promotion_id: z.string().uuid(),
  campaign_type: z.string().trim().min(1).max(100).default("sale"),
  additional_instructions: z.string().trim().max(1000).optional(),
  content_type: z.enum(["CAPTION", "IMAGE", "BOTH"]).default("BOTH"),
  num_variations: z.coerce.number().int().min(1).max(5).default(3),
});
export type CreatePromotionMarketingRequestInput = z.infer<
  typeof createPromotionMarketingRequestSchema
>;
