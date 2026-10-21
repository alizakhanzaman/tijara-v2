import { z } from "zod";
import { AccountStatus } from "../../../generated/prisma/enums.ts";
import type { AccountStatus as AccountStatusType } from "../../../generated/prisma/enums.ts";

const accountStatusValues = Object.values(AccountStatus) as [
  AccountStatusType,
  ...AccountStatusType[],
];

export const listRetailersQuerySchema = z.object({
  account_status: z.enum(accountStatusValues).optional(),
});

export type ListRetailersQuery = z.infer<typeof listRetailersQuerySchema>;

export const retailerIdParamSchema = z.object({
  id: z.string().trim().min(1, "id is required"),
});

// GET /admin/stats — the "active retailer" window is caller-tunable (default 30
// days) so the definition of "active" stays explicit rather than hard-coded.
export const platformStatsQuerySchema = z.object({
  active_days: z.coerce.number().int().positive().max(365).default(30),
});

export type PlatformStatsQuery = z.infer<typeof platformStatsQuerySchema>;
