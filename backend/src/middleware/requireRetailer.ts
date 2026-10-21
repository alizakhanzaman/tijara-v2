import type { RequestHandler } from "express";
import { UserRole } from "../../generated/prisma/enums.ts";
import { AppError } from "../utils/AppError.ts";

/**
 * Guards retailer-scoped routes: the caller must be a retailer whose token
 * carries a retailer_id. Admins (retailer_id === null) are rejected here — they
 * have their own routes and are never a tenant.
 */
export const requireRetailer: RequestHandler = (req, _res, next) => {
  if (
    !req.user ||
    req.user.role !== UserRole.RETAILER ||
    !req.user.retailer_id
  ) {
    next(new AppError("Retailer access required", 403));
    return;
  }
  next();
};
