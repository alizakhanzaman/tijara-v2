import type { Request } from "express";
import { AppError } from "./AppError.ts";

/**
 * Extracts the authenticated retailer's id from the request. requireRetailer
 * guarantees it is present; this re-checks so the value is typed non-null and
 * the tenant scoping is explicit at every call site.
 */
export function getRetailerId(req: Request): string {
  const id = req.user?.retailer_id;
  if (!id) {
    throw new AppError("Retailer context required", 403);
  }
  return id;
}
