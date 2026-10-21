import { AccountStatus } from "../../../generated/prisma/enums.ts";
import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";

const userSummarySelect = {
  user_id: true,
  email: true,
  full_name: true,
  is_active: true,
  created_at: true,
} as const;

const profileSummarySelect = {
  business_name: true,
  city: true,
  phone_number: true,
} as const;

const retailerListInclude = {
  profile: { select: profileSummarySelect },
  user: { select: userSummarySelect },
} as const;

export async function listRetailers(accountStatus?: AccountStatus) {
  return prisma.retailer.findMany({
    where: accountStatus ? { account_status: accountStatus } : undefined,
    include: retailerListInclude,
    orderBy: { user: { created_at: "desc" } },
  });
}

export interface PlatformStats {
  retailers: {
    total: number;
    by_status: Record<AccountStatus, number>;
    // APPROVED retailers who logged in within the active window (see active_days).
    active: number;
    active_days: number;
  };
  catalog: { active_products: number; active_vendors: number };
  orders: { total: number; confirmed: number; in_active_window: number };
  ai_activity: { agent_sessions: number; messages_received: number };
  generated_at: string;
}

/**
 * Module 1 (FE-6) — platform-wide activity monitoring for the admin console.
 * Admin operates without tenant scoping (the User -> Admin split is the root of
 * the tenant model), so these are genuine cross-retailer aggregates, unlike every
 * retailer-facing metric which is scoped by retailer_id.
 *
 * "Active retailer" = an APPROVED account that has logged in within the last
 * `activeDays` days (last_login_at is stamped by the auth login flow). This is a
 * judgment call — approval alone doesn't prove a shop is still using the platform,
 * whereas a recent login does — and the window is caller-tunable so the definition
 * stays honest rather than hard-coded.
 */
export async function getPlatformStats(
  activeDays: number,
): Promise<PlatformStats> {
  const since = new Date(Date.now() - activeDays * 24 * 60 * 60 * 1000);

  const [
    byStatusRaw,
    activeRetailers,
    activeProducts,
    activeVendors,
    totalOrders,
    confirmedOrders,
    recentOrders,
    agentSessions,
    messageEvents,
  ] = await Promise.all([
    prisma.retailer.groupBy({ by: ["account_status"], _count: { _all: true } }),
    prisma.retailer.count({
      where: {
        account_status: AccountStatus.APPROVED,
        last_login_at: { gte: since },
      },
    }),
    prisma.product.count({ where: { is_active: true } }),
    prisma.vendor.count({ where: { is_active: true } }),
    prisma.order.count(),
    prisma.order.count({ where: { order_status: "CONFIRMED" } }),
    prisma.order.count({ where: { created_at: { gte: since } } }),
    prisma.agentSession.count(),
    prisma.messageEvent.count(),
  ]);

  // Seed every status at 0 so the shape is stable even when a status has no rows.
  const byStatus = Object.values(AccountStatus).reduce(
    (acc, status) => {
      acc[status] = 0;
      return acc;
    },
    {} as Record<AccountStatus, number>,
  );
  let total = 0;
  for (const row of byStatusRaw) {
    byStatus[row.account_status] = row._count._all;
    total += row._count._all;
  }

  return {
    retailers: {
      total,
      by_status: byStatus,
      active: activeRetailers,
      active_days: activeDays,
    },
    catalog: { active_products: activeProducts, active_vendors: activeVendors },
    orders: {
      total: totalOrders,
      confirmed: confirmedOrders,
      in_active_window: recentOrders,
    },
    ai_activity: {
      agent_sessions: agentSessions,
      messages_received: messageEvents,
    },
    generated_at: new Date().toISOString(),
  };
}

async function getRetailerOr404(id: string) {
  const retailer = await prisma.retailer.findUnique({
    where: { retailer_id: id },
  });
  if (!retailer) {
    throw new AppError("Retailer not found", 404);
  }
  return retailer;
}

export async function approveRetailer(id: string) {
  const retailer = await getRetailerOr404(id);

  if (retailer.account_status !== AccountStatus.PENDING) {
    throw new AppError(
      `Retailer cannot be approved from status ${retailer.account_status} (must be PENDING)`,
      409,
    );
  }

  return prisma.retailer.update({
    where: { retailer_id: id },
    data: {
      account_status: AccountStatus.APPROVED,
      approved_at: new Date(),
    },
    include: retailerListInclude,
  });
}

export async function rejectRetailer(id: string) {
  const retailer = await getRetailerOr404(id);

  if (retailer.account_status !== AccountStatus.PENDING) {
    throw new AppError(
      `Retailer cannot be rejected from status ${retailer.account_status} (must be PENDING)`,
      409,
    );
  }

  return prisma.retailer.update({
    where: { retailer_id: id },
    data: { account_status: AccountStatus.REJECTED },
    include: retailerListInclude,
  });
}

export async function suspendRetailer(id: string) {
  const retailer = await getRetailerOr404(id);

  if (retailer.account_status !== AccountStatus.APPROVED) {
    throw new AppError(
      `Retailer cannot be suspended from status ${retailer.account_status} (must be APPROVED)`,
      409,
    );
  }

  return prisma.retailer.update({
    where: { retailer_id: id },
    data: { account_status: AccountStatus.SUSPENDED },
    include: retailerListInclude,
  });
}
