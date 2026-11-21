"""
Tijara AI service (Module 5, Phase A).

FastAPI microservice that the Node/Express backend talks to over HTTP for
AI-dependent work. Phase A only proves the plumbing:

  * GET  /health          - liveness check, no external calls.
  * POST /generate-reply  - sends a plain message to Gemini and returns the
                            reply. This exists purely to confirm the Gemini
                            connection works. It is NOT real conversation
                            logic (no session, no NER, no intent) yet.

Run locally (from the ai-service/ directory):
    uvicorn main:app --reload --port 8000
"""

import base64
import hashlib
import json as _json
import os
import re

from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

import bundling  # Module 8 Apriori co-purchase mining (imports pandas/mlxtend)
import forecasting  # Module 9 ARIMA demand forecasting (imports pandas/statsmodels)
import marketing  # Module 7 caption/image helpers (no heavy imports)
import semantic  # tier-2 FAISS matching (heavy imports are lazy inside it)
import vendors  # Module 3 FE-6 vendor-recommendation justification (no heavy imports)

# Load ai-service/.env regardless of the process's working directory.
load_dotenv(os.path.join(os.path.dirname(__file__), ".env"))

# Pinned to a concrete model version (SRS v1.2 OE-6 / CON-4), NOT a "-latest"
# alias, so behaviour and accuracy figures stay reproducible. gemini-3.5-flash-lite
# is multimodal (text + vision) and fits the free-tier quota. Override with
# GEMINI_MODEL / VISION_MODEL in .env.
DEFAULT_MODEL = "gemini-3.5-flash-lite"

app = FastAPI(title="Tijara AI Service", version="0.1.0")

# The Gemini client is created lazily on first use so the service (and /health)
# still starts even when GEMINI_API_KEY is missing — matching how the backend
# treats optional integrations.
_genai_client = None


def get_gemini_client():
    """Return a cached google-genai client, or raise 503 if unconfigured."""
    global _genai_client
    if _genai_client is not None:
        return _genai_client

    api_key = os.getenv("GEMINI_API_KEY")
    if not api_key:
        raise HTTPException(
            status_code=503,
            detail="GEMINI_API_KEY is not set. Add it to ai-service/.env.",
        )

    # Imported here so a missing package surfaces only when Gemini is actually
    # used, not at import time / on /health.
    from google import genai

    _genai_client = genai.Client(api_key=api_key)
    return _genai_client


class GenerateReplyRequest(BaseModel):
    message: str = Field(..., min_length=1, description="Plain-text user message.")
    # Retailer business context (name, city, operating hours) so the model can
    # answer shop-specific questions from real facts instead of improvising.
    context: str = ""


class GenerateReplyResponse(BaseModel):
    reply: str
    model: str


def _stub_enabled() -> bool:
    return os.getenv("AI_STUB_MODE", "").lower() in ("1", "true", "yes")


def _gemini_json(prompt: str) -> dict:
    """Call Gemini in JSON mode and parse the response into a dict."""
    from google.genai import types

    client = get_gemini_client()
    model = os.getenv("GEMINI_MODEL", DEFAULT_MODEL)
    try:
        response = client.models.generate_content(
            model=model,
            contents=prompt,
            config=types.GenerateContentConfig(response_mime_type="application/json"),
        )
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=f"Gemini request failed: {exc}") from exc

    raw = (response.text or "").strip()
    try:
        parsed = _json.loads(raw)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(
            status_code=502, detail=f"Gemini returned non-JSON: {raw[:200]}"
        ) from exc
    if not isinstance(parsed, dict):
        raise HTTPException(status_code=502, detail="Gemini JSON was not an object.")
    return parsed


@app.get("/health")
def health():
    """Liveness probe. Reports whether a Gemini key is configured (never the key)."""
    return {
        "status": "ok",
        "service": "ai-service",
        "gemini_configured": bool(os.getenv("GEMINI_API_KEY")),
    }


@app.post("/generate-reply", response_model=GenerateReplyResponse)
def generate_reply(body: GenerateReplyRequest):
    """
    Send `message` to Gemini with a minimal prompt and return the reply.
    Connection smoke test only — real order-processing logic comes later.

    Module 5 Phase B: set AI_STUB_MODE=true to return a deterministic canned
    reply WITHOUT calling Gemini, so the backend's message-processing loop can be
    exercised offline (and in tests) without burning quota. Default off, so the
    Phase A real-Gemini path is unchanged.
    """
    if os.getenv("AI_STUB_MODE", "").lower() in ("1", "true", "yes"):
        # Offline/quota-safe fallback. A warm, on-brand shop reply (not a visible
        # "stub" string) that also nudges the customer toward placing an order, so
        # non-order messages still read naturally in a demo.
        low = body.message.lower()
        if any(g in low for g in ("salam", "assalam", "aoa", "hello", "hi", "hey")):
            reply = ("Wassalam! 😊 Welcome to our shop. Tell me what you'd like to "
                     "order — e.g. \"2 kg sugar and 1 cooking oil\" — and I'll get it ready.")
        else:
            reply = ("Thanks for your message! 😊 You can send me your order any time "
                     "(e.g. \"2 kg sugar and 1 oil\") and I'll prepare it for you.")
        return GenerateReplyResponse(reply=reply, model="stub")

    client = get_gemini_client()
    model = os.getenv("GEMINI_MODEL", DEFAULT_MODEL)

    # Use the retailer's real business context when provided, so shop-specific
    # questions (hours, location, contact) are answered from facts, never invented.
    base = body.context.strip() or "You are a helpful assistant for a Pakistani retail shop."
    prompt = (
        f"{base}\n\n"
        "Reply briefly and politely to the customer's message. If they ask about "
        "shop details (hours, location, contact), use ONLY the facts given above — "
        "never invent hours, an address, or a phone number.\n\n"
        f"Customer message: {body.message}"
    )

    try:
        response = client.models.generate_content(model=model, contents=prompt)
    except Exception as exc:  # noqa: BLE001 - surface any SDK/network error as 502
        raise HTTPException(
            status_code=502,
            detail=f"Gemini request failed: {exc}",
        ) from exc

    reply = (response.text or "").strip()
    if not reply:
        raise HTTPException(status_code=502, detail="Gemini returned an empty response.")

    return GenerateReplyResponse(reply=reply, model=model)


# ---------------------------------------------------------------------------
# Module 5 Phase C — keyword generation, NER/intent, tier-2 semantic matching
# ---------------------------------------------------------------------------


class GenerateKeywordsRequest(BaseModel):
    product_name: str = Field(..., min_length=1)
    description: str = ""
    # FE-2: keyword/synonym generation uses name, CATEGORY, and description.
    category: str = ""


