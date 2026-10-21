import { env } from "../../config/env.ts";
import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";
import { scoreTrigger } from "./knowledge.matching.ts";
import type { CreateEntryInput, UpdateEntryInput } from "./knowledge.validators.ts";

const updaterSelect = {
  user_id: true,
  full_name: true,
  email: true,
} as const;

/**
 * Module 1 describes a single *global* AI Agent knowledge base. The schema keeps
 * `version` and `updated_by` on AiKnowledgeBase (the container), not on each
 * KnowledgeBaseEntry — so versioning is deliberately coarse: it tracks the KB as
 * a whole, and every entry mutation bumps it. Here we fetch that global KB,
 * creating it lazily on first write.
 *
 * The KB is born at version 0 (pristine/empty); each subsequent entry mutation
 * increments it, so `version` == the number of changes applied (first entry -> 1).
 */
async function getOrCreateGlobalKb(adminId: string) {
  const existing = await prisma.aiKnowledgeBase.findFirst();
  if (existing) {
    return existing;
  }
  return prisma.aiKnowledgeBase.create({
    data: { version: 0, updated_by: adminId },
  });
}

/**
 * KB short-circuit lookup used by the AI Agent (Module 5) — the cheap, free,
 * deterministic first layer before the LLM fallback. Scans the global KB's ACTIVE
 * entries and scores each trigger against the message with typo-tolerant
 * keyword-overlap matching (see knowledge.matching.ts for the approach + why):
 * both sides are normalized (lowercase, punctuation stripped, whitespace
 * collapsed), a whole-phrase word-boundary substring is an exact hit, otherwise
 * the fraction of the trigger's significant words present (each matched
 * order-independently and with a small per-word edit-distance tolerance) must
 * reach KB_MATCH_THRESHOLD (0.75). Returns the BEST-scoring qualifying entry
 * (ratio, then most words matched, then trigger_pattern asc for determinism), or
 * null when nothing qualifies (the caller then falls back to the AI service).
 * The KB is a single *global* KB (Module 1), so this is intentionally not
 * retailer-scoped. No Gemini/NLP model — stays instant and free.
 */
export async function findMatchingEntry(messageText: string) {
  const entries = await prisma.knowledgeBaseEntry.findMany({
    where: { is_active: true },
    orderBy: { trigger_pattern: "asc" },
  });

  const threshold = env.KB_MATCH_THRESHOLD;
  let best: { entry: (typeof entries)[number]; ratio: number; matched: number } | null =
    null;

  for (const entry of entries) {
    const s = scoreTrigger(entry.trigger_pattern, messageText);
    const qualifies = s.exact || (s.total > 0 && s.ratio >= threshold);
    if (!qualifies) continue;
    // Prefer the highest ratio, then the most words matched (more specific
    // trigger wins, e.g. "cancel my order" over a bare "order"); ties fall to the
    // first in trigger_pattern asc order (entries are already sorted).
    if (
      best === null ||
      s.ratio > best.ratio ||
      (s.ratio === best.ratio && s.matched > best.matched)
    ) {
      best = { entry, ratio: s.ratio, matched: s.matched };
    }
  }

  return best ? best.entry : null;
}

/** Lists all entries of the global KB plus its version/author metadata. */
export async function listEntries() {
  const kb = await prisma.aiKnowledgeBase.findFirst({
    include: {
      updater: { select: updaterSelect },
      entries: { orderBy: { trigger_pattern: "asc" } },
    },
  });

  if (!kb) {
    return { knowledge_base: null, entries: [] };
  }

  const { entries, ...knowledge_base } = kb;
  return { knowledge_base, entries };
}

/**
 * Creates a new entry under the global KB and bumps the KB version, stamping the
 * acting admin as updated_by. Both writes happen in one transaction so the
 * version never drifts out of sync with the entries.
 */
export async function createEntry(adminId: string, input: CreateEntryInput) {
  const kb = await getOrCreateGlobalKb(adminId);

  const [entry] = await prisma.$transaction([
    prisma.knowledgeBaseEntry.create({
      data: {
        knowledge_base_id: kb.knowledge_base_id,
        trigger_pattern: input.trigger_pattern,
        agent_response: input.agent_response,
        agent_action: input.agent_action,
      },
    }),
    prisma.aiKnowledgeBase.update({
      where: { knowledge_base_id: kb.knowledge_base_id },
      data: { version: { increment: 1 }, updated_by: adminId },
    }),
  ]);

  return entry;
}

/**
 * Updates or toggles an entry (any subset of trigger_pattern, agent_response,
 * agent_action, is_active) and bumps the owning KB's version.
 */
export async function updateEntry(
  adminId: string,
  entryId: string,
  input: UpdateEntryInput,
) {
  const entry = await prisma.knowledgeBaseEntry.findUnique({
    where: { entry_id: entryId },
  });

  if (!entry) {
    throw new AppError("Knowledge base entry not found", 404);
  }

  const [updated] = await prisma.$transaction([
    prisma.knowledgeBaseEntry.update({
      where: { entry_id: entryId },
      data: input,
    }),
    prisma.aiKnowledgeBase.update({
      where: { knowledge_base_id: entry.knowledge_base_id },
      data: { version: { increment: 1 }, updated_by: adminId },
    }),
  ]);

  return updated;
}
