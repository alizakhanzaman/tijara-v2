import { randomUUID } from "node:crypto";
import { v2 as cloudinary } from "cloudinary";
import { env } from "../../config/env.ts";
import type { StorageDriver, UploadDocumentInput, UploadInput } from "./types.ts";

/**
 * Cloudinary storage driver — the configured "cloud storage" path (SRS FE-1/FR-68).
 * Files live under tijara/<category>/<retailerId>/ in the account, giving
 * per-retailer isolation. We store Cloudinary's secure_url; deletion derives the
 * public_id back from that URL.
 */
export class CloudinaryStorageDriver implements StorageDriver {
  readonly name = "cloudinary";

  constructor() {
    cloudinary.config({
      cloud_name: env.CLOUDINARY_CLOUD_NAME,
      api_key: env.CLOUDINARY_API_KEY,
      api_secret: env.CLOUDINARY_API_SECRET,
      secure: true,
    });
  }

  private folder(retailerId: string, category: string): string {
    // basename guards against a retailerId ever carrying a path separator.
    return `tijara/${category}/${retailerId.replace(/[^a-zA-Z0-9_-]/g, "")}`;
  }

  async upload(input: UploadInput): Promise<string> {
    const dataUri = `data:${input.contentType};base64,${input.bytes.toString("base64")}`;
    const result = await cloudinary.uploader.upload(dataUri, {
      folder: this.folder(input.retailerId, input.category),
      public_id: `${Date.now()}-${randomUUID().slice(0, 8)}`,
      resource_type: "image",
      overwrite: false,
    });
    return result.secure_url;
  }

  async uploadDocument(input: UploadDocumentInput): Promise<string> {
    const dataUri = `data:${input.contentType};base64,${input.bytes.toString("base64")}`;
    // Fixed public_id (slot) + overwrite → exactly one file per retailer per slot;
    // re-shares just replace it. resource_type "raw" for a non-image (PDF).
    const result = await cloudinary.uploader.upload(dataUri, {
      folder: this.folder(input.retailerId, input.category),
      public_id: input.slot,
      resource_type: "raw",
      overwrite: true,
      invalidate: true,
    });
    return result.secure_url;
  }

  async deleteByUrls(urls: string[]): Promise<void> {
    for (const url of urls) {
      const publicId = this.publicIdFromUrl(url);
      if (!publicId) continue;
      try {
        await cloudinary.uploader.destroy(publicId, { resource_type: "image" });
      } catch (err) {
        console.error(`[STORAGE] cloudinary destroy failed for ${publicId}:`, err);
      }
    }
  }

  async fetchBytes(url: string): Promise<Buffer> {
    const res = await fetch(url);
    if (!res.ok) throw new Error(`fetch ${url} -> ${res.status}`);
    return Buffer.from(await res.arrayBuffer());
  }

  /**
   * Extract the Cloudinary public_id (folder path + name, no extension) from a
   * delivery URL like
   *   https://res.cloudinary.com/<cloud>/image/upload/v123/tijara/marketing/<rid>/<id>.png
   * Only URLs for THIS cloud account are acted on (others return null and are
   * skipped), so a stale/local URL can't trigger a spurious destroy.
   */
  private publicIdFromUrl(url: string): string | null {
    if (!url.includes(`/${env.CLOUDINARY_CLOUD_NAME}/`) && env.CLOUDINARY_CLOUD_NAME) {
      // Not one of our Cloudinary URLs — skip.
      if (!url.startsWith("http") || !url.includes("res.cloudinary.com")) return null;
    }
    const m = url.match(/\/upload\/(?:v\d+\/)?(.+)$/);
    if (!m) return null;
    const withExt = m[1];
    const dot = withExt.lastIndexOf(".");
    return dot > 0 ? withExt.slice(0, dot) : withExt;
  }
}
