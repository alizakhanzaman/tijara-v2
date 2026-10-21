/**
 * Module 7 (AI Marketing Content Generator) smoke test.
 *
 * Runs against the LOCAL storage driver (forced below) so it never touches
 * Cloudinary — files are written to backend/uploads and asserted on disk.
 *
 * Two layers:
 *   OFFLINE (no ai-service) — [D] tenant isolation (a retailer can't
 *   request/read/delete marketing for another retailer's product → 404) and
 *   [F] the FAILED path (unreachable ai-service → request FAILED, no content).
 *
 *   GENERATION (needs the ai-service at AI_SERVICE_URL) — drives
 *   marketing.service.ts + product.service.ts end to end:
 *     [G] product photo upload (setProductImage) writes a file + sets image_url,
 *         and replacing removes the old file;
 *     [A] caption-only; [B] image-only (PNG files persisted, retailer-scoped);
 *     [H] the retailer's instructions actually change the composited IMAGE
 *         (different instructions → different image bytes) — the deterministic
 *         proof that input affects output;
 *     [C] full BOTH flow + listing;
 *     [E] soft-delete removes the row from views AND deletes the image files.
 *   Captions are real Gemini when the ai-service has a key (AI_STUB_MODE=false);
 *   images use the deterministic Pillow compositor (IMAGE_GEN_MODE=composite).
 *   These blocks SKIP if the service is down.
 *
 * Run from backend/ (start the ai-service first):
 *   AI_SERVICE_URL=http://127.0.0.1:8000 npx tsx scripts/test-module7.ts
 */
process.env.STORAGE_DRIVER = "local"; // never hit Cloudinary from tests

import fs from "node:fs";
import path from "node:path";

// A tiny valid 2x2 PNG (base64) used as an uploaded "product photo".
const TINY_PNG = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEUlEQVR4nGP8z8Dwn4EIwDiqEAAjAgQBhpO0OwAAAABJRU5ErkJggg==",
  "base64",
);

