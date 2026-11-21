# AI Prompt Specifications (SRS Appendix H source)

**Project:** Tijara · **Prepared:** 21 November 2026 · **Code state:** commit `643b8d4` (branch `redesign/bottle-green`); P-7 added 21 November 2026 (NF-10 fix)
**Sources:** `ai-service/main.py`, `ai-service/vendors.py`, `backend/src/modules/agent/agent.service.ts`, `backend/src/modules/agent/agent.aiClient.ts`, `backend/src/modules/agent/matching.service.ts`

This file reproduces the **exact** prompt text sent to Gemini for the seven Module 1–5 AI calls. Values inserted at run time are shown as `{placeholders}`. Line breaks are shown where the code inserts `\n`; everything else is one continuous line in the code.

## Common to all seven calls

| Item | Value |
|---|---|
| SDK | `google-genai` (`client.models.generate_content`) |
| Text model | `GEMINI_MODEL` env var, code default `DEFAULT_MODEL = "gemini-3.5-flash-lite"` (pinned version, not a `-latest` alias; SRS OE-6 / CON-4) |
| Vision model (P-5 only) | `VISION_MODEL` env var, falling back to `GEMINI_MODEL`, then `DEFAULT_MODEL`. Both are set to `gemini-3.5-flash-lite` in `ai-service/.env` |
| JSON mode | P-1, P-2, P-3, P-5, P-6, P-7 call Gemini with `GenerateContentConfig(response_mime_type="application/json")` via `_gemini_json` / `_gemini_json_image`. No `response_schema` is set on any call: the JSON shape is specified in the prompt text and validated in code after parsing. P-4 is plain text (no JSON mode). |
| Errors | Gemini/network failure → HTTP 502 `"Gemini request failed: …"`; non-JSON or non-object reply → 502; missing `GEMINI_API_KEY` → 503 |
| Stub mode | With `AI_STUB_MODE=true` none of these prompts is sent; each endpoint returns a deterministic rule-based answer of the same shape (for offline tests). |

Summary:

| ID | Endpoint | Model variable | JSON mode | Gemini output fields | Endpoint response fields |
|---|---|---|---|---|---|
| P-1 | `POST /generate-keywords` | `GEMINI_MODEL` | Yes | `english`, `urdu_script`, `roman_urdu`, `misspellings` (arrays of strings) | `keywords` (string[]), `language` (string) |
| P-2 | `POST /extract-order-intent` (`awaiting_confirmation=false`) | `GEMINI_MODEL` | Yes | `intent`, `items[]` {`product_mention`, `quantity`, `unit`, `attribute_terms`} | `intent`, `items[]` {`product_mention`, `quantity`, `unit`, `attribute_terms`} |
| P-3 | `POST /extract-order-intent` (`awaiting_confirmation=true`) | `GEMINI_MODEL` | Yes | `intent`, `items[]` {`product_mention`, `quantity`} | same shape as P-2 (`unit` = "", `attribute_terms` = []) |
| P-4 | `POST /generate-reply` | `GEMINI_MODEL` | No (plain text) | free text | `reply` (string), `model` (string) |
| P-5 | `POST /extract-order-from-image` | `VISION_MODEL` → `GEMINI_MODEL` | Yes | `intent`, `items[]` {`product_mention`, `quantity`, `unit`, `attribute_terms`} | same shape as P-2 |
| P-6 | `POST /recommend-vendor` | `GEMINI_MODEL` | Yes | `justification` | `justification` (string), `model` (string) |
| P-7 | `POST /translate-mention` | `GEMINI_MODEL` | Yes | `english` | `english` (string), `model` (string) |

---

## P-1 — Keyword / synonym generation (`POST /generate-keywords`)

**Purpose:** generate the tier-1 matching keywords for a product (FE-2, FR-34). Called by the backend on product create (`keyword.service.ts generateAndStoreKeywords`, non-blocking) and by the self-heal backfill.

