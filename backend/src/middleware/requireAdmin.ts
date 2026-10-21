import type { RequestHandler } from "express";
import { UserRole } from "../../generated/prisma/enums.ts";
import { AppError } from "../utils/AppError.ts";

export const requireAdmin: RequestHandler = (req, _res, next) => {
  if (!req.user || req.user.role !== UserRole.ADMIN) {
    next(new AppError("Admin access required", 403));
    return;
  }
  next();
};
