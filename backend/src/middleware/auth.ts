import { asyncHandler } from "../utils/asyncHandler.ts";
import { AppError } from "../utils/AppError.ts";
import { hashToken } from "../lib/hashToken.ts";
import { verifyToken } from "../lib/jwt.ts";
import { prisma } from "../lib/prisma.ts";

export const authenticate = asyncHandler(async (req, _res, next) => {
  const header = req.headers.authorization;
  if (!header || !header.startsWith("Bearer ")) {
    throw new AppError("Missing or invalid Authorization header", 401);
  }

  const token = header.slice("Bearer ".length).trim();

  let payload;
  try {
    payload = verifyToken(token);
  } catch {
    throw new AppError("Invalid or expired token", 401);
  }

  const session = await prisma.authSession.findFirst({
    where: {
      token_hash: hashToken(token),
      user_id: payload.sub,
      is_revoked: false,
    },
  });

  if (!session || session.expires_at.getTime() < Date.now()) {
    throw new AppError("Session expired or revoked", 401);
  }

  req.user = {
    id: payload.sub,
    role: payload.role,
    retailer_id: payload.retailer_id,
  };
  req.token = token;

  next();
});
