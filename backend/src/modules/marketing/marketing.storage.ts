import { storage } from "../../lib/storage/index.ts";
import type { GeneratedImagePayload } from "./marketing.aiClient.ts";

/**
 * Module 7 marketing-image storage — thin adapters over the shared storage driver
 * (Cloudinary in the demo, local disk in tests/offline). Retailer isolation
 * (FR-68) comes from the driver scoping every file by retailerId under the
 * "marketing" category. Swapping the storage backend is entirely inside
 * src/lib/storage — this module and the service never change.
 */

/** Persist each generated image variant and return their URLs (order preserved).
 *  Uploads run in parallel — with a cloud driver the round-trips dominate, so
 *  parallelising several variants noticeably cuts the synchronous request time. */
export async function persistImages(
  retailerId: string,
  images: GeneratedImagePayload[],
): Promise<string[]> {
  return Promise.all(
    images.map((img) =>
      storage.upload({
        retailerId,
        category: "marketing",
        bytes: Buffer.from(img.base64, "base64"),
        extension: img.extension,
        contentType: img.mime_type,
      }),
    ),
  );
}

/**
 * Remove the images backing the given URLs (FR-63: deletion removes associated
 * images from storage). Best-effort and idempotent.
 */
export async function removeImages(
  _retailerId: string,
  urls: string[],
): Promise<void> {
  await storage.deleteByUrls(urls);
}
