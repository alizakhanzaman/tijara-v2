import { env } from "../../config/env.ts";
import { AppError } from "../../utils/AppError.ts";

export interface GenerateReplyResult {
  reply: string;
  model: string;
}

/**
 * Calls the Python AI service's POST /generate-reply (the Phase A endpoint).
 * In Phase B its output stands in for real conversational reasoning — there is
 * no NER/intent/order logic yet. Throws AppError(502) on non-2xx or network
 * failure; the caller decides how to degrade (we fall back to a system message).
 *
 * Run the AI service with AI_STUB_MODE=true to get deterministic canned replies
 * without calling Gemini during Phase B dev/tests.
 */
export async function generateReply(
  message: string,
  context?: string,
): Promise<GenerateReplyResult> {
  let res: Response;
  try {
    res = await fetch(`${env.AI_SERVICE_URL}/generate-reply`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      // `context` carries the retailer's business context (name, city, hours) so
      // the LLM can answer shop-specific questions instead of improvising.
      body: JSON.stringify({ message, ...(context ? { context } : {}) }),
    });
  } catch (err) {
    throw new AppError(
      `AI service unreachable at ${env.AI_SERVICE_URL}: ${(err as Error).message}`,
      502,
    );
  }

  if (!res.ok) {
    const body = await res.text().catch(() => "");
    throw new AppError(
      `AI service returned ${res.status}: ${body.slice(0, 200)}`,
      502,
    );
  }

  return (await res.json()) as GenerateReplyResult;
}

/** Shared POST helper for the JSON ai-service endpoints. */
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

// --- Module 5 Phase C ---------------------------------------------------------

export interface GenerateKeywordsResult {
  keywords: string[];
  language: string;
}

export function generateKeywords(
  productName: string,
  description: string,
  category = "",
): Promise<GenerateKeywordsResult> {
  return postJson<GenerateKeywordsResult>("/generate-keywords", {
    product_name: productName,
    description,
    category,
  });
}

export type OrderIntent =
  | "ORDER"
  | "AVAILABILITY"
  | "QUESTION"
  | "GREETING"
  | "COMPLAINT"
  | "OTHER";

// Phase D: draft-reply intents returned when awaiting_confirmation=true.
export type DraftReplyIntent =
  | "CONFIRM"
  | "REJECT"
  | "CANCEL"
  | "MODIFY"
  | "OTHER";

export interface ExtractedItem {
  product_mention: string;
  quantity: number;
  // Module 5 unit-aware ordering — the measurement unit the customer stated
  // (kg / g / L / ml / piece …), or "" when they gave a bare number.
  unit?: string;
  // Module 4 product variants — descriptive modifiers the NER separated out
  // ("blue", "medium", "24k"), used to pick a variant of a base product. A bonus
  // signal; variant resolution also scans the raw mention deterministically.
  attribute_terms?: string[];
}

export interface ExtractIntentResult {
  intent: OrderIntent | DraftReplyIntent;
  items: ExtractedItem[];
}

/**
 * Classify a customer message. Default mode → ORDER/QUESTION/GREETING/COMPLAINT/
 * OTHER (+ items for ORDER). With `awaitingConfirmation` → the same endpoint
 * returns draft-reply intents CONFIRM/REJECT/CANCEL/MODIFY/OTHER (Phase D).
 */
export function extractOrderIntent(
  message: string,
  awaitingConfirmation = false,
): Promise<ExtractIntentResult> {
  return postJson<ExtractIntentResult>("/extract-order-intent", {
    message,
    awaiting_confirmation: awaitingConfirmation,
  });
}

/**
 * Vision NER for image orders (Module 5). Sends the downloaded image (base64) +
 * optional caption to the ai-service, which uses Gemini vision to identify the
 * product mention(s) + quantities, returning the SAME shape as extractOrderIntent
 * so the caller runs the identical match→stock→draft pipeline.
 */
export function extractOrderFromImage(
  imageBase64: string,
  mimeType: string,
  caption = "",
): Promise<ExtractIntentResult> {
  return postJson<ExtractIntentResult>("/extract-order-from-image", {
    image_base64: imageBase64,
    mime_type: mimeType,
    caption,
  });
}

export interface SemanticMatchResult {
  exists: boolean;
  matches: { product_id: string; score: number }[];
}

export function matchProductSemantic(
  retailerId: string,
  query: string,
  topN = 5,
): Promise<SemanticMatchResult> {
  return postJson<SemanticMatchResult>("/match-product", {
    retailer_id: retailerId,
    query,
    top_n: topN,
  });
}

export interface RebuildIndexResult {
  index_file_path: string;
  product_count: number;
}

export function rebuildSemanticIndex(
  retailerId: string,
  products: { product_id: string; text: string }[],
): Promise<RebuildIndexResult> {
  return postJson<RebuildIndexResult>("/rebuild-index", {
    retailer_id: retailerId,
    products,
  });
}

export interface TranslateMentionResult {
  english: string;
  model: string;
}

/**
 * P-7 (NF-10): translate a product mention (English / Urdu / Roman Urdu) into a
 * short English product name, so tier-2 can also search in English. Called only
 * on a tier-1 miss; AI_STUB_MODE returns the mention unchanged.
 */
export function translateMention(mention: string): Promise<TranslateMentionResult> {
  return postJson<TranslateMentionResult>("/translate-mention", { mention });
}
