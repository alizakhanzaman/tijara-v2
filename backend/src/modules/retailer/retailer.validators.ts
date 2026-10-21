import { z } from "zod";

// All fields optional (partial update), but at least one must be present.
// full_name lives on the User (the retailer's own personal name — FE-3), the rest
// on RetailerProfile; the service splits the write across both tables.
export const updateProfileSchema = z
  .object({
    full_name: z.string().trim().min(1, "full_name must not be empty").optional(),
    business_name: z.string().trim().min(1, "business_name must not be empty").optional(),
    business_type: z.string().trim().min(1, "business_type must not be empty").optional(),
    operating_hours: z
      .string()
      .trim()
      .min(1, "operating_hours must not be empty")
      .optional(),
    city: z.string().trim().min(1, "city must not be empty").optional(),
    phone_number: z.string().trim().min(1, "phone_number must not be empty").optional(),
  })
  .refine((data) => Object.keys(data).length > 0, {
    message: "At least one field must be provided",
  });

export type UpdateProfileInput = z.infer<typeof updateProfileSchema>;

// Agent timing settings (Module 5) — retailer-configurable, with bounds that keep
// the flow from being misconfigured into something broken:
//  - session_expiry_minutes: 5–120 (too short cuts off real conversations; too long
//    keeps stale sessions/drafts open indefinitely). Drives session + draft expiry.
//  - cancellation_window_hours: 0–72 (0 disables post-order cancellation entirely).
// Partial update, but at least one field must be present.
export const updateAgentSettingsSchema = z
  .object({
    session_expiry_minutes: z
      .number()
      .int("session_expiry_minutes must be a whole number")
      .min(5, "session_expiry_minutes must be at least 5")
      .max(120, "session_expiry_minutes must be at most 120")
      .optional(),
    cancellation_window_hours: z
      .number()
      .int("cancellation_window_hours must be a whole number")
      .min(0, "cancellation_window_hours must be at least 0")
      .max(72, "cancellation_window_hours must be at most 72")
      .optional(),
  })
  .refine((data) => Object.keys(data).length > 0, {
    message: "At least one field must be provided",
  });

export type UpdateAgentSettingsInput = z.infer<typeof updateAgentSettingsSchema>;

// Retailer branding (Module 7). The accent colour is a #RRGGBB hex; null clears it
// (→ fall back to the default StyleTemplate palette). The logo is set/cleared via
// its own multipart upload / delete endpoints, not here.
const HEX_COLOR = /^#(?:[0-9a-fA-F]{6})$/;
export const updateBrandingSchema = z.object({
  brand_accent_color: z
    .string()
    .regex(HEX_COLOR, "brand_accent_color must be a 6-digit hex colour like #0C7563")
    .nullable(),
});

export type UpdateBrandingInput = z.infer<typeof updateBrandingSchema>;