class GenerateKeywordsResponse(BaseModel):
    keywords: list[str]
    language: str


@app.post("/generate-keywords", response_model=GenerateKeywordsResponse)
def generate_keywords(body: GenerateKeywordsRequest):
    """
    Gemini-generate search keywords/synonyms for a product in English, Urdu
    (script), and Roman Urdu, plus likely misspellings, so tier-1 keyword
    matching can catch many phrasings. AI_STUB_MODE returns tokenized fallbacks.
    """
    if _stub_enabled():
        toks = [
            t.lower()
            for t in re.split(r"\W+", f"{body.product_name} {body.category} {body.description}")
            if t
        ]
        return GenerateKeywordsResponse(
            keywords=list(dict.fromkeys(toks)), language="stub"
        )

    # Deliberately NO example product words in this prompt: an earlier version said
    # "for eggs include 'انڈے'", and the model copied انڈے into unrelated products
    # (onions, a lawn suit), which made tier-1 match the wrong product (SRS NF-09).
    prompt = (
        "You generate search keywords for ONE product sold in a Pakistani retail shop, "
        "so the shop's assistant can recognise the product however a customer names it "
        "in English, Urdu script or Roman Urdu (Urdu written in Latin letters).\n"
        "Return JSON only, in this shape:\n"
        '{"english": [string], "urdu_script": [string], "roman_urdu": [string], '
        '"misspellings": [string]}\n'
        "Rules:\n"
        "1. Every keyword must refer to THIS product only. Never include a word for a "
        "different item, even a related one.\n"
        "2. urdu_script: 3-6 entries written in correct, standard Urdu spelling, the way "
        "a Pakistani shopkeeper writes it on a shopping list. The FIRST entry must be the "
        "everyday Urdu name of the item. Use the right letters (for example aspirated "
        "letters with ھ, and ک / گ / خ correctly). Do not invent spellings.\n"
        "3. roman_urdu: 3-6 common Roman Urdu spellings of the everyday Urdu name.\n"
        "4. english: 2-5 entries - the name customers use plus close synonyms.\n"
        "5. misspellings: 2-4 likely typos of the English or Roman Urdu name.\n"
        "6. Always include the everyday name customers use for exactly this item, in "
        "all three forms, even if that word is short or common. Apart from that, do "
        "NOT output a bare category word that would also describe other products in "
        "the shop (such as a word meaning lentils, clothes, suit, shoes or vegetables "
        "when this item is one specific kind); keep the word that tells this product "
        "apart, e.g. its variety, colour, material or who it is for.\n"
        "7. Lowercase Latin text, no duplicates, no sizes or brand names unless they are "
        "how customers ask for it.\n\n"
        f"Product name: {body.product_name}\n"
        f"Category: {body.category}\n"
        f"Description: {body.description}"
    )
    data = _gemini_json(prompt)
    raw: list = []
    for field in ("english", "urdu_script", "roman_urdu", "misspellings", "keywords"):
        val = data.get(field) or []
        if isinstance(val, list):
            raw.extend(val)
    kws = [str(k).strip().lower() for k in raw if str(k).strip()]
    return GenerateKeywordsResponse(
        keywords=list(dict.fromkeys(kws)),
        language="multilingual",
    )


class ExtractIntentRequest(BaseModel):
    message: str = Field(..., min_length=1)
    # Module 5 Phase D: when a draft is awaiting confirmation, classify the reply
    # into draft-reply intents (CONFIRM/REJECT/CANCEL/MODIFY) on the SAME Gemini
    # surface instead of a separate classifier — one prompt, less drift.
    awaiting_confirmation: bool = False


class OrderItem(BaseModel):
    product_mention: str
    quantity: float = 1
    # Module 5 unit-aware ordering: the measurement unit the customer stated
    # (kg, g, liter, ml, piece, dozen, …) or "" when they gave a bare number.
    unit: str = ""
    # Module 4 product variants: descriptive modifiers that pick a variant of a
    # base product (color / size / material / karat …), e.g. ["blue", "medium"].
    # Empty when the customer named no variant attributes.
    attribute_terms: list[str] = []


class ExtractIntentResponse(BaseModel):
    intent: str
    items: list[OrderItem]


VALID_INTENTS = {"ORDER", "AVAILABILITY", "QUESTION", "GREETING", "COMPLAINT", "OTHER"}
VALID_DRAFT_REPLY_INTENTS = {"CONFIRM", "REJECT", "CANCEL", "MODIFY", "OTHER"}

# Phrases that signal a customer is ASKING about a product (availability / price)
# rather than ordering it — used by the offline stub classifier.
_AVAIL_MARKERS = (
    "in stock", "do you have", "do u have", "have any", "got any",
    "is there any", "available", "availability", "milega", "milay ga",
    "stock hai", "hai kya", "price", "how much", "kitne ka", "kitna hai",
)
# Question stopwords stripped when recovering a product mention from an
# availability question in the stub (e.g. "is rice available" -> "rice").
_Q_STOP = {
    "is", "are", "am", "the", "a", "an", "any", "you", "u", "your", "do",
    "does", "did", "have", "has", "there", "got", "kya", "koi", "aap", "hai",
    "of", "some", "please", "plz",
}


# Filler/connector words to strip from a captured product mention so the stub NER
# yields clean names ("sugar", not "sugar and" / "cooking oil chahiye").
_STUB_FILLER = {
    "and", "aur", "&", "plus", "also", "chahiye", "chaiye", "chahie", "chaie",
    "chahye", "please", "plz", "do", "de", "dedo", "dena", "dedena", "hai",
    "hain", "ka", "ki", "ke", "ko", "mujhe", "want", "need", "give", "me",
    "the", "some", "of", "kuch", "ek", "aik",
}


def _clean_mention(name: str) -> str:
    """Trim connectors/filler from a captured mention (stub NER only)."""
    words = name.strip().split()
    cut = []
    for w in words:
        if w.lower() in ("and", "aur", "&", "plus", ",", "+"):
            break  # a connector starts the next item — stop here
        cut.append(w)
    while cut and cut[-1].lower() in _STUB_FILLER:
        cut.pop()
    while cut and cut[0].lower() in _STUB_FILLER:
        cut.pop(0)
    return " ".join(cut).strip()


# Measurement units the stub NER recognizes (longest-first within each family so
# alternation prefers "kilograms" over "kg", "ml" over "l", etc.). The trailing
# \b in the pattern stops "l" from matching inside "lemon".
_UNIT_RE = (
    r"kilograms|kilogram|kilos|kilo|kgs|kg|grams|gram|gms|gm|mg|g|"
    r"millilitres|milliliters|millilitre|milliliter|litres|liters|litre|liter|ltr|ml|l|"
    r"pieces|piece|pcs|pc|packets|packet|packs|pack|dozens|dozen|bottles|bottle|units|unit"
)


