import { z } from "zod";

export const createEntrySchema = z.object({
  trigger_pattern: z.string().trim().min(1, "trigger_pattern is required"),
  agent_response: z.string().trim().min(1, "agent_response is required"),
  agent_action: z.string().trim().min(1, "agent_action is required"),
});

export type CreateEntryInput = z.infer<typeof createEntrySchema>;

// Partial update / toggle — at least one field required.
export const updateEntrySchema = z
  .object({
    trigger_pattern: z.string().trim().min(1, "trigger_pattern must not be empty").optional(),
    agent_response: z.string().trim().min(1, "agent_response must not be empty").optional(),
    agent_action: z.string().trim().min(1, "agent_action must not be empty").optional(),
    is_active: z.boolean().optional(),
  })
  .refine((data) => Object.keys(data).length > 0, {
    message: "At least one field must be provided",
  });

export type UpdateEntryInput = z.infer<typeof updateEntrySchema>;

export const entryIdParamSchema = z.object({
  id: z.string().trim().min(1, "id is required"),
});
