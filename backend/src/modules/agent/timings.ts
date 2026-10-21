import { env } from "../../config/env.ts";
import { prisma } from "../../lib/prisma.ts";

/**
 * Retailer-configurable agent timing settings (Module 5), resolved from the
 * `Retailer` row with env defaults as a safety fallback. Replaces the previously
 * hardcoded 30-minute constant.
 *
 *  - `sessionExpiryMinutes` drives BOTH the AgentSession inactivity window AND the
 *    DraftOrder expiry (the spec treats them as one "session/draft" window),
 *    checked lazily on the customer's next message.
 *  - `cancellationWindowHours` is how long after a CONFIRMED order was placed the
 *    customer may still cancel it via the agent (even though the session already
 *    closed COMPLETED). 0 disables post-order cancellation.
 *
 * One indexed primary-key lookup; cheap enough to call per message / per draft.
 */
export interface RetailerTimings {
  sessionExpiryMinutes: number;
  sessionTtlMs: number;
  cancellationWindowHours: number;
  cancellationWindowMs: number;
}

export async function getRetailerTimings(
  retailerId: string,
): Promise<RetailerTimings> {
  const r = await prisma.retailer.findUnique({
    where: { retailer_id: retailerId },
    select: { session_expiry_minutes: true, cancellation_window_hours: true },
  });
  const sessionExpiryMinutes =
    r?.session_expiry_minutes ?? env.SESSION_INACTIVITY_MINUTES;
  const cancellationWindowHours =
    r?.cancellation_window_hours ?? env.ORDER_CANCELLATION_WINDOW_HOURS;
  return {
    sessionExpiryMinutes,
    sessionTtlMs: sessionExpiryMinutes * 60_000,
    cancellationWindowHours,
    cancellationWindowMs: cancellationWindowHours * 60 * 60_000,
  };
}