def _extract_pairs(message: str) -> list[OrderItem]:
    """Pull {quantity, unit, product} triples from free text (shared by ORDER +
    AVAILABILITY stubs). unit is "" when the customer gave a bare number."""
    pairs = re.findall(
        rf"(\d+(?:\.\d+)?)\s*(?:({_UNIT_RE})\b)?\s*(?:of\s+)?([A-Za-z؀-ۿ][A-Za-z؀-ۿ ]*)",
        message,
        flags=re.IGNORECASE,
    )
    items: list[OrderItem] = []
    for q, unit, name in pairs:
        mention = _clean_mention(name)
        if mention:
            items.append(
                OrderItem(product_mention=mention, quantity=float(q), unit=(unit or "").lower())
            )
    return items


def _stub_intent(message: str) -> ExtractIntentResponse:
    """Deterministic rule-based intent for offline dev (AI_STUB_MODE)."""
    low = message.lower()
    if any(g in low for g in ("hello", "hi ", "salam", "assalam", "aoa")) and not re.search(
        r"\d", low
    ):
        return ExtractIntentResponse(intent="GREETING", items=[])

    # Availability/price question (asking, not ordering). Checked before ORDER so
    # "do you have 2 kg rice?" reads as an availability question, not an order.
    if any(m in low for m in _AVAIL_MARKERS):
        items = _extract_pairs(message)
        if not items:
            stripped = message
            for m in _AVAIL_MARKERS:
                stripped = re.sub(re.escape(m), " ", stripped, flags=re.IGNORECASE)
            toks = [t for t in re.split(r"\W+", stripped) if t and t.lower() not in _Q_STOP]
            mention = " ".join(toks).strip()
            if mention:
                items = [OrderItem(product_mention=mention, quantity=1)]
        if items:
            return ExtractIntentResponse(intent="AVAILABILITY", items=items)

    items = _extract_pairs(message)
    if items:
        return ExtractIntentResponse(intent="ORDER", items=items)
    if "?" in message:
        return ExtractIntentResponse(intent="QUESTION", items=[])
    return ExtractIntentResponse(intent="OTHER", items=[])


def _stub_draft_reply(message: str) -> ExtractIntentResponse:
    """Deterministic draft-reply classification for offline dev (AI_STUB_MODE).
    Recognizes English, Roman-Urdu, and common Urdu-script yes/no tokens; real
    Gemini handles the long tail."""
    low = message.lower()
    # Urdu-script yes/no tokens (case has no effect on Urdu, but keep them explicit).
    cancel_ur = ("نہیں", "منسوخ", "رہنے")
    confirm_ur = ("ہاں", "جی", "ٹھیک")
    # Check negations/cancel first so they win over any incidental token.
    if any(w in low for w in ("nahi", "cancel", "reject", "rehne", "no ", "nope")) or low.strip() in ("no", "n") or any(w in message for w in cancel_ur):
        return ExtractIntentResponse(intent="CANCEL", items=[])
    if any(w in low for w in ("yes", "haan", "han", "ji", "theek", "thik", "ok", "okay", "confirm", "acha", "done")) or any(w in message for w in confirm_ur):
        return ExtractIntentResponse(intent="CONFIRM", items=[])
    if re.search(r"\d", low) or any(w in low for w in ("add", "karo", "kardo", "change", "badlo", "aur", "modify")):
        # Reuse the ORDER extractor to pull the new desired items.
        return ExtractIntentResponse(intent="MODIFY", items=_stub_intent(message).items)
    return ExtractIntentResponse(intent="OTHER", items=[])


def _parse_items(data: dict) -> list[OrderItem]:
    items: list[OrderItem] = []
    for it in data.get("items") or []:
        mention = str(it.get("product_mention", "")).strip()
        if not mention:
            continue
        try:
            qty = float(it.get("quantity", 1) or 1)
        except (TypeError, ValueError):
            qty = 1
        unit = str(it.get("unit", "") or "").strip().lower()
        raw_attrs = it.get("attribute_terms") or []
        attrs = (
            [str(a).strip() for a in raw_attrs if str(a).strip()]
            if isinstance(raw_attrs, list)
            else []
        )
        items.append(
            OrderItem(
                product_mention=mention,
                quantity=qty if qty > 0 else 1,
                unit=unit,
                attribute_terms=attrs,
            )
        )
    return items


@app.post("/extract-order-intent", response_model=ExtractIntentResponse)
def extract_order_intent(body: ExtractIntentRequest):
    """
    Two modes. Default: classify intent (ORDER / QUESTION / GREETING / COMPLAINT /
    OTHER) and, for ORDERs, extract {product_mention, quantity} pairs. With
    awaiting_confirmation=true (Phase D): classify a reply to a pending draft into
    CONFIRM / REJECT / CANCEL / MODIFY / OTHER (items carry the new order on
    MODIFY). Handles English, Urdu, Roman Urdu. Structured JSON out. AI_STUB_MODE
    uses rule-based stubs.
    """
    if body.awaiting_confirmation:
        if _stub_enabled():
            return _stub_draft_reply(body.message)
        prompt = (
            "A customer has an order draft awaiting confirmation. Classify their reply.\n"
            'Return JSON only: {"intent": one of [CONFIRM, REJECT, CANCEL, MODIFY, OTHER], '
            '"items": [{"product_mention": string, "quantity": number}]}.\n'
            "CONFIRM = agree/accept (yes, haan, ji, theek hai, ok). "
            "REJECT or CANCEL = decline or cancel (no, nahi, cancel, rehne do). "
            "MODIFY = change quantities or add/remove products; put the NEW desired items in "
            '`items` (e.g. "make it 3", "aur 2 rice add karo"). OTHER = anything else. '
            "Handle English, Urdu, and Roman Urdu.\n\n"
            f"Message: {body.message}"
        )
        data = _gemini_json(prompt)
        intent = str(data.get("intent", "OTHER")).upper()
        if intent not in VALID_DRAFT_REPLY_INTENTS:
            intent = "OTHER"
        items = _parse_items(data) if intent == "MODIFY" else []
        return ExtractIntentResponse(intent=intent, items=items)

    if _stub_enabled():
        return _stub_intent(body.message)

    prompt = (
        "You are an order-taking assistant for a Pakistani retail shop. Classify the "
        "customer message and extract any products mentioned. The message may be English, "
        "Urdu (Urdu script), or Roman Urdu.\n"
        'Return JSON only: {"intent": one of [ORDER, AVAILABILITY, QUESTION, GREETING, '
        'COMPLAINT, OTHER], "items": [{"product_mention": string, "quantity": number, '
        '"unit": string, "attribute_terms": [string]}]}.\n'
        "Intents: ORDER = the customer wants to BUY / place an order (e.g. 'I want 2 kg "
        "sugar', 'send me rice', 'mujhe cheeni chahiye'). AVAILABILITY = the customer is "
        "only ASKING whether a product is available / in stock / its price, WITHOUT placing "
        "an order (e.g. 'do you have biscuits?', 'is rice available?', 'kya cheeni hai?', "
        "'biscuit ka price kya hai?'). QUESTION = a non-product question. GREETING / "
        "COMPLAINT / OTHER as usual.\n"
        "Rules: put products in `items` for BOTH ORDER and AVAILABILITY (empty otherwise). "
        "`product_mention` is the product as the customer referred to it (keep their words/"
        "language). If quantity isn't stated, use 1. `unit` is the measurement unit the "
        "customer stated for that item (kg, g, gram, liter, litre, ml, piece, dozen, packet, "
        "…) normalized to a short token, or \"\" if they gave a bare count / no unit. "
        "E.g. '2 kg cheeni' -> product_mention 'cheeni', quantity 2, unit 'kg'; '3 rice' -> "
        "quantity 3, unit ''; '500g chai' -> quantity 500, unit 'g'.\n"
        "`attribute_terms` lists any descriptive VARIANT words the customer used that pick a "
        "specific version of a product — colour (blue, red, kaala), size (small/medium/large, "
        "S/M/L, chota/bara), material, karat, etc. Keep the core product in `product_mention` "
        "AND still list those words here. E.g. 'a blue medium t-shirt' -> product_mention "
        "'t-shirt', attribute_terms ['blue', 'medium']; '22k gold ring' -> product_mention "
        "'gold ring', attribute_terms ['22k']. Use [] when no such words are present.\n\n"
        f"Message: {body.message}"
    )
    data = _gemini_json(prompt)
    intent = str(data.get("intent", "OTHER")).upper()
    if intent not in VALID_INTENTS:
        intent = "OTHER"
    items = _parse_items(data) if intent in ("ORDER", "AVAILABILITY") else []
    return ExtractIntentResponse(intent=intent, items=items)


