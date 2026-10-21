import PDFDocument from "pdfkit";
import { PromotionStatus } from "../../../generated/prisma/enums.ts";
import { prisma } from "../../lib/prisma.ts";
import { storage } from "../../lib/storage/index.ts";
import { normalizeText } from "../knowledge/knowledge.matching.ts";
import {
  effectivePrice,
  isDiscountLive,
  revertExpiredDiscounts,
} from "../product/pricing.ts";
import { displayProductName } from "./units.ts";

/**
 * Module 5 — "share catalog". A deterministic (no-Gemini) catalog-request detector
 * + catalog assembly, a WhatsApp-friendly TEXT formatter for small catalogs, and a
 * simple PDF for large ones.
 *
 * Storage note: the PDF is uploaded to a FIXED per-retailer slot (overwrite in
 * place — `storage.uploadDocument`), so a retailer only ever has ONE catalog file
 * (never accumulates, always fresh) — see the "share catalog" note in CLAUDE.md.
 */

// Phrases that mean "show me everything you sell" (EN + Roman-Urdu). Matched as a
// normalized substring — specific enough not to hijax an order ("2 sugar").
const CATALOG_PHRASES = [
  "catalog", "catalogue", "catlog", "price list", "pricelist", "rate list",
  "product list", "list of products", "list of items", "items list", "full list",
  "whole list", "your list", "send list", "send me the list", "share your list",
  "share catalog", "the list please", "list it", "list them", "show me your products",
  "show your products", "show me your items", "show products", "show items",
  "what do you have", "what do you sell", "what all do you have", "what products",
  "what items", "full menu", "your menu", "the menu", "everything you have",
  "poori list", "puri list", "saari cheezein", "sari cheezen", "kya kya hai",
  "kya kya milta", "kya kya milega", "list bhejo", "catalog bhejo", "menu bhejo",
  "sab dikhao", "sab kuch dikhao", "saman ki list", "cheezon ki list",
];

/** Deterministic catalog-request detection — runs before the LLM (like shop-info). */
export function isCatalogRequest(text: string): boolean {
  const t = normalizeText(text);
  if (!t) return false;
  return CATALOG_PHRASES.some((p) => t.includes(normalizeText(p)));
}

export interface CatalogProduct {
  name: string;
  price: string; // effective (discounted when live)
  original_price: string;
  discount_percent: number | null;
  in_stock: boolean;
}
export interface CatalogBundle {
  name: string;
  price: string;
  members: string[];
  saving_percent: number;
}
export interface CatalogPromo {
  name: string;
  discount_percent: number;
  price: string;
  original_price: string;
}
export interface Catalog {
  shop_name: string;
  products: CatalogProduct[];
  bundles: CatalogBundle[];
  promos: CatalogPromo[];
  count: number; // combined: products + bundles + applied promotions
}

/** Fetch the retailer's active products + active bundles + applied promotions. */
export async function assembleCatalog(retailerId: string): Promise<Catalog> {
  await revertExpiredDiscounts(retailerId); // reflect any just-expired discounts
  const [profile, productRows, bundleRows, promoRows] = await Promise.all([
    prisma.retailerProfile.findUnique({
      where: { retailer_id: retailerId },
      select: { business_name: true },
    }),
    prisma.product.findMany({
      where: { retailer_id: retailerId, is_active: true },
      orderBy: { product_name: "asc" },
    }),
    prisma.bundle.findMany({
      where: { retailer_id: retailerId, is_active: true },
      include: {
        bundle_items: { include: { product: { select: { product_name: true, price: true } } } },
      },
      orderBy: { created_at: "desc" },
    }),
    prisma.promotionSuggestion.findMany({
      where: { retailer_id: retailerId, status: PromotionStatus.APPLIED },
      include: {
        product: {
          select: { product_name: true, price: true, discounted_price: true, discount_percent: true },
        },
      },
      orderBy: { applied_at: "desc" },
    }),
  ]);

  const products: CatalogProduct[] = productRows.map((p) => {
    const live = isDiscountLive(p);
    return {
      name: displayProductName(p.product_name, p.unit, Number(p.pack_size)),
      price: effectivePrice(p).toString(),
      original_price: p.price.toString(),
      discount_percent: live && p.discount_percent != null ? Number(p.discount_percent) : null,
      in_stock: p.stock_quantity > 0,
    };
  });
  const bundles: CatalogBundle[] = bundleRows.map((b) => {
    const members = b.bundle_items.map((i) => i.product.product_name);
    const listSum = b.bundle_items.reduce((a, i) => a + Number(i.product.price) * i.quantity, 0);
    const price = Number(b.bundle_price);
    return {
      name: b.bundle_name,
      price: price.toString(),
      members,
      saving_percent: listSum > 0 ? Math.max(0, Math.round((1 - price / listSum) * 100)) : 0,
    };
  });
  const promos: CatalogPromo[] = promoRows.map((p) => ({
    name: p.product.product_name,
    discount_percent:
      p.product.discount_percent != null ? Number(p.product.discount_percent) : Number(p.suggested_discount),
    price: (p.product.discounted_price != null ? Number(p.product.discounted_price) : Number(p.product.price)).toString(),
    original_price: Number(p.product.price).toString(),
  }));

  return {
    shop_name: profile?.business_name?.trim() || "Our Shop",
    products,
    bundles,
    promos,
    count: products.length + bundles.length + promos.length,
  };
}

