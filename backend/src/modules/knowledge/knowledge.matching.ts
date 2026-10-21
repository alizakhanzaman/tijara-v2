/**
 * Module 1/5 — KB trigger matching primitives (pure, deterministic, dependency-free).
 *
 * The KB short-circuit exists to be the CHEAP first layer: catch real phrasing
 * variations of a configured trigger before paying for the LLM fallback. So the
 * matcher must be instant and free — no Gemini, no embedding model — yet tolerate
 * the things a literal substring check misses: casing/punctuation, reordered
 * words, filler words in between, and small typos.
 *
 * Approach chosen: TYPO-TOLERANT KEYWORD-OVERLAP scoring (not a whole-string
 * Levenshtein ratio). Why keyword overlap:
 *   - Triggers are short phrases ("track my order", "do you deliver") and the
 *     incoming message usually EMBEDS them in a longer sentence, often reordered
 *     ("hey, i really need to track my order today"). A whole-string edit-distance
 *     ratio between a short trigger and a long message is dominated by the length
 *     gap and would score low even on an obvious match — the wrong signal for the
 *     dominant KB case. Keyword overlap models exactly "are the trigger's key
 *     words present?", which is what the old substring check was reaching for, but
 *     robust to word order and interleaved words.
 *   - Typos are then handled per-WORD with a tiny edit-distance tolerance, so
 *     "delivary"≈"delivery" and "retrun"≈"return" match without letting short
 *     unrelated words collide.
 *
 * Score = (trigger significant-words found in the message) / (trigger significant
 * words). The caller fires the KB entry when that ratio >= KB_MATCH_THRESHOLD
 * (0.75). Because triggers are short, 0.75 means: ALL significant words must be
 * present for triggers with <=3 significant words (2/2 and 2/3 both fall below
 * 0.75, so a single incidental shared word like "order" can't fire a two-word
 * trigger), while a 4+-word phrase may miss one word (3/4 = 0.75). That makes it
 * strict exactly where a loose match is dangerous (short triggers) and forgiving
 * where robustness matters (long phrases).
 */

// Function/filler words that carry no trigger intent. Kept small and focused
// (English + a few common Roman-Urdu particles) so we don't over-strip; a trigger
// made entirely of these still works via the whole-phrase substring fast path.
const STOPWORDS = new Set([
  // English function words
  "a", "an", "the", "is", "are", "am", "be", "do", "does", "did", "to", "of",
  "for", "in", "on", "at", "my", "your", "you", "i", "we", "it", "this", "that",
  "and", "or", "please", "pls", "can", "could", "would", "will", "want", "need",
  "me", "us", "how", "what", "when", "where", "with", "have", "has", "get",
  // Common quantifiers/intensifiers — deliberately stopped so a short trigger
  // never collapses to one of them (e.g. "how much" must NOT reduce to just
  // "much", which would then fire on "thank you so much"). When a trigger is made
  // ENTIRELY of stopwords, significantWords() falls back to requiring ALL of its
  // literal tokens — so "how much" needs both "how" AND "much" present, staying
  // precise rather than firing on any message that happens to contain "much".
  "much", "many", "so", "too", "very", "just", "also", "only", "some", "any",
  // Roman-Urdu particles
  "ka", "ki", "ke", "ko", "hai", "hain", "mera", "meri", "aap", "kya", "krna",
  "karna", "kar", "ho", "hy",
]);

/** Lowercase, drop punctuation (keep letters/numbers of any script + spaces),
 *  collapse whitespace. Unicode-aware so Roman-Urdu and Urdu-script survive. */
export function normalizeText(input: string): string {
  return input
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s]/gu, " ")
    .replace(/\s+/g, " ")
    .trim();
}

/** Significant (content) words of a normalized string: length >= 2 and not a
 *  stopword. Falls back to all length>=2 tokens if stripping leaves nothing. */
export function significantWords(normalized: string): string[] {
  const tokens = normalized.split(" ").filter(Boolean);
  const sig = tokens.filter((t) => t.length >= 2 && !STOPWORDS.has(t));
  return sig.length > 0 ? sig : tokens.filter((t) => t.length >= 2);
}