**Request fields:** `product_name` (required), `description`, `category`.
**Model:** `GEMINI_MODEL` · **JSON mode:** yes · **Response schema:** none (shape in prompt).

**Prompt (exact):**

```text
You generate search keywords for ONE product sold in a Pakistani retail shop, so the shop's assistant can recognise the product however a customer names it in English, Urdu script or Roman Urdu (Urdu written in Latin letters).
Return JSON only, in this shape:
{"english": [string], "urdu_script": [string], "roman_urdu": [string], "misspellings": [string]}
Rules:
1. Every keyword must refer to THIS product only. Never include a word for a different item, even a related one.
2. urdu_script: 3-6 entries written in correct, standard Urdu spelling, the way a Pakistani shopkeeper writes it on a shopping list. The FIRST entry must be the everyday Urdu name of the item. Use the right letters (for example aspirated letters with ھ, and ک / گ / خ correctly). Do not invent spellings.
3. roman_urdu: 3-6 common Roman Urdu spellings of the everyday Urdu name.
4. english: 2-5 entries - the name customers use plus close synonyms.
5. misspellings: 2-4 likely typos of the English or Roman Urdu name.
6. Always include the everyday name customers use for exactly this item, in all three forms, even if that word is short or common. Apart from that, do NOT output a bare category word that would also describe other products in the shop (such as a word meaning lentils, clothes, suit, shoes or vegetables when this item is one specific kind); keep the word that tells this product apart, e.g. its variety, colour, material or who it is for.
7. Lowercase Latin text, no duplicates, no sizes or brand names unless they are how customers ask for it.

Product name: {product_name}
Category: {category}
Description: {description}
```

**Gemini output (expected JSON):** `{"english": [...], "urdu_script": [...], "roman_urdu": [...], "misspellings": [...]}`

**Post-processing:** the arrays `english`, `urdu_script`, `roman_urdu`, `misspellings` (and a legacy `keywords` array, if the model returns one) are concatenated in that order, trimmed, lower-cased and de-duplicated.

**Endpoint response:** `{"keywords": [string], "language": "multilingual"}`. The backend stores `keywords` in `ProductKeywordMapping.keywords` and marks the retailer's FAISS index stale.

> **Changed on 21 Nov 2026 (Task 3 / NF-09).** The previous prompt (below) returned `{"keywords": [...], "language": string}` directly and contained the example *"for eggs include 'anday'/'ande'/'انڈے'"*. The evaluation found Gemini copying that example word into unrelated products (e.g. "انڈے" in the keywords for Onions and a Lawn Suit), plus misspelled Urdu and bare generic words, which caused wrong tier-1 matches. The prompt was rewritten without example product words. Previous text, for the revision history:
>
> ```text
> You generate search keywords for a product in a Pakistani retail shop so customers can find it however they phrase it. Return JSON only: {"keywords": [string, ...], "language": string}. Include synonyms and common alternate spellings in THREE forms: English, Urdu (Urdu script), and Roman Urdu (Urdu in Latin letters) — e.g. for eggs include 'anday'/'ande'/'انڈے', for milk 'doodh'/'دودھ'. Cover how a customer would casually name this item, not just the exact product name. Include a few likely misspellings. 8-20 items, lowercase, no duplicates.
>
> Product name: {product_name}
> Category: {category}
> Description: {description}
> ```

---

## P-2 — Intent classification + NER (`POST /extract-order-intent`, `awaiting_confirmation=false`)

**Purpose:** classify an inbound customer message and extract the products, quantities, units and variant words (FR-41, ACC-1 / NF-08). Called by `agent.service.ts` on every message that is not answered by the knowledge base or the deterministic shop-info / catalogue handlers.

**Request fields:** `message` (required), `awaiting_confirmation` = `false`.
**Model:** `GEMINI_MODEL` · **JSON mode:** yes · **Response schema:** none (shape in prompt).

