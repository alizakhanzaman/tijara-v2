import { randomUUID } from "node:crypto";
import fs from "node:fs/promises";
import path from "node:path";
import { env } from "../../config/env.ts";
import type { StorageDriver, UploadDocumentInput, UploadInput } from "./types.ts";

/**
 * Local-disk storage driver — the test/offline fallback. Writes under
 * <MARKETING_UPLOADS_DIR>/<category>/<retailerId>/ and serves at
 * <MARKETING_PUBLIC_PATH>/<category>/<retailerId>/<file> (the static mount in
 * app.ts covers the whole uploads dir). URLs are root-relative; clients prefix
 * the API host.
 */
export class LocalStorageDriver implements StorageDriver {
  readonly name = "local";

  private dirFor(retailerId: string, category: string): string {
    return path.join(
      env.MARKETING_UPLOADS_DIR,
      category,
      path.basename(retailerId),
    );
  }

  private urlFor(retailerId: string, category: string, filename: string): string {
    return `${env.MARKETING_PUBLIC_PATH}/${category}/${path.basename(retailerId)}/${filename}`;
  }

  async upload(input: UploadInput): Promise<string> {
    const dir = this.dirFor(input.retailerId, input.category);
    await fs.mkdir(dir, { recursive: true });
    const filename = `${Date.now()}-${randomUUID().slice(0, 8)}.${input.extension}`;
    await fs.writeFile(path.join(dir, filename), input.bytes);
    return this.urlFor(input.retailerId, input.category, filename);
  }

  async uploadDocument(input: UploadDocumentInput): Promise<string> {
    const dir = this.dirFor(input.retailerId, input.category);
    await fs.mkdir(dir, { recursive: true });
    // Fixed slot filename → overwrites in place (bounded to one file per retailer).
    const filename = `${path.basename(input.slot)}.${input.extension}`;
    await fs.writeFile(path.join(dir, filename), input.bytes);
    return this.urlFor(input.retailerId, input.category, filename);
  }

  async deleteByUrls(urls: string[]): Promise<void> {
    for (const url of urls) {
      const local = this.toLocalPath(url);
      if (!local) continue;
      try {
        await fs.unlink(local);
      } catch (err) {
        if ((err as NodeJS.ErrnoException).code !== "ENOENT") {
          console.error(`[STORAGE] failed to remove ${local}:`, err);
        }
      }
    }
  }

  async fetchBytes(url: string): Promise<Buffer> {
    const local = this.toLocalPath(url);
    if (local) return fs.readFile(local);
    // Absolute URL (e.g. an externally-hosted product image) — fetch it.
    const res = await fetch(url);
    if (!res.ok) throw new Error(`fetch ${url} -> ${res.status}`);
    return Buffer.from(await res.arrayBuffer());
  }

  /** Map a root-relative /uploads URL back to its on-disk path, or null. */
  private toLocalPath(url: string): string | null {
    const prefix = `${env.MARKETING_PUBLIC_PATH}/`;
    if (!url.startsWith(prefix)) return null;
    const rel = url.slice(prefix.length); // <category>/<retailerId>/<file>
    // Resolve within the uploads dir and guard against traversal.
    const resolved = path.resolve(env.MARKETING_UPLOADS_DIR, rel);
    const root = path.resolve(env.MARKETING_UPLOADS_DIR);
    if (resolved !== root && !resolved.startsWith(root + path.sep)) return null;
    return resolved;
  }
}
