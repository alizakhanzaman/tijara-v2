import type { UserRole } from "../../generated/prisma/enums.ts";

declare global {
  namespace Express {
    interface Request {
      user?: {
        id: string;
        role: UserRole;
        retailer_id: string | null;
      };
      token?: string;
      // Raw request bytes, captured by express.json's verify hook. Used by the
      // webhook debug logging (and, later, Meta X-Hub-Signature-256 validation).
      rawBody?: string;
    }
  }
}

export {};
