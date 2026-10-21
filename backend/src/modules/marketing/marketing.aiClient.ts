import { env } from "../../config/env.ts";
import { AppError } from "../../utils/AppError.ts";

/**
 * Module 7 — HTTP client for the Python ai-service marketing endpoints.
 * Mirrors modules/agent/agent.aiClient.ts: every call maps a non-2xx / network
 * failure to AppError(502) so the service layer can mark the request FAILED and
 * surface a clean error (SRS UC-56 E2). The ai-service returns caption strings
 * and base64 image bytes; this module never touches storage — Node persists.
 */

async function postJson<T>(path: string, payload: unknown): Promise<T> {
  let res: Response;
  try {
    res = await fetch(`${env.AI_SERVICE_URL}${path}`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
  } catch (err) {
    throw new AppError(
      `AI service unreachable at ${env.AI_SERVICE_URL}${path}: ${(err as Error).message}`,
      502,
    );
  }
  if (!res.ok) {
    const body = await res.text().catch(() => "");
    throw new AppError(
      `AI service ${path} returned ${res.status}: ${body.slice(0, 200)}`,
      502,
    );
  }
  return (await res.json()) as T;
}

export interface GenerateCaptionsInput {
  product_name: string;
  description: string;
  category: string;
  campaign_type: string;
  additional_instructions: string;
  num_variations: number;
}

export interface GenerateCaptionsResult {
  captions: string[];
  model: string;
}

/** FR-64 — caption variations. Returns a structured array (not prose). */
export function generateCaptions(
  input: GenerateCaptionsInput,
): Promise<GenerateCaptionsResult> {
  return postJson<GenerateCaptionsResult>("/generate-caption", input);
}

/** A StyleTemplate row passed to the ai-service as a design-inspiration candidate. */
export interface StyleCandidate {
  style_id: string;
  name: string;
  style: string;
  category: string;
  event_season: string;
  colors: Record<string, unknown>;
  typography_notes: string;
  layout_notes: string;
  layout_key: string;
}

export interface GenerateImagesInput {
  product_name: string;
  description: string;
  category: string;
  campaign_type: string;
  /** Event/season (inferred from campaign or supplied) — drives style selection. */
  event: string;
  price: string | null;
  /** Retailer's creative direction — feeds the composite subheadline + Gemini prompt. */
  additional_instructions: string;
  /** The retailer's real product photo (base64), composited/referenced as the hero. */
  product_image_base64: string | null;
  /** Shop branding for the ad header + contact footer. */
  shop_name: string;
  contact: string;
  /**
   * Retailer branding (Module 7). `brand_accent_color` (#RRGGBB) overrides the
   * StyleTemplate palette's accent/CTA colour where it makes sense; `brand_logo_base64`
   * is overlaid in a consistent corner. Both null → default StyleTemplate behaviour.
   */
  brand_accent_color?: string | null;
  brand_logo_base64?: string | null;
  /** Candidate styles the ai-service weighted-random-selects from. */
  style_candidates: StyleCandidate[];
  num_variations: number;
}

export interface GeneratedImagePayload {
  mime_type: string;
  extension: string;
  base64: string;
  hash: string;
  variant: number;
  style_name: string;
  style_key: string;
  layout_key: string;
  prompt: string;
}

export interface GenerateImagesResult {
  images: GeneratedImagePayload[];
  selected_styles: Record<string, unknown>[];
  model: string;
}

/** FR-63 — style-driven promotional image options, base64-encoded for Node to persist. */
export function generateImages(
  input: GenerateImagesInput,
): Promise<GenerateImagesResult> {
  return postJson<GenerateImagesResult>("/generate-image", input);
}

// --- Module 8: bundle-combo promo (reuses the same result shapes) ----------

export interface GenerateBundleCaptionsInput {
  bundle_name: string;
  product_names: string[];
  price: string | null;
  campaign_type: string;
  additional_instructions: string;
  num_variations: number;
}

/** Combo-aware captions for a bundle. */
export function generateBundleCaptions(
  input: GenerateBundleCaptionsInput,
): Promise<GenerateCaptionsResult> {
  return postJson<GenerateCaptionsResult>("/generate-bundle-caption", input);
}

export interface BundleImageProductInput {
  name: string;
  image_base64: string | null;
}

export interface GenerateBundleImagesInput {
  bundle_name: string;
  products: BundleImageProductInput[];
  price: string | null;
  campaign_type: string;
  additional_instructions: string;
  shop_name: string;
  contact: string;
  /** Retailer branding (Module 7) — accent colour override + logo overlay. */
  brand_accent_color?: string | null;
  brand_logo_base64?: string | null;
  style_candidates: StyleCandidate[];
  num_variations: number;
}

/** Deterministic collage options of the real product photos (no AI photo fusion). */
export function generateBundleImages(
  input: GenerateBundleImagesInput,
): Promise<GenerateImagesResult> {
  return postJson<GenerateImagesResult>("/generate-bundle-image", input);
}

// --- Module 8: applied-promotion promo captions ---------------------------

export interface GeneratePromotionCaptionsInput {
  product_name: string;
  description: string;
  category: string;
  discount_percent: number;
  original_price: string;
  discounted_price: string;
  campaign_type: string;
  additional_instructions: string;
  num_variations: number;
}

/** Discount-aware captions referencing the real "was X → now Y (Z% OFF)" figures. */
export function generatePromotionCaptions(
  input: GeneratePromotionCaptionsInput,
): Promise<GenerateCaptionsResult> {
  return postJson<GenerateCaptionsResult>("/generate-promotion-caption", input);
}