**Prompt (exact):**

```text
You are an order-taking assistant for a Pakistani retail shop. Classify the customer message and extract any products mentioned. The message may be English, Urdu (Urdu script), or Roman Urdu.
Return JSON only: {"intent": one of [ORDER, AVAILABILITY, QUESTION, GREETING, COMPLAINT, OTHER], "items": [{"product_mention": string, "quantity": number, "unit": string, "attribute_terms": [string]}]}.
Intents: ORDER = the customer wants to BUY / place an order (e.g. 'I want 2 kg sugar', 'send me rice', 'mujhe cheeni chahiye'). AVAILABILITY = the customer is only ASKING whether a product is available / in stock / its price, WITHOUT placing an order (e.g. 'do you have biscuits?', 'is rice available?', 'kya cheeni hai?', 'biscuit ka price kya hai?'). QUESTION = a non-product question. GREETING / COMPLAINT / OTHER as usual.
Rules: put products in `items` for BOTH ORDER and AVAILABILITY (empty otherwise). `product_mention` is the product as the customer referred to it (keep their words/language). If quantity isn't stated, use 1. `unit` is the measurement unit the customer stated for that item (kg, g, gram, liter, litre, ml, piece, dozen, packet, …) normalized to a short token, or "" if they gave a bare count / no unit. E.g. '2 kg cheeni' -> product_mention 'cheeni', quantity 2, unit 'kg'; '3 rice' -> quantity 3, unit ''; '500g chai' -> quantity 500, unit 'g'.
`attribute_terms` lists any descriptive VARIANT words the customer used that pick a specific version of a product — colour (blue, red, kaala), size (small/medium/large, S/M/L, chota/bara), material, karat, etc. Keep the core product in `product_mention` AND still list those words here. E.g. 'a blue medium t-shirt' -> product_mention 't-shirt', attribute_terms ['blue', 'medium']; '22k gold ring' -> product_mention 'gold ring', attribute_terms ['22k']. Use [] when no such words are present.

Message: {message}
```

**Gemini output (expected JSON):** `{"intent": string, "items": [{"product_mention": string, "quantity": number, "unit": string, "attribute_terms": [string]}]}`

**Post-processing (`_parse_items`):**
- `intent` is upper-cased; anything outside {ORDER, AVAILABILITY, QUESTION, GREETING, COMPLAINT, OTHER} becomes `OTHER`.
- `items` is kept only for ORDER and AVAILABILITY (otherwise `[]`).
- Items with an empty `product_mention` are dropped; `quantity` defaults to 1 if missing, non-numeric or ≤ 0; `unit` is trimmed and lower-cased; `attribute_terms` must be a list of non-empty strings.
- In the backend, `enrichUnitsFromText` then fills a missing `unit` from the raw message (e.g. "3kg"), and `bindFollowUpReferences` rebinds a bare "1 pack" to the last-discussed product.

**Endpoint response:** `{"intent": string, "items": [{"product_mention": string, "quantity": number, "unit": string, "attribute_terms": [string]}]}`

---

## P-3 — Draft-reply classification (`POST /extract-order-intent`, `awaiting_confirmation=true`)

**Purpose:** classify the customer's reply while an order draft is waiting for confirmation (FR-46, ACC-4 / NF-11). Called by `handlePendingDraftReply` in `agent.service.ts`.

**Request fields:** `message` (required), `awaiting_confirmation` = `true`.
**Model:** `GEMINI_MODEL` · **JSON mode:** yes · **Response schema:** none (shape in prompt).

**Prompt (exact):**

```text
A customer has an order draft awaiting confirmation. Classify their reply.
Return JSON only: {"intent": one of [CONFIRM, REJECT, CANCEL, MODIFY, OTHER], "items": [{"product_mention": string, "quantity": number}]}.
CONFIRM = agree/accept (yes, haan, ji, theek hai, ok). REJECT or CANCEL = decline or cancel (no, nahi, cancel, rehne do). MODIFY = change quantities or add/remove products; put the NEW desired items in `items` (e.g. "make it 3", "aur 2 rice add karo"). OTHER = anything else. Handle English, Urdu, and Roman Urdu.

Message: {message}
```