class ExtractImageRequest(BaseModel):
    # Base64-encoded image bytes the customer sent, plus its mime type and any
    # caption they typed with it.
    image_base64: str = Field(..., min_length=1)
    mime_type: str = "image/jpeg"
    caption: str = ""


def _gemini_json_image(prompt: str, image_b64: str, mime: str) -> dict:
    """Call Gemini vision (text prompt + image) in JSON mode and parse the result."""
    from google.genai import types

    client = get_gemini_client()
    # Flash models are multimodal (image in, text out). Override with VISION_MODEL
    # if a different vision-capable model is preferred.
    model = os.getenv("VISION_MODEL", os.getenv("GEMINI_MODEL", DEFAULT_MODEL))
    try:
        img_bytes = base64.b64decode(image_b64)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=422, detail=f"Invalid image_base64: {exc}") from exc
    contents = [prompt, types.Part.from_bytes(data=img_bytes, mime_type=mime)]
    try:
        response = client.models.generate_content(
            model=model,
            contents=contents,
            config=types.GenerateContentConfig(response_mime_type="application/json"),
        )
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=f"Gemini vision request failed: {exc}") from exc

    raw = (response.text or "").strip()
    try:
        parsed = _json.loads(raw)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=f"Gemini returned non-JSON: {raw[:200]}") from exc
    if not isinstance(parsed, dict):
        raise HTTPException(status_code=502, detail="Gemini JSON was not an object.")
    return parsed


@app.post("/extract-order-from-image", response_model=ExtractIntentResponse)
def extract_order_from_image(body: ExtractImageRequest):
    """
    Vision NER for image orders (Module 5). Look at the customer's photo and
    identify the retail PRODUCT(S) they want plus quantities if visible, returning
    the SAME {intent, items} shape as /extract-order-intent so Node runs the
    identical match-product -> stock -> draft-order pipeline. The image may be a
    single product, several products, a shopping list, or a shared promo/ad
    picture. AI_STUB_MODE can't see images, so it falls back to the caption.
    """
    if _stub_enabled():
        if body.caption.strip():
            return _stub_intent(body.caption)
        return ExtractIntentResponse(intent="OTHER", items=[])

    caption_line = (
        f'The customer also typed this caption with the image: "{body.caption}"\n'
        if body.caption.strip()
        else ""
    )
    prompt = (
        "You are an order-taking assistant for a Pakistani retail shop. The customer "
        "sent an IMAGE. Look at it and identify the grocery/retail PRODUCT(S) they want "
        "to order, and the quantity of each if it is visible or written. The image may be "
        "a photo of one product, several products, a handwritten or typed shopping list, "
        "or a promotional/advertisement picture of an item.\n"
        + caption_line
        + 'Return JSON only: {"intent": one of [ORDER, AVAILABILITY, OTHER], '
        '"items": [{"product_mention": string, "quantity": number, "unit": string, '
        '"attribute_terms": [string]}]}.\n'
        "intent = ORDER when the customer clearly wants to BUY the item(s) shown (a shared "
        "product photo/ad or a shopping list counts as an ORDER). AVAILABILITY if the caption "
        "only ASKS whether it is available / its price. OTHER if no product can be identified.\n"
        "product_mention = the product as a shopper would name it (English or Roman Urdu; read "
        "any visible label/text on the image). If a quantity is not shown, use 1. `unit` is the "
        "measurement unit shown/written for that item (kg, g, liter, ml, piece, dozen, …) as a "
        "short token, or \"\" if none is visible. `attribute_terms` lists any variant words "
        "visible/stated that pick a version of the product (colour, size S/M/L, material, "
        "karat), e.g. ['blue', 'medium']; keep the core product in product_mention and use [] "
        "when none apply.\n"
    )
    data = _gemini_json_image(prompt, body.image_base64, body.mime_type)
    intent = str(data.get("intent", "OTHER")).upper()
    if intent not in ("ORDER", "AVAILABILITY", "OTHER"):
        intent = "OTHER"
    items = _parse_items(data) if intent in ("ORDER", "AVAILABILITY") else []
    # No identifiable product -> OTHER (caller asks the customer to type the order).
    if intent in ("ORDER", "AVAILABILITY") and not items:
        intent = "OTHER"
    return ExtractIntentResponse(intent=intent, items=items)


class MatchProductRequest(BaseModel):
    retailer_id: str = Field(..., min_length=1)
    query: str = Field(..., min_length=1)
    top_n: int = 5


@app.post("/match-product")
def match_product(body: MatchProductRequest):
    """Tier-2 semantic match against the retailer's FAISS index (Node owns tier-1)."""
    try:
        return semantic.match(body.retailer_id, body.query, body.top_n)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=f"Semantic match failed: {exc}") from exc


