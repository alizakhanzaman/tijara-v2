import type { ErrorRequestHandler, RequestHandler } from "express";
import { MulterError } from "multer";
import { ZodError } from "zod";
import { AppError } from "../utils/AppError.ts";

export const errorHandler: ErrorRequestHandler = (err, _req, res, _next) => {
  if (err instanceof ZodError) {
    res.status(400).json({
      error: "ValidationError",
      message: "Invalid request data",
      details: err.issues.map((issue) => ({
        path: issue.path.join("."),
        message: issue.message,
      })),
    });
    return;
  }

  if (err instanceof AppError) {
    res.status(err.statusCode).json({ error: err.message });
    return;
  }

  // Multer upload errors (e.g. file too large) — client errors, not 500s.
  if (err instanceof MulterError) {
    const message =
      err.code === "LIMIT_FILE_SIZE"
        ? "Image is too large."
        : `Upload error: ${err.message}`;
    res.status(400).json({ error: message });
    return;
  }

  // Malformed request body — thrown by express.json() (body-parser) before the
  // route handler runs. It carries an HTTP status, so honor it as a 400 client
  // error instead of masking it as a 500.
  if (isBodyParseError(err)) {
    res.status(400).json({
      error: "ValidationError",
      message: "Request body is not valid JSON",
    });
    return;
  }

  console.error(err);
  res.status(500).json({ error: "Internal server error" });
};

function isBodyParseError(err: unknown): boolean {
  return (
    typeof err === "object" &&
    err !== null &&
    "type" in err &&
    (err as { type?: string }).type === "entity.parse.failed"
  );
}

export const notFoundHandler: RequestHandler = (_req, res) => {
  res.status(404).json({ error: "Not found" });
};