**Gemini output (expected JSON):** `{"intent": string, "items": [{"product_mention": string, "quantity": number}]}`

**Post-processing:** `intent` upper-cased; anything outside {CONFIRM, REJECT, CANCEL, MODIFY, OTHER} becomes `OTHER`. `items` are parsed (same `_parse_items` rules as P-2) **only for MODIFY**, otherwise `[]`. The backend treats REJECT and CANCEL the same (cancel the draft).

**Endpoint response:** `{"intent": string, "items": [{"product_mention": string, "quantity": number, "unit": "", "attribute_terms": []}]}`

**How the backend acts on it:** CONFIRM → `finalizeDraft` (atomic order + stock deduction); REJECT/CANCEL → draft CANCELLED; MODIFY with named products → merged into the same draft (or replaced only on an explicit "instead / only / sirf"); a removal phrase ("remove sugar", "hata do") drops that line; OTHER → draft kept and the customer is reminded to reply YES / NO.

---

## P-4 — Conversational reply (`POST /generate-reply`)

**Purpose:** answer messages that are not orders (QUESTION / GREETING / COMPLAINT / OTHER, or when intent extraction failed), using the retailer's real business context (Module 2 FE "inject business context"; FR-55 off-topic handling).

**Request fields:** `message` (required), `context` (string, optional).
**Model:** `GEMINI_MODEL` · **JSON mode:** no (plain text) · **Response schema:** none.

The prompt is built in **two places**:

### 1. Backend — `buildContextPrompt(retailerId, alreadyGreeted)` in `agent.service.ts`

Produces the `context` string. With a retailer profile:

```text
You are the AI ordering assistant for {business_name}, a {business_type} in {city}. Operating hours: {operating_hours}. Contact: {phone_number}.{NO_REGREET_INSTRUCTION if already greeted}{NO_FAKE_ORDER_INSTRUCTION}
```

Without a profile:

```text
You are the AI ordering assistant for a retail shop in Pakistan.{NO_REGREET_INSTRUCTION if already greeted}{NO_FAKE_ORDER_INSTRUCTION}
```

`NO_REGREET_INSTRUCTION` — appended **only** when `AgentSession.greeted_at` is already set in the current session window (the customer was greeted earlier in this conversation). Exact text (note the leading space):

```text
 The customer has ALREADY been greeted earlier in this conversation. Do NOT greet them, say hello/hi/salam, or welcome them again — reply directly and concisely to their message.
```

`NO_FAKE_ORDER_INSTRUCTION` — **always** appended. Exact text (note the leading space):

```text
 IMPORTANT: You cannot place, confirm, finalize, or cancel orders yourself — a separate ordering system does that. NEVER tell the customer an order is confirmed, placed, received, being prepared, packed, or on its way, and never make up an order summary or total. If the customer wants to order, ask them to state the item name and quantity so the ordering system can handle it.
```

The backend sends `{"message": {message}, "context": {context}}` (`agent.aiClient.ts generateReply`).

### 2. ai-service — `generate_reply` in `main.py`

`base` = the `context` field, or, if it is empty, `You are a helpful assistant for a Pakistani retail shop.` The text sent to Gemini (exact):

```text
{base}

Reply briefly and politely to the customer's message. If they ask about shop details (hours, location, contact), use ONLY the facts given above — never invent hours, an address, or a phone number.

Customer message: {message}
```

**Gemini output:** free text (`response.text`, trimmed; an empty reply → HTTP 502).

**Endpoint response:** `{"reply": string, "model": string}` (`model` = the value of `GEMINI_MODEL` used).

