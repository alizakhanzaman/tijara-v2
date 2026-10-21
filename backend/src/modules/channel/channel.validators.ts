import { z } from "zod";

/**
 * Module 5 (self-service channels) — validators for the retailer-driven
 * connect flow. A discriminated union on `platform` so each platform requires
 * its own identifier. `app_secret` is optional: a retailer using their own Meta
 * app supplies it so we can verify their webhook signatures with it (else the
 * platform env secret is the fallback). `page_id` (IG) is optional but needed for
 * outbound replies on the Facebook-Page messaging path.
 */
export const connectChannelSchema = z.discriminatedUnion("platform", [
  z.object({
    platform: z.literal("WHATSAPP"),
    phone_number_id: z.string().trim().min(1, "Phone number ID is required"),
    access_token: z.string().trim().min(1, "Access token is required"),
    verify_token: z.string().trim().min(1, "Verify token is required"),
    app_secret: z.string().trim().min(1).optional(),
    business_account_id: z.string().trim().optional(),
  }),
  z.object({
    platform: z.literal("INSTAGRAM"),
    instagram_business_account_id: z
      .string()
      .trim()
      .min(1, "Instagram business account ID is required"),
    access_token: z.string().trim().min(1, "Access token is required"),
    verify_token: z.string().trim().min(1, "Verify token is required"),
    app_secret: z.string().trim().min(1).optional(),
    page_id: z.string().trim().optional(),
  }),
]);
export type ConnectChannelInput = z.infer<typeof connectChannelSchema>;

export const channelIdParamSchema = z.object({
  id: z.string().uuid(),
});
