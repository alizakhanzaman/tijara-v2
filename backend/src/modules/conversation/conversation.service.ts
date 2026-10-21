import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";

/**
 * Module 5 read API — retailer-scoped, read-only view of the AI Agent's
 * conversations (AgentSession + ConversationLog) so the retailer can see what
 * the agent has been saying to customers. No reply-from-app functionality.
 */

/** Session list, newest activity first, with customer + message-count summary. */
export async function listSessions(retailerId: string) {
  const sessions = await prisma.agentSession.findMany({
    where: { retailer_id: retailerId, is_deleted: false },
    orderBy: { last_activity_at: "desc" },
    select: {
      session_id: true,
      session_status: true,
      started_at: true,
      last_activity_at: true,
      customer: {
        select: { platform_identifier: true, platform: true, display_name: true },
      },
      _count: { select: { conversation_logs: true } },
    },
  });

  return sessions.map((s) => ({
    session_id: s.session_id,
    status: s.session_status,
    started_at: s.started_at,
    last_activity_at: s.last_activity_at,
    platform: s.customer.platform,
    platform_identifier: s.customer.platform_identifier,
    customer_name: s.customer.display_name,
    message_count: s._count.conversation_logs,
  }));
}

/** Full chronological ConversationLog thread for one session. 404 if not owned. */
export async function getSessionThread(retailerId: string, sessionId: string) {
  const session = await prisma.agentSession.findFirst({
    where: { session_id: sessionId, retailer_id: retailerId },
    select: {
      session_id: true,
      session_status: true,
      started_at: true,
      last_activity_at: true,
      customer: {
        select: { platform_identifier: true, platform: true, display_name: true },
      },
    },
  });
  if (!session) throw new AppError("Conversation not found", 404);

  const logs = await prisma.conversationLog.findMany({
    where: { session_id: sessionId, retailer_id: retailerId },
    orderBy: { timestamp: "asc" },
    select: {
      log_id: true,
      sender_type: true,
      message_content: true,
      source: true,
      intent_classified: true,
      timestamp: true,
    },
  });

  return {
    session: {
      session_id: session.session_id,
      status: session.session_status,
      started_at: session.started_at,
      last_activity_at: session.last_activity_at,
      platform: session.customer.platform,
      platform_identifier: session.customer.platform_identifier,
      customer_name: session.customer.display_name,
    },
    logs,
  };
}

/**
 * Soft-delete one conversation (AgentSession) so it no longer shows in the
 * retailer's list. Retailer-scoped — 404 (never 403) for another tenant's id.
 *
 * Soft (not hard) delete on purpose: ConversationLog and DraftOrder are REQUIRED
 * FKs to the session and Order references session_id, so a hard delete would
 * either fail or force detaching/destroying order history. Flagging `is_deleted`
 * preserves that graph while hiding the chat (same convention as products/
 * vendors/bundles/MarketingContent). Idempotent — re-deleting a hidden chat is a
 * no-op success. The agent loop won't resume a deleted session (see
 * resolveOrCreateSession), so a returning customer starts a fresh conversation.
 */
export async function deleteSession(retailerId: string, sessionId: string) {
  const { count } = await prisma.agentSession.updateMany({
    where: { session_id: sessionId, retailer_id: retailerId },
    data: { is_deleted: true },
  });
  if (count === 0) throw new AppError("Conversation not found", 404);
}