**Backend post-processing:** if the classified intent was `QUESTION`, up to two live offers (active bundles / applied promotions, from `getActiveOffersForReply`, no AI) are appended as `\n\nWhile you're here, a couple of our deals:\n{offer lines}`. A first-time GREETING answered here stamps `greeted_at`.

**Note:** shop hours / location / contact questions are normally answered **before** this call by the deterministic `answerShopInfo()` from the retailer profile; a repeated greeting in the same window gets a fixed "How can I help you with your order today? 😊" without calling Gemini.

---

## P-5 — Image order extraction (`POST /extract-order-from-image`)

**Purpose:** read products and quantities from an image the customer sends on WhatsApp / Instagram (a product photo, several products, a shopping list, or a shared promo image) and return the same shape as P-2, so the same match → stock → draft pipeline runs (FR-94 image orders).

**Request fields:** `image_base64` (required), `mime_type` (default `image/jpeg`), `caption` (optional).
**Model:** `VISION_MODEL` → `GEMINI_MODEL` → `DEFAULT_MODEL` · **JSON mode:** yes · **Response schema:** none (shape in prompt).
**Contents sent:** `[prompt_text, image]`, where the image is `types.Part.from_bytes(data={decoded image bytes}, mime_type={mime_type})`.

**Prompt text (exact).** The caption line is included only when the caption is not empty:

```text
You are an order-taking assistant for a Pakistani retail shop. The customer sent an IMAGE. Look at it and identify the grocery/retail PRODUCT(S) they want to order, and the quantity of each if it is visible or written. The image may be a photo of one product, several products, a handwritten or typed shopping list, or a promotional/advertisement picture of an item.
The customer also typed this caption with the image: "{caption}"
Return JSON only: {"intent": one of [ORDER, AVAILABILITY, OTHER], "items": [{"product_mention": string, "quantity": number, "unit": string, "attribute_terms": [string]}]}.
intent = ORDER when the customer clearly wants to BUY the item(s) shown (a shared product photo/ad or a shopping list counts as an ORDER). AVAILABILITY if the caption only ASKS whether it is available / its price. OTHER if no product can be identified.
product_mention = the product as a shopper would name it (English or Roman Urdu; read any visible label/text on the image). If a quantity is not shown, use 1. `unit` is the measurement unit shown/written for that item (kg, g, liter, ml, piece, dozen, …) as a short token, or "" if none is visible. `attribute_terms` lists any variant words visible/stated that pick a version of the product (colour, size S/M/L, material, karat), e.g. ['blue', 'medium']; keep the core product in product_mention and use [] when none apply.
```

**Gemini output (expected JSON):** `{"intent": string, "items": [{"product_mention": string, "quantity": number, "unit": string, "attribute_terms": [string]}]}`

**Post-processing:** `intent` upper-cased; anything outside {ORDER, AVAILABILITY, OTHER} becomes `OTHER`. `items` parsed with `_parse_items` for ORDER / AVAILABILITY. If the intent is ORDER or AVAILABILITY but no item survives, the intent becomes `OTHER` (the backend then asks the customer to type the order). Invalid base64 → HTTP 422.

**Endpoint response:** same as P-2: `{"intent": string, "items": [{"product_mention": string, "quantity": number, "unit": string, "attribute_terms": [string]}]}`

---

## P-6 — Vendor recommendation justification (`POST /recommend-vendor`)

**Purpose:** write the natural-language reason for the recommended supplier (Module 3 FE-6). The **choice** of vendor and every figure are computed in the backend (`vendorRecommendation` service: highest Module 3 `composite_score` among active vendors that stock the product, tie-break shorter delivery); Gemini only phrases the justification.

**Request fields:** `product_name` (required), `category`, `current_stock`, `low_stock_threshold`, `vendor` {`vendor_name`, `composite_score`, `unit_price`, `quality_rating`, `delivery_days`}, `candidate_count`, `additional_instructions`.
**Model:** `GEMINI_MODEL` · **JSON mode:** yes · **Response schema:** none (shape in prompt). Prompt built by `vendors.vendor_prompt()`.

