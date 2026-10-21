import { z } from "zod";

export const notificationIdParamSchema = z.object({
  id: z.string().trim().min(1, "id is required"),
});

// ?is_read=true / ?is_read=false (string from the query string -> boolean).
export const listNotificationsQuerySchema = z.object({
  is_read: z
    .enum(["true", "false"])
    .transform((v) => v === "true")
    .optional(),
});
export type ListNotificationsQuery = z.infer<typeof listNotificationsQuerySchema>;