/**
 * Optimal String Alignment distance (restricted Damerau–Levenshtein): counts a
 * single substitution, insertion, deletion, OR adjacent transposition as cost 1.
 * Transposition support matters because swapped-letter typos ("retrun"→"return")
 * are extremely common and would otherwise cost 2 in plain Levenshtein.
 */
export function osaDistance(a: string, b: string): number {
  const m = a.length;
  const n = b.length;
  if (m === 0) return n;
  if (n === 0) return m;
  const d: number[][] = Array.from({ length: m + 1 }, () =>
    new Array<number>(n + 1).fill(0),
  );
  for (let i = 0; i <= m; i++) d[i][0] = i;
  for (let j = 0; j <= n; j++) d[0][j] = j;
  for (let i = 1; i <= m; i++) {
    for (let j = 1; j <= n; j++) {
      const cost = a[i - 1] === b[j - 1] ? 0 : 1;
      d[i][j] = Math.min(
        d[i - 1][j] + 1, // deletion
        d[i][j - 1] + 1, // insertion
        d[i - 1][j - 1] + cost, // substitution
      );
      if (
        i > 1 &&
        j > 1 &&
        a[i - 1] === b[j - 2] &&
        a[i - 2] === b[j - 1]
      ) {
        d[i][j] = Math.min(d[i][j], d[i - 2][j - 2] + 1); // transposition
      }
    }
  }
  return d[m][n];
}

/**
 * Two words "match" if equal, or within a length-scaled edit-distance tolerance.
 * Tolerance grows with the trigger word's length so short words stay strict
 * (a 3-letter word admits no edits — "buy"/"but"/"bus" must not collide) while
 * longer words tolerate 1–2 typos. Length pre-check makes the common miss O(1).
 */
export function fuzzyWordMatch(triggerWord: string, messageWord: string): boolean {
  if (triggerWord === messageWord) return true;
  // Morphological variant: the message word is the trigger word plus a suffix
  // (cancel→cancelled, order→ordered, item→items) — a cheap stemming approximation
  // that keeps the useful recall the old substring check had. Guarded to trigger
  // words of length >= 4 so short words ("cod", "car") can't prefix-collide.
  if (triggerWord.length >= 4 && messageWord.startsWith(triggerWord)) return true;
  const len = triggerWord.length;
  const tol = len <= 3 ? 0 : len <= 7 ? 1 : 2;
  if (tol === 0) return false;
  if (Math.abs(triggerWord.length - messageWord.length) > tol) return false;
  return osaDistance(triggerWord, messageWord) <= tol;
}

export interface TriggerScore {
  ratio: number; // 0..1 — fraction of significant trigger words found (1 if exact)
  matched: number; // count of significant trigger words found
  total: number; // count of significant trigger words
  exact: boolean; // the whole trigger phrase appears (word-boundary substring)
}

/**
 * Score one trigger against a message. Returns ratio 1 (exact) when the whole
 * normalized trigger phrase appears as whole words in the message (the cheap,
 * high-confidence fast path — also fixes the old substring bug where "cod" hit
 * inside "code"); otherwise the typo-tolerant keyword-overlap ratio.
 */
export function scoreTrigger(trigger: string, message: string): TriggerScore {
  const nt = normalizeText(trigger);
  const nm = normalizeText(message);
  if (!nt) return { ratio: 0, matched: 0, total: 0, exact: false };

  // Word-boundary substring: the whole phrase present, in order, as whole words.
  const exact = nm.length > 0 && ` ${nm} `.includes(` ${nt} `);

  const sig = significantWords(nt);
  const total = sig.length;
  if (exact) return { ratio: 1, matched: total, total, exact: true };

  const msgTokens = nm ? nm.split(" ") : [];
  let matched = 0;
  for (const w of sig) {
    if (msgTokens.some((m) => fuzzyWordMatch(w, m))) matched += 1;
  }
  const ratio = total === 0 ? 0 : matched / total;
  return { ratio, matched, total, exact: false };
}
