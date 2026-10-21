import multer from "multer";
import { env } from "../config/env.ts";
import { AppError } from "../utils/AppError.ts";

/**
 * Multipart image upload (Module 4 product photos). Memory storage — the buffer
 * is handed straight to the storage driver (Cloudinary/local), no temp files.
 * Only real image types are accepted, and the size is capped
 * (MAX_IMAGE_UPLOAD_BYTES). A rejected type surfaces as AppError(400); an
 * over-size file is a MulterError mapped to 400 in errorHandler.
 */
const ALLOWED = new Map<string, string>([
  ["image/jpeg", "jpg"],
  ["image/png", "png"],
  ["image/webp", "webp"],
]);

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: env.MAX_IMAGE_UPLOAD_BYTES, files: 1 },
  fileFilter: (_req, file, cb) => {
    if (ALLOWED.has(file.mimetype)) {
      cb(null, true);
    } else {
      cb(new AppError("Unsupported file type. Use JPEG, PNG, or WebP.", 400));
    }
  },
});

/** Accept one file under the "image" field. */
export const uploadSingleImage = upload.single("image");

/** File extension (no dot) for a validated image MIME type. */
export function extensionForMime(mime: string): string {
  return ALLOWED.get(mime) ?? "bin";
}
