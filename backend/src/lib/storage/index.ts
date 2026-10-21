import { env } from "../../config/env.ts";
import { CloudinaryStorageDriver } from "./cloudinary.ts";
import { LocalStorageDriver } from "./local.ts";
import type { StorageDriver } from "./types.ts";

export type { StorageCategory, StorageDriver, UploadInput } from "./types.ts";

function cloudinaryConfigured(): boolean {
  return Boolean(
    env.CLOUDINARY_CLOUD_NAME &&
      env.CLOUDINARY_API_KEY &&
      env.CLOUDINARY_API_SECRET,
  );
}

/**
 * Pick the storage driver. STORAGE_DRIVER forces a choice; "auto" (default) uses
 * Cloudinary when it's configured, else local disk. Selected once at startup.
 */
function selectDriver(): StorageDriver {
  const forced = env.STORAGE_DRIVER;
  if (forced === "cloudinary") return new CloudinaryStorageDriver();
  if (forced === "local") return new LocalStorageDriver();
  return cloudinaryConfigured()
    ? new CloudinaryStorageDriver()
    : new LocalStorageDriver();
}

export const storage: StorageDriver = selectDriver();