class TranslateMentionRequest(BaseModel):
    mention: str = Field(..., min_length=1)


class TranslateMentionResponse(BaseModel):
    english: str
    model: str


# P-7 (NF-10 / FR-42). The multilingual MiniLM embedder scores correct Urdu-script
# and Roman-Urdu paraphrases too low, so on a tier-1 miss Node also searches with
# an English rendering of the mention and keeps the higher score.
TRANSLATE_MENTION_PROMPT = (
    "A customer of a small Pakistani shop wrote this product mention, which may be "
    "in English, Urdu script or Roman Urdu, and may be misspelled or describe the "
    "product instead of naming it.\n"
    "Translate it into a short English product name (1 to 5 words) that a shop "
    "catalogue would use.\n"
    "Rules:\n"
    "- Translate only what the customer wrote. Do not add a brand, size or quantity "
    "that is not in the mention.\n"
    "- Leave out quantities, units and filler words.\n"
    "- Keep brand names as they are.\n"
    "- If it is already an English product name, return it unchanged.\n"
    'Return JSON only: {{"english": "<short English product name>"}}\n'
    "Mention: {mention}"
)


@app.post("/translate-mention", response_model=TranslateMentionResponse)
def translate_mention(body: TranslateMentionRequest):
    """Translate a product mention to a short English product name (P-7).
    AI_STUB_MODE returns the mention unchanged (Node then skips the second search)."""
    mention = body.mention.strip()
    if _stub_enabled():
        return TranslateMentionResponse(english=mention, model="stub")
    data = _gemini_json(TRANSLATE_MENTION_PROMPT.format(mention=mention))
    english = str(data.get("english") or "").strip()
    return TranslateMentionResponse(
        english=english, model=os.getenv("GEMINI_MODEL", DEFAULT_MODEL)
    )


class RebuildProduct(BaseModel):
    product_id: str
    text: str


class RebuildIndexRequest(BaseModel):
    retailer_id: str = Field(..., min_length=1)
    products: list[RebuildProduct]


@app.post("/rebuild-index")
def rebuild_index(body: RebuildIndexRequest):
    """(Re)build the retailer's FAISS index from the catalog corpus Node supplies."""
    try:
        return semantic.rebuild_index(
            body.retailer_id, [p.model_dump() for p in body.products]
        )
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=f"Index rebuild failed: {exc}") from exc


# ---------------------------------------------------------------------------
# Module 7 — AI Marketing Content Generator (captions + promotional images)
# ---------------------------------------------------------------------------


class GenerateCaptionRequest(BaseModel):
    product_name: str = Field(..., min_length=1)
    description: str = ""
    category: str = ""
    campaign_type: str = Field(..., min_length=1)
    additional_instructions: str = ""
    # SRS UC-56 A-1: variation count is an implementation detail; default 3.
    num_variations: int = Field(3, ge=1, le=5)


class GenerateCaptionResponse(BaseModel):
    captions: list[str]
    model: str


@app.post("/generate-caption", response_model=GenerateCaptionResponse)
def generate_caption(body: GenerateCaptionRequest):
    """
    FR-64 — generate promotional social-media captions for a product + campaign.
    Returns a structured array of caption strings (not prose). AI_STUB_MODE returns
    deterministic campaign-aware placeholders so the whole flow is testable while
    the Gemini key is quota-blocked (see CLAUDE.md); the real path takes over as
    soon as the key works — no code change.
    """
    if _stub_enabled():
        captions = marketing.stub_captions(
            body.product_name,
            body.category,
            body.campaign_type,
            body.additional_instructions,
            body.num_variations,
        )
        return GenerateCaptionResponse(captions=captions, model="stub")

    prompt = marketing.caption_prompt(
        body.product_name,
        body.description,
        body.category,
        body.campaign_type,
        body.additional_instructions,
        body.num_variations,
    )
    data = _gemini_json(prompt)
    captions = [str(c).strip() for c in (data.get("captions") or []) if str(c).strip()]
    if not captions:
        raise HTTPException(status_code=502, detail="Gemini returned no captions.")
    return GenerateCaptionResponse(
        captions=captions[: body.num_variations],
        model=os.getenv("GEMINI_MODEL", DEFAULT_MODEL),
    )


class StyleCandidate(BaseModel):
    """A StyleTemplate row Node fetched from the DB (by category/event)."""
    style_id: str = ""
    name: str = ""
    style: str = ""
    category: str = ""
    event_season: str = ""
    colors: dict = {}
    typography_notes: str = ""
    layout_notes: str = ""
    layout_key: str = "podium"


class GenerateImageRequest(BaseModel):
    product_name: str = Field(..., min_length=1)
    description: str = ""
    category: str = ""
    campaign_type: str = Field(..., min_length=1)
    # Event/season (Node infers from campaign_type or a retailer field) — drives
    # style selection alongside category.
    event: str = ""
    price: str | None = None
    # Retailer's creative direction — feeds BOTH the composite subheadline and the
    # Gemini prompt, so it genuinely changes the output.
    additional_instructions: str = ""
    # The retailer's REAL uploaded product photo (base64) — the hero / image-to-
    # image reference. Optional (name-only fallback layout when absent).
    product_image_base64: str | None = None
    shop_name: str = ""
    contact: str = ""
    # Retailer branding (Module 7) auto-applied to the image. brand_accent_color
    # (#RRGGBB) overrides the StyleTemplate palette's accent/CTA; brand_logo_base64
    # is overlaid in a consistent corner. Both None -> default StyleTemplate look.
    brand_accent_color: str | None = None
    brand_logo_base64: str | None = None
    # Candidate styles from the shared StyleTemplate library (Node fetched them).
    style_candidates: list[StyleCandidate] = []
    num_variations: int = Field(3, ge=1, le=5)


class GeneratedImage(BaseModel):
    mime_type: str
    extension: str
    base64: str
    hash: str
    variant: int
    # Which style/layout produced this option, + the exact prompt used (for the
    # real path). Persisted so the retailer/SRS can see the variation is real.
    style_name: str = ""
    style_key: str = ""
    layout_key: str = ""
    prompt: str = ""


class GenerateImageResponse(BaseModel):
    images: list[GeneratedImage]
    selected_styles: list[dict]
    model: str


