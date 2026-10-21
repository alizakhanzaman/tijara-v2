/**
 * Seeds the shared StyleTemplate library (Module 7) — admin/platform reference
 * data the ai-service draws on to vary marketing designs. Idempotent: clears and
 * re-inserts. Run from backend/:  npx tsx scripts/seed-style-templates.ts
 *
 * Coverage: 6 categories × 4 styles = 24 entries, spanning 5 distinct layout
 * renderers (podium / split / minimal / poster / frame) and a range of
 * styles/events, so per-request selection has genuine diversity to rotate over.
 */
import { prisma } from "../src/lib/prisma.ts";

type Seed = {
  name: string;
  style: string;
  category: string;
  event_season: string;
  layout_key: "podium" | "split" | "minimal" | "poster" | "frame";
  colors: { brand: string; panel: string; accent: string; cta: string; ink: string };
  typography_notes: string;
  layout_notes: string;
};

const SEEDS: Seed[] = [
  // ---- CLOTHING ----------------------------------------------------------
  { name: "Fashion Bold Poster", style: "bold", category: "clothing", event_season: "general", layout_key: "poster",
    colors: { brand: "#111827", panel: "#f5f5f4", accent: "#ec4899", cta: "#ec4899", ink: "#111827" },
    typography_notes: "Oversized condensed uppercase headline, high contrast, tight tracking.",
    layout_notes: "Dominant full-bleed headline top-left, product cut-out lower-right, energetic editorial feel." },
  { name: "Elegant Luxury Frame", style: "luxury", category: "clothing", event_season: "general", layout_key: "frame",
    colors: { brand: "#1c1917", panel: "#faf7f0", accent: "#c8a24a", cta: "#c8a24a", ink: "#1c1917" },
    typography_notes: "Thin serif headline, generous letter-spacing, gold on charcoal.",
    layout_notes: "Product centered inside a thin gold ornamental frame, lots of negative space, boutique feel." },
  { name: "Eid Festive Ethnic", style: "festive", category: "clothing", event_season: "eid", layout_key: "frame",
    colors: { brand: "#166534", panel: "#f4f9f2", accent: "#d4a017", cta: "#166534", ink: "#123a22" },
    typography_notes: "Decorative headline with festive flourish, gold accents, warm.",
    layout_notes: "Ornate frame with crescent/lantern motifs, product hero centered, celebratory." },
  { name: "Modern Minimal Lookbook", style: "minimal", category: "clothing", event_season: "general", layout_key: "minimal",
    colors: { brand: "#e7e2da", panel: "#ffffff", accent: "#111827", cta: "#111827", ink: "#1f2937" },
    typography_notes: "Small thin sans caption, huge whitespace, single accent word.",
    layout_notes: "Product small and centered, minimal text, airy gallery layout." },

  // ---- FOOD --------------------------------------------------------------
  { name: "Fresh Grocery Split", style: "bold", category: "food", event_season: "general", layout_key: "split",
    colors: { brand: "#1f9d55", panel: "#eaf6ee", accent: "#f5a201", cta: "#f5a201", ink: "#123a22" },
    typography_notes: "Chunky friendly bold sans, warm and appetizing.",
    layout_notes: "Diagonal two-tone, headline on light side, product on colour side, sunny grocery vibe." },
  { name: "Warm Bakery Poster", style: "playful", category: "food", event_season: "general", layout_key: "poster",
    colors: { brand: "#8a5a2b", panel: "#fbf3e6", accent: "#e0761b", cta: "#e0761b", ink: "#4a2e11" },
    typography_notes: "Rounded playful headline, hand-crafted feel, warm browns.",
    layout_notes: "Big appetizing headline, product prominent, cozy artisanal poster." },
  { name: "Ramadan Iftar Frame", style: "festive", category: "food", event_season: "ramadan", layout_key: "frame",
    colors: { brand: "#4c1d95", panel: "#f3eefe", accent: "#d4a017", cta: "#7c3aed", ink: "#2b1065" },
    typography_notes: "Elegant festive headline, gold on deep purple, serene.",
    layout_notes: "Lantern/crescent framed hero, calm iftar-table mood, gold accents." },
  { name: "Minimal Cafe", style: "minimal", category: "food", event_season: "general", layout_key: "minimal",
    colors: { brand: "#efe9df", panel: "#ffffff", accent: "#4a2e11", cta: "#4a2e11", ink: "#3a2a1a" },
    typography_notes: "Refined thin serif, small caps, understated.",
    layout_notes: "Single product, lots of cream whitespace, specialty-cafe minimalism." },

  // ---- ELECTRONICS -------------------------------------------------------
  { name: "Tech Modern Podium", style: "modern", category: "electronics", event_season: "general", layout_key: "podium",
    colors: { brand: "#0ea5b7", panel: "#e9f8fb", accent: "#f97316", cta: "#0ea5b7", ink: "#0b3a41" },
    typography_notes: "Clean geometric sans, crisp, techy.",
    layout_notes: "Product on a glossy podium, studio backdrop, spec-sheet cleanliness." },
  { name: "Sleek Minimal Gadget", style: "minimal", category: "electronics", event_season: "general", layout_key: "minimal",
    colors: { brand: "#e5e7eb", panel: "#ffffff", accent: "#2563eb", cta: "#2563eb", ink: "#111827" },
    typography_notes: "Ultra-thin sans, single electric-blue accent, lots of air.",
    layout_notes: "Tiny centered product, vast whitespace, Apple-like minimalism." },
  { name: "Bold Tech Sale Poster", style: "bold", category: "electronics", event_season: "winter_sale", layout_key: "poster",
    colors: { brand: "#0f172a", panel: "#f1f5f9", accent: "#facc15", cta: "#facc15", ink: "#0f172a" },
    typography_notes: "Heavy black headline, neon-yellow accents, high energy.",
    layout_notes: "Loud discount-driven poster, big % badge, dark tech background." },
  { name: "Premium Luxury Tech", style: "luxury", category: "electronics", event_season: "general", layout_key: "frame",
    colors: { brand: "#111113", panel: "#f4f4f5", accent: "#a1a1aa", cta: "#111113", ink: "#111113" },
    typography_notes: "Refined thin sans, silver on near-black, premium.",
    layout_notes: "Product in a subtle metallic frame, dark premium studio, flagship feel." },

  // ---- GENERAL RETAIL ----------------------------------------------------
  { name: "Classic Sale Split", style: "bold", category: "general", event_season: "general", layout_key: "split",
    colors: { brand: "#0d9488", panel: "#e9f8f6", accent: "#f97316", cta: "#f97316", ink: "#0b3a3a" },
    typography_notes: "Confident bold sans, clear value messaging.",
    layout_notes: "Diagonal split, headline + price + badge, dependable retail promo." },
  { name: "New Year Celebration", style: "festive", category: "general", event_season: "new_year", layout_key: "poster",
    colors: { brand: "#1e293b", panel: "#f8fafc", accent: "#eab308", cta: "#eab308", ink: "#1e293b" },
    typography_notes: "Celebratory headline, gold sparkle accents on navy.",
    layout_notes: "Confetti/sparkle motifs, bold NEW YEAR headline, party mood." },
  { name: "Independence Day", style: "festive", category: "general", event_season: "independence_day", layout_key: "frame",
    colors: { brand: "#01411c", panel: "#ffffff", accent: "#0a7d3a", cta: "#01411c", ink: "#01411c" },
    typography_notes: "Patriotic bold headline, green & white, crescent/star motif.",
    layout_notes: "Pakistan flag palette, star-and-crescent framing, national-pride poster." },
  { name: "Everyday Minimal", style: "minimal", category: "general", event_season: "general", layout_key: "minimal",
    colors: { brand: "#e6efe9", panel: "#ffffff", accent: "#1f9d55", cta: "#1f9d55", ink: "#123a22" },
    typography_notes: "Simple thin sans, one green accent, calm.",
    layout_notes: "Centered product, minimal copy, clean everyday catalogue look." },

  // ---- BEAUTY ------------------------------------------------------------
  { name: "Glow Luxury Frame", style: "luxury", category: "beauty", event_season: "general", layout_key: "frame",
    colors: { brand: "#7c2d51", panel: "#fdf2f6", accent: "#d4a017", cta: "#7c2d51", ink: "#4a112e" },
    typography_notes: "Delicate serif, rose & gold, indulgent.",
    layout_notes: "Product in a soft gold frame, blush background, glossy cosmetic glow." },
  { name: "Soft Minimal Skincare", style: "minimal", category: "beauty", event_season: "general", layout_key: "minimal",
    colors: { brand: "#efe3dc", panel: "#fffaf7", accent: "#a8836f", cta: "#a8836f", ink: "#5b463c" },
    typography_notes: "Thin airy sans, muted taupe, clinical-calm.",
    layout_notes: "Single product, blush/taupe whitespace, clean skincare minimalism." },
  { name: "Bold Glam Poster", style: "bold", category: "beauty", event_season: "general", layout_key: "poster",
    colors: { brand: "#18181b", panel: "#faf5f8", accent: "#db2777", cta: "#db2777", ink: "#18181b" },
    typography_notes: "High-fashion bold headline, magenta on black, dramatic.",
    layout_notes: "Glam editorial poster, bold headline, product spotlit." },
  { name: "Modern Podium Cosmetic", style: "modern", category: "beauty", event_season: "general", layout_key: "podium",
    colors: { brand: "#8b5cf6", panel: "#f4efff", accent: "#ec4899", cta: "#8b5cf6", ink: "#3b1d6e" },
    typography_notes: "Clean modern sans, lavender & pink, fresh.",
    layout_notes: "Product on a pastel podium, modern beauty-brand studio look." },

  // ---- HOME --------------------------------------------------------------
  { name: "Cozy Warm Split", style: "playful", category: "home", event_season: "general", layout_key: "split",
    colors: { brand: "#b45309", panel: "#fdf3e7", accent: "#0d9488", cta: "#b45309", ink: "#5a2e0a" },
    typography_notes: "Warm rounded sans, homey and inviting.",
    layout_notes: "Diagonal split, cozy terracotta tones, lifestyle home-goods feel." },
  { name: "Elegant Decor Frame", style: "elegant", category: "home", event_season: "general", layout_key: "frame",
    colors: { brand: "#4b5d52", panel: "#f4f7f4", accent: "#c8a24a", cta: "#4b5d52", ink: "#28352d" },
    typography_notes: "Graceful serif, sage & gold, refined.",
    layout_notes: "Product in an elegant frame, sage backdrop, tasteful decor styling." },
  { name: "Modern Minimal Home", style: "minimal", category: "home", event_season: "general", layout_key: "minimal",
    colors: { brand: "#e7e5e4", panel: "#ffffff", accent: "#57534e", cta: "#57534e", ink: "#292524" },
    typography_notes: "Neutral thin sans, greys and wood tones, Scandinavian.",
    layout_notes: "Centered product, muted neutrals, calm minimalist interior look." },
  { name: "Winter Sale Poster", style: "bold", category: "home", event_season: "winter_sale", layout_key: "poster",
    colors: { brand: "#0c4a6e", panel: "#eff6ff", accent: "#38bdf8", cta: "#0c4a6e", ink: "#0c2a3e" },
    typography_notes: "Bold cool headline, icy blues, snug winter mood.",
    layout_notes: "Big WINTER SALE headline, snow accents, cozy home discount poster." },
];

async function main() {
  await prisma.styleTemplate.deleteMany({});
  await prisma.styleTemplate.createMany({
    data: SEEDS.map((s) => ({
      name: s.name,
      style: s.style,
      category: s.category,
      event_season: s.event_season,
      layout_key: s.layout_key,
      colors: s.colors,
      typography_notes: s.typography_notes,
      layout_notes: s.layout_notes,
    })),
  });
  const count = await prisma.styleTemplate.count();
  const byCat = await prisma.styleTemplate.groupBy({ by: ["category"], _count: true });
  const byLayout = await prisma.styleTemplate.groupBy({ by: ["layout_key"], _count: true });
  console.log(`Seeded ${count} style templates.`);
  console.log("By category:", byCat.map((c) => `${c.category}:${c._count}`).join(", "));
  console.log("By layout:", byLayout.map((l) => `${l.layout_key}:${l._count}`).join(", "));
  process.exit(0);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
