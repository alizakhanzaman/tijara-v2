import jwt from "jsonwebtoken";
import { env } from "../config/env.ts";
import type { UserRole } from "../../generated/prisma/enums.ts";

export interface JwtPayload {
  sub: string;
  role: UserRole;
  retailer_id: string | null;
}

export function signToken(payload: JwtPayload): string {
  return jwt.sign(payload, env.JWT_SECRET, {
    expiresIn: env.JWT_EXPIRES_IN_SECONDS,
  });
}

export function verifyToken(token: string): JwtPayload {
  return jwt.verify(token, env.JWT_SECRET) as JwtPayload;
}