# A tiny built-in style set so image generation still works if Node sends no
# candidates (keeps the ai-service self-sufficient / testable standalone).
_DEFAULT_STYLES = [
    {"name": "Fresh Grocery Split", "style": "bold", "category": "general", "event_season": "general",
     "layout_key": "split", "colors": {"brand": "#1f9d55", "panel": "#eaf6ee", "accent": "#f5a201", "cta": "#f5a201", "ink": "#123a22"},
     "typography_notes": "Chunky friendly bold sans.", "layout_notes": "Diagonal two-tone, product on colour side."},
    {"name": "Tech Modern Podium", "style": "modern", "category": "general", "event_season": "general",
     "layout_key": "podium", "colors": {"brand": "#0ea5b7", "panel": "#e9f8fb", "accent": "#f97316", "cta": "#0ea5b7", "ink": "#0b3a41"},
     "typography_notes": "Clean geometric sans.", "layout_notes": "Product on a glossy podium, studio backdrop."},
    {"name": "Bold Sale Poster", "style": "bold", "category": "general", "event_season": "general",
     "layout_key": "poster", "colors": {"brand": "#0f172a", "panel": "#f1f5f9", "accent": "#facc15", "cta": "#facc15", "ink": "#0f172a"},
     "typography_notes": "Heavy black headline.", "layout_notes": "Loud poster, big % badge."},
    {"name": "Elegant Frame", "style": "luxury", "category": "general", "event_season": "general",
     "layout_key": "frame", "colors": {"brand": "#1c1917", "panel": "#faf7f0", "accent": "#c8a24a", "cta": "#c8a24a", "ink": "#1c1917"},
     "typography_notes": "Thin serif, gold accents.", "layout_notes": "Product centered in an ornamental frame."},
]


# Image generation strategy, decoupled from AI_STUB_MODE (which governs Gemini
# TEXT). "composite" (default) = the deterministic style-driven Pillow layouts
# (layouts.py); "gemini" = REAL image-to-image via gemini-2.5-flash-image. Both
# consume the SAME style selection so they can't drift.
def _image_gen_mode() -> str:
    return os.getenv("IMAGE_GEN_MODE", "composite").strip().lower()


def _gemini_image(prompt: str, photo_bytes: bytes | None) -> bytes:
    """Real path: call the native Gemini image model (image + text -> image),
    keeping the retailer's real product photo as the reference. Raises on failure
    (e.g. 429 when billing isn't enabled) so the caller degrades honestly."""
    from google.genai import types

    client = get_gemini_client()
    model = os.getenv("IMAGE_MODEL", "gemini-2.5-flash-image")
    contents: list = [prompt]
    if photo_bytes:
        contents.append(types.Part.from_bytes(data=photo_bytes, mime_type="image/png"))
    try:
        resp = client.models.generate_content(model=model, contents=contents)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=f"Gemini image generation failed: {exc}") from exc
    for part in resp.candidates[0].content.parts:
        inline = getattr(part, "inline_data", None)
        if inline and inline.data:
            return inline.data
    raise HTTPException(status_code=502, detail="Gemini returned no image part.")


@app.post("/generate-image", response_model=GenerateImageResponse)
def generate_image(body: GenerateImageRequest):
    """
    FR-63 — generate ≥3 DISTINCT promotional design options for the retailer's
    real product, driven by the StyleTemplate library.

    Per request we select diverse styles (weighted-random rotation) and, per
    option, either render a distinct Pillow LAYOUT (IMAGE_GEN_MODE=composite,
    default) or call the REAL gemini-2.5-flash-image image-to-image model
    (IMAGE_GEN_MODE=gemini). The same style selection + constructed prompt feed
    both paths. Returns each option's image + the style + the exact prompt used.
    """
    mode = _image_gen_mode()

    photo_bytes = None
    if body.product_image_base64:
        try:
            photo_bytes = base64.b64decode(body.product_image_base64)
        except Exception as exc:  # noqa: BLE001
            raise HTTPException(
                status_code=422, detail=f"product_image_base64 is not valid base64: {exc}"
            ) from exc

    # Retailer branding (Module 7). A bad/undecodable logo is ignored (branding is
    # additive and must never fail generation); the accent colour is passed through
    # and validated (hex) downstream.
    logo_bytes = None
    if body.brand_logo_base64:
        try:
            logo_bytes = base64.b64decode(body.brand_logo_base64)
        except Exception:  # noqa: BLE001
            logo_bytes = None

    candidates = [c.model_dump() for c in body.style_candidates] or _DEFAULT_STYLES
    # At least 3 distinct design options (SRS: multiple variations to choose from).
    n = min(max(body.num_variations, 3), len(candidates), 5)
    styles = marketing.select_styles(candidates, body.category, body.event, n) or [_DEFAULT_STYLES[0]]

    images: list[GeneratedImage] = []
    for i, st in enumerate(styles):
        prompt = marketing.build_image_prompt(
            body.product_name, body.category, body.description, body.campaign_type,
            body.event, body.additional_instructions, body.price, body.shop_name,
            body.contact, st,
            brand_accent_color=body.brand_accent_color, has_logo=logo_bytes is not None,
        )
        if mode == "gemini":
            png = _gemini_image(prompt, photo_bytes)
        else:
            try:
                png = marketing.render_composite(
                    st, photo_bytes, body.product_name, body.category, body.campaign_type,
                    body.price, body.additional_instructions, body.shop_name, body.contact,
                    brand_accent_color=body.brand_accent_color, logo_bytes=logo_bytes,
                )
            except Exception as exc:  # noqa: BLE001
                raise HTTPException(status_code=502, detail=f"Image render failed: {exc}") from exc
        images.append(GeneratedImage(
            mime_type="image/png", extension="png",
            base64=base64.b64encode(png).decode("ascii"),
            hash=hashlib.sha1(png).hexdigest()[:12], variant=i,
            style_name=str(st.get("name", "")), style_key=str(st.get("style", "")),
            layout_key=str(st.get("layout_key", "podium")), prompt=prompt,
        ))

    return GenerateImageResponse(
        images=images,
        selected_styles=styles,
        model="gemini-2.5-flash-image" if mode == "gemini" else "composite-styled",
    )


# ---------------------------------------------------------------------------
# Module 8 — bundle-combo promotional content (reuses the Module 7 pipeline).
# Caption = Gemini text describing the COMBO; image = deterministic COLLAGE of
# the real product photos (never an AI fusion of multiple photos — see brief).
# ---------------------------------------------------------------------------


class GenerateBundleCaptionRequest(BaseModel):
    bundle_name: str = Field(..., min_length=1)
    product_names: list[str] = []
    price: str | None = None
    campaign_type: str = "bundle offer"
    additional_instructions: str = ""
    num_variations: int = Field(3, ge=1, le=5)