/** WhatsApp-friendly text catalog (uses *bold* / ~strikethrough~ formatting). */
export function formatCatalogText(cat: Catalog): string {
  const lines: string[] = [`🛒 *${cat.shop_name}* — Catalog`, ""];

  if (cat.bundles.length > 0 || cat.promos.length > 0) {
    lines.push("✨ *Deals*");
    for (const b of cat.bundles) {
      const shown = b.members.slice(0, 4).join(", ") + (b.members.length > 4 ? "…" : "");
      lines.push(`🎁 ${b.name} — Rs. ${b.price}${shown ? ` (${shown})` : ""}${b.saving_percent > 0 ? ` — save ${b.saving_percent}%` : ""}`);
    }
    for (const p of cat.promos) {
      lines.push(`🏷️ ${p.discount_percent}% OFF ${p.name} — Rs. ${p.price} (was Rs. ${p.original_price})`);
    }
    lines.push("");
  }

  lines.push("📦 *Products*");
  for (const p of cat.products) {
    const stock = p.in_stock ? "✅" : "❌ out of stock";
    const priceStr =
      p.discount_percent != null
        ? `~Rs. ${p.original_price}~ Rs. ${p.price} 🏷️${p.discount_percent}%`
        : `Rs. ${p.price}`;
    lines.push(`• ${p.name} — ${priceStr} ${stock}`);
  }

  lines.push("", 'Reply with an item + quantity to order (e.g. "2 sugar").');
  return lines.join("\n");
}

/** Render a simple, clean catalog PDF (pdfkit → Buffer). No fancy design. */
export function generateCatalogPdf(cat: Catalog): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    const doc = new PDFDocument({ margin: 44, size: "A4" });
    const chunks: Buffer[] = [];
    doc.on("data", (c: Buffer) => chunks.push(c));
    doc.on("end", () => resolve(Buffer.concat(chunks)));
    doc.on("error", reject);

    doc.fontSize(22).fillColor("#111").text(cat.shop_name);
    doc.fontSize(12).fillColor("#777").text("Product Catalog");
    doc.moveDown(0.8);

    if (cat.bundles.length > 0 || cat.promos.length > 0) {
      doc.fontSize(14).fillColor("#111").text("Deals");
      doc.moveDown(0.2);
      doc.fontSize(10).fillColor("#333");
      for (const b of cat.bundles) {
        doc.text(
          `• ${b.name} — Rs. ${b.price} (${b.members.join(", ")})${b.saving_percent > 0 ? ` — save ${b.saving_percent}%` : ""}`,
        );
      }
      for (const p of cat.promos) {
        doc.text(`• ${p.discount_percent}% OFF ${p.name} — Rs. ${p.price} (was Rs. ${p.original_price})`);
      }
      doc.moveDown(0.8);
    }

    doc.fontSize(14).fillColor("#111").text("Products");
    doc.moveDown(0.2);
    doc.fontSize(10);
    for (const p of cat.products) {
      const price =
        p.discount_percent != null
          ? `Rs. ${p.price} (was ${p.original_price}, ${p.discount_percent}% off)`
          : `Rs. ${p.price}`;
      doc.fillColor(p.in_stock ? "#222" : "#999").text(
        `${p.name}   —   ${price}   —   ${p.in_stock ? "In stock" : "Out of stock"}`,
      );
    }

    doc.moveDown(1);
    doc.fontSize(9).fillColor("#999").text("Reply on WhatsApp with an item and quantity to order.");
    doc.end();
  });
}

/**
 * Generate the catalog PDF and store it at the retailer's fixed slot (overwrite).
 * Returns a public URL + a friendly filename for the document attachment. Storage
 * stays bounded to one PDF per retailer.
 */
export async function buildCatalogDocument(
  retailerId: string,
  cat: Catalog,
): Promise<{ url: string; filename: string }> {
  const pdf = await generateCatalogPdf(cat);
  const url = await storage.uploadDocument({
    retailerId,
    category: "catalog",
    bytes: pdf,
    extension: "pdf",
    contentType: "application/pdf",
    slot: "catalog",
  });
  const safe = cat.shop_name.replace(/[^a-zA-Z0-9]+/g, "-").replace(/^-|-$/g, "") || "shop";
  return { url, filename: `${safe}-catalog.pdf` };
}