**Prompt (exact):**

```text
You are a procurement assistant for a Pakistani retail shop. Given the facts about the best-scored supplier for a product, write ONE concise, practical recommendation (2-3 sentences) explaining WHY to source this product from this vendor. Use ONLY the figures provided — never invent numbers. Mention the vendor's standing, its offer, and whether stock is low enough to reorder now.
Return JSON only: {"justification": string}.

Product: {product_name}{" (category: {category})" — only if a category is given}
Recommended vendor: {vendor_name}
Composite score: {composite_score}/100 (best of {candidate_count} vendor(s) that stock this product)
Vendor's offer for this product: {offer_str}
Current stock: {current_stock} (reorder threshold {low_stock_threshold})
Retailer instructions: {additional_instructions, or "none"}
```

`{offer_str}` is a comma-separated list built from the fields that are present: `unit price Rs {unit_price}`, `quality rating {quality_rating}/5`, `delivery ~{delivery_days} days`; if none are present it is `no per-product offer details on record`. `{vendor_name}` defaults to `unknown`; numbers are printed without a trailing `.0`.

**Gemini output (expected JSON):** `{"justification": string}`

**Post-processing:** `justification` is trimmed; an empty value → HTTP 502 `"Gemini returned no justification."`.

**Endpoint response:** `{"justification": string, "model": string}`. The backend stores it in `VendorRecommendation` (one current recommendation per product; the retailer can override it, FE-7).

---

## P-7 — Product-mention translation for the semantic tier (`POST /translate-mention`)

**Added:** 21 November 2026, to fix NF-10 (FR-42). **Purpose:** the semantic tier's embedding model (`paraphrase-multilingual-MiniLM-L12-v2`, CON-5 / OE-5) gives correct Urdu-script and Roman-Urdu paraphrases low similarity scores. So the customer's product mention is also translated into a short English product name and searched with that.

**When it is called:** only when tier-1 keyword matching finds **no** match for a mention, i.e. on every tier-2 (semantic) lookup (`semanticSearch()` in `matching.service.ts`, used by `matchMention`). The translation request runs in parallel with the FAISS search on the original text. If the English text differs from the mention, a second FAISS search runs on it, and the result with the **higher top score** is kept. The 0.55 accept and 0.40 "did you mean" thresholds are then applied to that score unchanged. The call is best-effort: a Gemini failure (quota, 503) or an English text equal to the mention keeps the original-text result.

**Request fields:** `mention` (required, the product words from NER).
**Model:** `GEMINI_MODEL` (`gemini-3.5-flash-lite`) · **JSON mode:** yes (`_gemini_json`) · **Response schema:** none (shape in prompt). Prompt constant: `TRANSLATE_MENTION_PROMPT` in `main.py`.

**Prompt (exact):**

```text
A customer of a small Pakistani shop wrote this product mention, which may be in English, Urdu script or Roman Urdu, and may be misspelled or describe the product instead of naming it.
Translate it into a short English product name (1 to 5 words) that a shop catalogue would use.
Rules:
- Translate only what the customer wrote. Do not add a brand, size or quantity that is not in the mention.
- Leave out quantities, units and filler words.
- Keep brand names as they are.
- If it is already an English product name, return it unchanged.
Return JSON only: {"english": "<short English product name>"}
Mention: {mention}
```

`{mention}` is the request's `mention` with surrounding whitespace removed.

**Gemini output (expected JSON):** `{"english": string}`

**Post-processing:** `english` is converted to a string and trimmed (missing → `""`; the backend then skips the second search).

**Endpoint response:** `{"english": string, "model": string}`. Under `AI_STUB_MODE` the prompt is not sent; the endpoint returns the mention unchanged with `model: "stub"`, so only the original-text search runs.