async function main() {
  if (!process.env.AI_SERVICE_URL)
    process.env.AI_SERVICE_URL = "http://127.0.0.1:8000";
  const AI = process.env.AI_SERVICE_URL;

  let serviceUp = false;
  try {
    serviceUp = (await fetch(`${AI}/health`)).ok;
  } catch {
    serviceUp = false;
  }

  const { prisma } = await import("../src/lib/prisma.ts");
  const { env } = await import("../src/config/env.ts");
  const marketing = await import("../src/modules/marketing/marketing.service.ts");
  const products = await import("../src/modules/product/product.service.ts");
  const { AppError } = await import("../src/utils/AppError.ts");

  const stamp = Date.now();
  let failures = 0;
  let skipped = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };
  const skip = (name: string, why: string) => {
    console.log(`  SKIP: ${name} -> ${why}`);
    skipped += 1;
  };

  // Map a stored public URL (/uploads/<category>/<rid>/<file>) back to its disk
  // path so we can assert files are written/removed.
  const diskPathFor = (url: string) =>
    path.join(env.MARKETING_UPLOADS_DIR, url.slice(env.MARKETING_PUBLIC_PATH.length));

  const retailers: { id: string; userId: string }[] = [];
  async function seedRetailer(tag: string) {
    const u = await prisma.user.create({
      data: {
        email: `m7-${tag}-${stamp}@tijara.test`,
        password_hash: "x",
        full_name: `M7 ${tag}`,
        role: "RETAILER",
        retailer: { create: { account_status: "APPROVED" } },
      },
      include: { retailer: true },
    });
    retailers.push({ id: u.retailer!.retailer_id, userId: u.user_id });
    return u.retailer!.retailer_id;
  }
  const mkProduct = (retailerId: string, name: string, price: number) =>
    prisma.product.create({
      data: {
        retailer_id: retailerId,
        product_name: name,
        category: "grocery",
        description: `Premium ${name} for your shop`,
        sku: `M7-${name}-${retailerId.slice(0, 6)}-${stamp}`,
        price,
        stock_quantity: 100,
        low_stock_threshold: 5,
      },
    });

  try {
    const A = await seedRetailer("a");
    const B = await seedRetailer("b");
    const pA = await mkProduct(A, "Basmati Rice", 2500);
    const pB = await mkProduct(B, "Cooking Oil", 600);
    void pB;

    // ---- [D] Tenant isolation (offline — ownership is checked before any AI) --
    console.log("\n[D] Tenant isolation (retailer B can't touch retailer A's product/content)");
    let isolated = false;
    try {
      await marketing.createRequestAndGenerate(B, {
        product_id: pA.product_id, // A's product
        campaign_type: "discount sale",
        content_type: "CAPTION",
        num_variations: 3,
      });
    } catch (err) {
      isolated = err instanceof AppError && err.statusCode === 404;
    }
    check("B requesting marketing for A's product -> 404", isolated);
    const leaked = await prisma.marketingRequest.count({
      where: { retailer_id: B, product_id: pA.product_id },
    });
    check("no MarketingRequest leaked for cross-tenant attempt", leaked === 0, String(leaked));
    // Upload is ownership-guarded too.
    let uploadIsolated = false;
    try {
      await products.setProductImage(B, pA.product_id, {
        buffer: TINY_PNG,
        mimetype: "image/png",
      });
    } catch (err) {
      uploadIsolated = err instanceof AppError && err.statusCode === 404;
    }
    check("B uploading a photo to A's product -> 404", uploadIsolated);

    // ---- [F] FAILED path (offline — point the client at a dead endpoint) ------
    console.log("\n[F] AI-service failure marks the request FAILED, no content");
    const savedUrl = env.AI_SERVICE_URL;
    env.AI_SERVICE_URL = "http://127.0.0.1:1"; // nothing listens here
    let failedThrew = false;
    try {
      await marketing.createRequestAndGenerate(A, {
        product_id: pA.product_id,
        campaign_type: "launch",
        content_type: "CAPTION",
        num_variations: 3,
      });
    } catch (err) {
      failedThrew = err instanceof AppError && err.statusCode === 502;
    } finally {
      env.AI_SERVICE_URL = savedUrl;
    }
    check("generation against dead ai-service throws 502", failedThrew);
    const failedReq = await prisma.marketingRequest.findFirst({
      where: { retailer_id: A, status: "FAILED" },
      include: { content: true },
    });
    check("a FAILED request row exists", !!failedReq);
    check("FAILED request has no content", (failedReq?.content.length ?? -1) === 0, JSON.stringify(failedReq?.content));

    if (!serviceUp) {
      skip("[G]/[A]/[B]/[H]/[C]/[E] generation blocks", `ai-service not reachable at ${AI}`);
    } else {
      // ---- [G] Product photo upload (Module 4) ------------------------------
      console.log("\n[G] Product photo upload writes a file + sets image_url");
      const up1 = await products.setProductImage(A, pA.product_id, {
        buffer: TINY_PNG,
        mimetype: "image/png",
      });
      check("image_url set on product", !!up1.image_url, `${up1.image_url}`);
      check("uploaded file is retailer-scoped (/products/<A>/)", (up1.image_url ?? "").includes(`/products/${A}/`), `${up1.image_url}`);
      const firstPhotoPath = diskPathFor(up1.image_url!);
      check("uploaded photo exists on disk", fs.existsSync(firstPhotoPath), firstPhotoPath);
      // Replacing removes the previous file.
      const up2 = await products.setProductImage(A, pA.product_id, {
        buffer: TINY_PNG,
        mimetype: "image/png",
      });
      check("replace produces a new URL", up2.image_url !== up1.image_url);
      check("old photo file removed on replace", !fs.existsSync(firstPhotoPath));
      check("new photo file exists", fs.existsSync(diskPathFor(up2.image_url!)));

      // ---- [A] Caption-only generation --------------------------------------
      console.log("\n[A] Caption-only generation");
      const capRes = await marketing.createRequestAndGenerate(A, {
        product_id: pA.product_id,
        campaign_type: "discount sale",
        additional_instructions: "friendly tone",
        content_type: "CAPTION",
        num_variations: 3,
      });
      const capVars = capRes.content.variations as { captions: string[]; images: string[] };
      check("request COMPLETED", capRes.request.status === "COMPLETED", capRes.request.status);
      check("content_type CAPTION", capRes.content.content_type === "CAPTION");
      check("3 caption variations", capVars.captions.length === 3, String(capVars.captions.length));
      check("caption_text = first variation", capRes.content.caption_text === capVars.captions[0]);
      check("no image on caption-only content", capRes.content.image_url === null);

      // ---- [B] Image-only generation (PNG composite from the real photo) -----
      console.log("\n[B] Image-only generation (Pillow photo compositor, files persisted)");
      const imgRes = await marketing.createRequestAndGenerate(A, {
        product_id: pA.product_id,
        campaign_type: "eid festive",
        content_type: "IMAGE",
        num_variations: 2,
      });
      const imgVars = imgRes.content.variations as { captions: string[]; images: string[] };
      check("content_type IMAGE", imgRes.content.content_type === "IMAGE");
      // Module 7 style library: at least 3 DISTINCT design options per request
      // (min enforced by the ai-service regardless of a smaller num_variations).
      check("at least 3 image options", imgVars.images.length >= 3, String(imgVars.images.length));
      check("no caption on image-only content", imgRes.content.caption_text === null);
      check("image_url = first image", imgRes.content.image_url === imgVars.images[0]);
      check("image URLs are retailer-scoped", imgVars.images.every((u) => u.includes(`/marketing/${A}/`)), imgVars.images[0]);
      check("images are PNG", imgVars.images.every((u) => u.endsWith(".png")), imgVars.images[0]);
      const filesExist = imgVars.images.every((u) => fs.existsSync(diskPathFor(u)));
      check("image files written to disk", filesExist, imgVars.images.map(diskPathFor).join(", "));

      // ---- [H] Retailer instructions actually change the IMAGE ---------------
      console.log("\n[H] Different creative direction -> different composited image");
      const genImg = async (instructions: string) => {
        const r = await marketing.createRequestAndGenerate(A, {
          product_id: pA.product_id,
          campaign_type: "weekend special",
          additional_instructions: instructions,
          content_type: "IMAGE",
          num_variations: 1,
        });
        const v = r.content.variations as { images: string[] };
        return fs.readFileSync(diskPathFor(v.images[0]));
      };
      const [imgX, imgY, imgNone] = await Promise.all([
        genImg("Buy one get one free"),
        genImg("Fresh stock just arrived"),
        genImg(""),
      ]);
      check("instructions X vs Y produce different image bytes", !imgX.equals(imgY));
      check("instructions vs none produce different image bytes", !imgX.equals(imgNone));

      // ---- [C] Full BOTH flow + listing -------------------------------------
      console.log("\n[C] Full request -> content flow (BOTH) + listing");
      const bothRes = await marketing.createRequestAndGenerate(A, {
        product_id: pA.product_id,
        campaign_type: "new arrival",
        content_type: "BOTH",
        num_variations: 3,
      });
      const bothVars = bothRes.content.variations as { captions: string[]; images: string[] };
      check("BOTH: has captions and images", bothVars.captions.length === 3 && bothVars.images.length > 0);
      check("BOTH: caption_text and image_url both set", !!bothRes.content.caption_text && !!bothRes.content.image_url);
      const list = await marketing.listRequests(A);
      const listed = list.requests.find((r) => r.request_id === bothRes.request.request_id);
      check("new request appears in listing", !!listed);
      check("listing includes its content", (listed?.content.length ?? 0) >= 1);
      check("listing carries product name", listed?.product.product_name === "Basmati Rice");
      const fetched = await marketing.getContent(A, bothRes.content.content_id);
      check("owner can fetch content by id", fetched.content_id === bothRes.content.content_id);
      let getIsolated = false;
      try {
        await marketing.getContent(B, bothRes.content.content_id);
      } catch (err) {
        getIsolated = err instanceof AppError && err.statusCode === 404;
      }
      check("other retailer getContent -> 404", getIsolated);

      // ---- [I] Edit a caption variation (FE-3) ------------------------------
      console.log("\n[I] Edit a generated caption (FE-3)");
      const origCaptions = (bothRes.content.variations as { captions: string[] }).captions;
      // Edit a non-primary variation: caption_text (primary) must NOT change.
      const editedNonPrimary = await marketing.updateCaption(A, bothRes.content.content_id, {
        variation_index: 1,
        caption_text: "Edited variation two — limited time!",
      });
      const enpVars = editedNonPrimary.variations as { captions: string[] };
      check("edited caption[1] is updated", enpVars.captions[1] === "Edited variation two — limited time!", enpVars.captions[1]);
      check("other captions untouched by [1] edit", enpVars.captions[0] === origCaptions[0], enpVars.captions[0]);
      check("caption_text (primary) unchanged when editing [1]", editedNonPrimary.caption_text === origCaptions[0], `${editedNonPrimary.caption_text}`);
      check("images preserved through a caption edit", (enpVars as { images?: string[] }).images?.length === (bothVars.images.length), String((enpVars as { images?: string[] }).images?.length));
      // Edit the primary variation: caption_text must follow.
      const editedPrimary = await marketing.updateCaption(A, bothRes.content.content_id, {
        variation_index: 0,
        caption_text: "Brand new primary caption",
      });
      check("editing [0] updates caption_text too", editedPrimary.caption_text === "Brand new primary caption", `${editedPrimary.caption_text}`);
      // Persisted: getContent reflects the edits.
      const afterEdit = await marketing.getContent(A, bothRes.content.content_id);
      const aeVars = afterEdit.variations as { captions: string[] };
      check("edit persisted (getContent shows new primary)", afterEdit.caption_text === "Brand new primary caption");
      check("edit persisted (variation[1] still edited)", aeVars.captions[1] === "Edited variation two — limited time!");
      // Out-of-range + tenant isolation.
      let editRange = false;
      try {
        await marketing.updateCaption(A, bothRes.content.content_id, { variation_index: 99, caption_text: "x" });
      } catch (err) {
        editRange = err instanceof AppError && err.statusCode === 400;
      }
      check("editing an out-of-range variation -> 400", editRange);
      let editIsolated = false;
      try {
        await marketing.updateCaption(B, bothRes.content.content_id, { variation_index: 0, caption_text: "hijack" });
      } catch (err) {
        editIsolated = err instanceof AppError && err.statusCode === 404;
      }
      check("other retailer editing content -> 404", editIsolated);

      // ---- [J] Download an image variant (FE-4) -----------------------------
      console.log("\n[J] Download an image variant (FE-4)");
      const dl = await marketing.getImageForDownload(A, bothRes.content.content_id, 0);
      check("download returns non-empty bytes", dl.bytes.length > 0, String(dl.bytes.length));
      check("download content-type is an image", dl.contentType.startsWith("image/"), dl.contentType);
      check("download filename has an extension", /\.[a-z0-9]+$/.test(dl.filename), dl.filename);
      // Bytes match the actual stored file on disk (local driver).
      const onDisk = fs.readFileSync(diskPathFor(bothVars.images[0]));
      check("downloaded bytes match the stored file", dl.bytes.equals(onDisk));
      let dlRange = false;
      try {
        await marketing.getImageForDownload(A, bothRes.content.content_id, 99);
      } catch (err) {
        dlRange = err instanceof AppError && err.statusCode === 400;
      }
      check("downloading an out-of-range variant -> 400", dlRange);
      let dlIsolated = false;
      try {
        await marketing.getImageForDownload(B, bothRes.content.content_id, 0);
      } catch (err) {
        dlIsolated = err instanceof AppError && err.statusCode === 404;
      }
      check("other retailer downloading image -> 404", dlIsolated);

      // ---- [E] Soft-delete removes row from views AND files from storage -----
      console.log("\n[E] Soft-delete (FR-63/67): row hidden, image files removed");
      const delTarget = bothVars.images.slice();
      const beforeExist = delTarget.every((u) => fs.existsSync(diskPathFor(u)));
      check("BOTH content's images exist before delete", beforeExist);
      let delIsolated = false;
      try {
        await marketing.deleteContent(B, bothRes.content.content_id);
      } catch (err) {
        delIsolated = err instanceof AppError && err.statusCode === 404;
      }
      check("other retailer deleteContent -> 404", delIsolated);
      await marketing.deleteContent(A, bothRes.content.content_id);
      const afterGone = delTarget.every((u) => !fs.existsSync(diskPathFor(u)));
      check("image files removed from storage after delete", afterGone, delTarget.map(diskPathFor).join(", "));
      let getAfterDelete = false;
      try {
        await marketing.getContent(A, bothRes.content.content_id);
      } catch (err) {
        getAfterDelete = err instanceof AppError && err.statusCode === 404;
      }
      check("deleted content -> 404 on getContent", getAfterDelete);
      const listAfter = await marketing.listRequests(A);
      const stillListed = listAfter.requests
        .find((r) => r.request_id === bothRes.request.request_id)
        ?.content.some((c) => c.content_id === bothRes.content.content_id);
      check("deleted content no longer in listing", !stillListed);
      let secondDelete = false;
      try {
        await marketing.deleteContent(A, bothRes.content.content_id);
      } catch (err) {
        secondDelete = err instanceof AppError && err.statusCode === 404;
      }
      check("re-deleting already-deleted content -> 404", secondDelete);

      // ---- [K] Marketing content for an APPLIED promotion (Module 8 × 7) -----
      console.log("\n[K] Promotion marketing references the real discount figures");
      const promotionService = await import("../src/modules/promotion/promotion.service.ts");
      // Seed a PENDING 40%-off suggestion for A's product (price 2500 → 1500).
      const sug = await prisma.promotionSuggestion.create({
        data: {
          retailer_id: A,
          product_id: pA.product_id,
          suggestion_type: "CLEARANCE",
          suggested_discount: 40,
          rationale: "test clearance",
        },
      });
      // Generating for a NOT-YET-APPLIED promotion is rejected (409).
      let pendingRejected = false;
      try {
        await marketing.createPromotionRequestAndGenerate(A, {
          promotion_id: sug.suggestion_id, campaign_type: "sale", content_type: "CAPTION", num_variations: 2,
        });
      } catch (err) {
        pendingRejected = err instanceof AppError && err.statusCode === 409;
      }
      check("promo marketing for a non-applied promotion -> 409", pendingRejected);

      await promotionService.applyPromotion(A, sug.suggestion_id, { duration_days: 7 });
      const promoRes = await marketing.createPromotionRequestAndGenerate(A, {
        promotion_id: sug.suggestion_id, campaign_type: "clearance sale", content_type: "CAPTION", num_variations: 2,
      });
      const promoCaps = (promoRes.content.variations as { captions: string[] }).captions;
      check("promo content generated with captions", promoCaps.length === 2);
      check("promo content links to the promotion", promoRes.content.promotion_id === sug.suggestion_id);
      const capsJoined = promoCaps.join(" ");
      check("caption references the discount % (40)", /\b40\b/.test(capsJoined), capsJoined.slice(0, 160));
      const listP = await marketing.listRequests(A);
      const listedP = listP.requests.find((r) => r.request_id === promoRes.request.request_id);
      check("promo request appears in listing with its promotion", !!listedP && (listedP as { promotion?: { suggestion_id?: string } }).promotion?.suggestion_id === sug.suggestion_id);
      // Tenant isolation: B cannot generate for A's promotion.
      let promoIso = false;
      try {
        await marketing.createPromotionRequestAndGenerate(B, {
          promotion_id: sug.suggestion_id, campaign_type: "sale", content_type: "CAPTION", num_variations: 1,
        });
      } catch (err) {
        promoIso = err instanceof AppError && err.statusCode === 404;
      }
      check("B generating for A's promotion -> 404", promoIso);
    }

    console.log(
      `\n${failures === 0 ? "ALL PASSED ✅" : `${failures} CHECK(S) FAILED ❌`}${skipped ? ` (${skipped} skipped)` : ""}`,
    );
  } finally {
    for (const r of retailers) {
      await prisma.marketingContent.deleteMany({ where: { retailer_id: r.id } });
      await prisma.marketingRequest.deleteMany({ where: { retailer_id: r.id } });
      await prisma.promotionSuggestion.deleteMany({ where: { retailer_id: r.id } });
      await prisma.product.deleteMany({ where: { retailer_id: r.id } });
      await prisma.retailer.deleteMany({ where: { retailer_id: r.id } });
      await prisma.user.deleteMany({ where: { user_id: r.userId } });
      // Best-effort: remove the retailer's upload folders (marketing + products).
      for (const cat of ["marketing", "products"]) {
        fs.rmSync(path.join(env.MARKETING_UPLOADS_DIR, cat, r.id), {
          recursive: true,
          force: true,
        });
      }
    }
  }

  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
