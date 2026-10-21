import { z } from "zod";

export const vendorIdParamSchema = z.object({
  id: z.string().trim().min(1, "id is required"),
});

export const createVendorSchema = z.object({
  vendor_name: z.string().trim().min(1, "vendor_name is required"),
  contact_email: z.email("contact_email must be a valid email"),
  contact_phone: z.string().trim().min(1, "contact_phone is required"),
  product_categories: z.string().trim().min(1, "product_categories is required"),
});

export type CreateVendorInput = z.infer<typeof createVendorSchema>;

export const updateVendorSchema = z
  .object({
    vendor_name: z.string().trim().min(1, "vendor_name must not be empty").optional(),
    contact_email: z.email("contact_email must be a valid email").optional(),
    contact_phone: z.string().trim().min(1, "contact_phone must not be empty").optional(),
    product_categories: z
      .string()
      .trim()
      .min(1, "product_categories must not be empty")
      .optional(),
  })
  .refine((data) => Object.keys(data).length > 0, {
    message: "At least one field must be provided",
  });

export type UpdateVendorInput = z.infer<typeof updateVendorSchema>;
