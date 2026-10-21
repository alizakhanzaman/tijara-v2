/**
 * Storage abstraction for Module 7 (product photos + generated marketing images).
 *
 * Two drivers implement this: `cloudinary` (the configured production/demo path —
 * the SRS's "cloud storage") and `local` (disk under backend/uploads, the
 * test/offline fallback). Callers deal only in this interface + the returned
 * URLs, so switching drivers never touches the service layer.
 *
 * `category` scopes files into a subtree ("products" | "marketing" | "shop"…);
 * every file is additionally scoped by retailerId (FR-68 retailer isolation).
 */
export type StorageCategory =
  | "products"
  | "marketing"
  | "catalog"
  | "shop"
  | "brand";

export interface UploadInput {
  retailerId: string;
  category: StorageCategory;
  bytes: Buffer;
  /** File extension without dot, e.g. "png", "jpg". */
  extension: string;
  contentType: string;
}

/**
 * A NON-image document (e.g. the catalog PDF). Uses a FIXED, deterministic slot per
 * retailer (`slot`) so re-uploading OVERWRITES the same file — storage stays bounded
 * to one file per retailer per slot (never accumulates), and the URL always serves
 * the latest content. (Module 5 catalog share.)
 */
export interface UploadDocumentInput {
  retailerId: string;
  category: StorageCategory;
  bytes: Buffer;
  extension: string;
  contentType: string;
  /** Stable filename slot within the retailer's folder (no extension), e.g. "catalog". */
  slot: string;
}

export interface StorageDriver {
  /** Human-readable driver name, for logging/debug. */
  readonly name: string;
  /** Store the bytes and return a URL that resolves the image. */
  upload(input: UploadInput): Promise<string>;
  /** Store a document at a fixed per-retailer slot (overwrites in place) and return
   *  a publicly-resolvable URL. Bounded storage — one file per retailer per slot. */
  uploadDocument(input: UploadDocumentInput): Promise<string>;
  /** Remove the images backing the given URLs. Best-effort, idempotent. */
  deleteByUrls(urls: string[]): Promise<void>;
  /** Fetch the raw bytes for a URL this driver produced (used to feed the
   *  product photo to the ai-service for compositing). */
  fetchBytes(url: string): Promise<Buffer>;
}