@app.post("/generate-bundle-caption", response_model=GenerateCaptionResponse)
def generate_bundle_caption(body: GenerateBundleCaptionRequest):
    """Combo-aware captions for a formalized bundle. AI_STUB_MODE returns
    deterministic bundle placeholders; otherwise real Gemini text."""
    if _stub_enabled():
        captions = marketing.stub_bundle_captions(
            body.bundle_name, body.product_names, body.price,
            body.campaign_type, body.additional_instructions, body.num_variations,
        )
        return GenerateCaptionResponse(captions=captions, model="stub")

    prompt = marketing.bundle_caption_prompt(
        body.bundle_name, body.product_names, body.price,
        body.campaign_type, body.additional_instructions, body.num_variations,
    )
    data = _gemini_json(prompt)
    captions = [str(c).strip() for c in (data.get("captions") or []) if str(c).strip()]
    if not captions:
        raise HTTPException(status_code=502, detail="Gemini returned no captions.")
    return GenerateCaptionResponse(
        captions=captions[: body.num_variations],
        model=os.getenv("GEMINI_MODEL", DEFAULT_MODEL),
    )


class GeneratePromotionCaptionRequest(BaseModel):
    product_name: str = Field(..., min_length=1)
    description: str = ""
    category: str = ""
    discount_percent: float = 0
    original_price: str = ""
    discounted_price: str = ""
    campaign_type: str = "sale"
    additional_instructions: str = ""
    num_variations: int = Field(3, ge=1, le=5)


@app.post("/generate-promotion-caption", response_model=GenerateCaptionResponse)
def generate_promotion_caption(body: GeneratePromotionCaptionRequest):
    """Module 8 — discount-aware captions for an APPLIED promotion. References the
    real percentage + was/now prices. AI_STUB_MODE returns deterministic discount
    placeholders (still figure-accurate); otherwise real Gemini text."""
    if _stub_enabled():
        captions = marketing.stub_promotion_captions(
            body.product_name, body.category, body.discount_percent,
            body.original_price, body.discounted_price,
            body.campaign_type, body.additional_instructions, body.num_variations,
        )
        return GenerateCaptionResponse(captions=captions, model="stub")

    prompt = marketing.promotion_caption_prompt(
        body.product_name, body.description, body.category, body.discount_percent,
        body.original_price, body.discounted_price,
        body.campaign_type, body.additional_instructions, body.num_variations,
    )
    data = _gemini_json(prompt)
    captions = [str(c).strip() for c in (data.get("captions") or []) if str(c).strip()]
    if not captions:
        raise HTTPException(status_code=502, detail="Gemini returned no captions.")
    return GenerateCaptionResponse(
        captions=captions[: body.num_variations],
        model=os.getenv("GEMINI_MODEL", DEFAULT_MODEL),
    )


class BundleImageProduct(BaseModel):
    name: str = ""
    image_base64: str | None = None


class GenerateBundleImageRequest(BaseModel):
    bundle_name: str = Field(..., min_length=1)
    products: list[BundleImageProduct] = []
    price: str | None = None
    campaign_type: str = "bundle offer"
    additional_instructions: str = ""
    shop_name: str = ""
    contact: str = ""
    # Retailer branding (Module 7) — same as /generate-image: accent colour
    # overrides the palette's accent/CTA; logo is overlaid in a consistent corner.
    brand_accent_color: str | None = None
    brand_logo_base64: str | None = None
    style_candidates: list[StyleCandidate] = []
    num_variations: int = Field(3, ge=1, le=5)


@app.post("/generate-bundle-image", response_model=GenerateImageResponse)
def generate_bundle_image(body: GenerateBundleImageRequest):
    """
    Render promotional COLLAGE options for a bundle: the real product photos laid
    out side-by-side / in a grid with the combined price. Deterministic Pillow
    compositing (NOT gemini-2.5-flash-image) — fusing multiple real product
    photos into one AI scene is unreliable and out of scope. Each option uses a
    different selected style palette so the variants look distinct.
    """
    names: list[str] = []
    photos: list[bytes | None] = []
    for p in body.products:
        names.append(p.name)
        if p.image_base64:
            try:
                photos.append(base64.b64decode(p.image_base64))
            except Exception:  # noqa: BLE001 — a bad photo just falls back to a name tile
                photos.append(None)
        else:
            photos.append(None)

    # Retailer branding (Module 7). A bad/undecodable logo is ignored (branding is
    # additive and must never fail generation).
    logo_bytes = None
    if body.brand_logo_base64:
        try:
            logo_bytes = base64.b64decode(body.brand_logo_base64)
        except Exception:  # noqa: BLE001
            logo_bytes = None

    candidates = [c.model_dump() for c in body.style_candidates] or _DEFAULT_STYLES
    n = min(max(body.num_variations, 1), len(candidates), 5)
    styles = marketing.select_styles(candidates, "general", body.campaign_type, n) or [_DEFAULT_STYLES[0]]

    images: list[GeneratedImage] = []
    for i, st in enumerate(styles):
        try:
            png = marketing.render_bundle(
                st, photos, names, body.bundle_name, body.price,
                body.campaign_type, body.additional_instructions, body.shop_name, body.contact,
                brand_accent_color=body.brand_accent_color, logo_bytes=logo_bytes,
            )
        except Exception as exc:  # noqa: BLE001
            raise HTTPException(status_code=502, detail=f"Bundle render failed: {exc}") from exc
        brand_ctx = ""
        if marketing._is_hex(body.brand_accent_color):
            brand_ctx += f" Use brand accent colour {body.brand_accent_color} as the primary highlight."
        if logo_bytes is not None:
            brand_ctx += " Keep the bottom-right corner clear for the retailer's logo."
        prompt = (
            f"Bundle collage for '{body.bundle_name}' combining "
            f"{', '.join(n2 for n2 in names if n2)} at Rs {body.price} "
            f"in the '{st.get('name', '')}' style.{brand_ctx}"
        )
        images.append(GeneratedImage(
            mime_type="image/png", extension="png",
            base64=base64.b64encode(png).decode("ascii"),
            hash=hashlib.sha1(png).hexdigest()[:12], variant=i,
            style_name=str(st.get("name", "")), style_key=str(st.get("style", "")),
            layout_key="bundle-collage", prompt=prompt,
        ))

    return GenerateImageResponse(images=images, selected_styles=styles, model="bundle-collage")


# ---------------------------------------------------------------------------
# Module 3 (FE-6) — AI-generated vendor recommendation justification.
# Node picks the vendor deterministically (composite_score + offer + stock
# urgency); here we only phrase WHY. Real Gemini text or an AI_STUB_MODE template.
# ---------------------------------------------------------------------------


class RecommendVendorRequest(BaseModel):
    product_name: str = Field(..., min_length=1)
    category: str = ""
    current_stock: int = 0
    low_stock_threshold: int = 0
    # The winning vendor + its offer for THIS product (Node computed the pick).
    vendor: dict = {}
    # How many active vendors that stock the product were compared.
    candidate_count: int = 1
    additional_instructions: str = ""


class RecommendVendorResponse(BaseModel):
    justification: str
    model: str


@app.post("/recommend-vendor", response_model=RecommendVendorResponse)
def recommend_vendor(body: RecommendVendorRequest):
    """
    Turn the chosen vendor + facts into a natural-language sourcing justification
    (FE-6). Real Gemini text when a key is configured; a faithful deterministic
    template under AI_STUB_MODE. The vendor choice + all figures are supplied by
    Node — we never invent them.
    """
    if _stub_enabled():
        text = vendors.stub_vendor_justification(
            body.product_name, body.current_stock, body.low_stock_threshold,
            body.vendor, body.candidate_count,
        )
        return RecommendVendorResponse(justification=text, model="stub")

    prompt = vendors.vendor_prompt(
        body.product_name, body.category, body.current_stock,
        body.low_stock_threshold, body.vendor, body.candidate_count,
        body.additional_instructions,
    )
    data = _gemini_json(prompt)
    text = str(data.get("justification", "")).strip()
    if not text:
        raise HTTPException(status_code=502, detail="Gemini returned no justification.")
    return RecommendVendorResponse(
        justification=text, model=os.getenv("GEMINI_MODEL", DEFAULT_MODEL)
    )


# ---------------------------------------------------------------------------
# Module 8 — Bundling & Promotion Optimizer (Apriori co-purchase mining)
# ---------------------------------------------------------------------------


class SuggestBundlesRequest(BaseModel):
    # Echoed back for logging only; the DB/tenant scoping stays in Node.
    retailer_id: str = ""
    # One basket per order: the set of product ids bought in that order.
    transactions: list[list[str]] = []
    # All optional — omit to use the tuned defaults in bundling.py.
    min_orders: int | None = None
    min_multi_item_orders: int | None = None
    min_support: float | None = None
    min_confidence: float | None = None
    min_lift: float | None = None
    max_suggestions: int | None = None
    max_bundle_size: int | None = None


@app.post("/suggest-bundles")
def suggest_bundles(body: SuggestBundlesRequest):
    """
    Mine frequently co-purchased product combinations (Apriori) from a retailer's
    order baskets and return candidate bundles scored by support/confidence/lift.

    Returns ``sufficient_data=false`` (and no bundles) when there aren't enough
    orders to mine meaningfully — see bundling.py for the thresholds. This is pure
    ML: no Gemini, so it runs regardless of AI_STUB_MODE / quota.
    """
    # Forward only the overrides the caller actually set, so bundling.py's
    # defaults apply otherwise.
    overrides = {
        k: v
        for k, v in {
            "min_orders": body.min_orders,
            "min_multi_item_orders": body.min_multi_item_orders,
            "min_support": body.min_support,
            "min_confidence": body.min_confidence,
            "min_lift": body.min_lift,
            "max_suggestions": body.max_suggestions,
            "max_bundle_size": body.max_bundle_size,
        }.items()
        if v is not None
    }
    try:
        result = bundling.suggest_bundles(body.transactions, **overrides)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=f"Bundle mining failed: {exc}") from exc
    result["retailer_id"] = body.retailer_id
    return result


# ---------------------------------------------------------------------------
# Module 9 — Demand Forecasting (ARIMA) + AI-interpreted restocking advice
# ---------------------------------------------------------------------------


class SaleRecord(BaseModel):
    # One confirmed-sale record (one order line) Node pulled from the DB.
    date: str
    quantity: float = 1


class ForecastDemandRequest(BaseModel):
    # retailer_id/product_id are echoed for logging only — tenant scoping and the
    # DB read stay in Node, which hands us just the anonymised sale records.
    retailer_id: str = ""
    product_id: str = ""
    sales: list[SaleRecord] = []
    granularity: str = "weekly"
    horizon: int = Field(4, ge=1, le=52)
    min_records: int | None = None


@app.post("/forecast-demand")
def forecast_demand_endpoint(body: ForecastDemandRequest):
    """
    Fit an ARIMA model to a product's confirmed-sale history and forecast the next
    ``horizon`` periods. Returns ``sufficient_data=false`` (and no forecast) when
    there are fewer than min_records raw sales — the honest insufficient-data
    contract shared with Module 8. Pure statistics: no Gemini, so it runs
    regardless of AI_STUB_MODE / quota.
    """
    kwargs: dict = {"granularity": body.granularity, "horizon": body.horizon}
    if body.min_records is not None:
        kwargs["min_records"] = body.min_records
    try:
        result = forecasting.forecast_demand(
            [s.model_dump() for s in body.sales], **kwargs
        )
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=f"Forecast failed: {exc}") from exc
    result["retailer_id"] = body.retailer_id
    result["product_id"] = body.product_id
    return result


class ForecastPoint(BaseModel):
    period: str
    predicted_demand: float


class InterpretForecastRequest(BaseModel):
    product_name: str = Field(..., min_length=1)
    category: str = ""
    granularity: str = "weekly"
    horizon: int = 4
    forecast: list[ForecastPoint] = []
    current_stock: int = 0
    # Node computes the numbers (deterministic reorder math); we only phrase them.
    suggested_quantity: int = 0
    suggested_timing: str = ""
    lead_time_days: int | None = None
    vendor_name: str | None = None
    additional_instructions: str = ""


class InterpretForecastResponse(BaseModel):
    justification: str
    model: str


@app.post("/interpret-forecast", response_model=InterpretForecastResponse)
def interpret_forecast(body: InterpretForecastRequest):
    """
    Turn a forecast + stock/vendor facts into a natural-language restocking
    recommendation (FR: the AI Agent layer translates forecast output into a
    plain-English restock suggestion). Real Gemini text when a key is configured;
    a faithful deterministic template under AI_STUB_MODE. The quantity/timing are
    supplied by Node — we never invent figures.
    """
    fc = [p.model_dump() for p in body.forecast]
    if _stub_enabled():
        text = forecasting.stub_restock_justification(
            body.product_name, body.granularity, fc, body.current_stock,
            body.suggested_quantity, body.suggested_timing,
            body.lead_time_days, body.vendor_name,
        )
        return InterpretForecastResponse(justification=text, model="stub")

    prompt = forecasting.restock_prompt(
        body.product_name, body.category, body.granularity, fc, body.current_stock,
        body.suggested_quantity, body.suggested_timing, body.lead_time_days,
        body.vendor_name, body.additional_instructions,
    )
    data = _gemini_json(prompt)
    text = str(data.get("justification", "")).strip()
    if not text:
        raise HTTPException(status_code=502, detail="Gemini returned no justification.")
    return InterpretForecastResponse(
        justification=text, model=os.getenv("GEMINI_MODEL", DEFAULT_MODEL)
    )
