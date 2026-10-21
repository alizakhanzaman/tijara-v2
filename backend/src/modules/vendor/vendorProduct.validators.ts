import { z } from "zod";

// quality_rating is a 0..5 scale (schema column is Decimal(3,2)); flagged as an
// assumption since the SRS doesn't pin the scale. delivery_days is whole days.
export const createVendorProductSchema = z.object({
  product_id: z.string().trim().min(1, "product_id is required"),
  unit_price: z.number().positive("unit_price must be greater than 0"),
  quality_rating: z
    .number()
    .min(0, "quality_rating must be between 0 and 5")
    .max(5, "quality_rating must be between 0 and 5"),
  delivery_days: z
    .number()
    .int("delivery_days must be a whole number")
    .min(0, "delivery_days cannot be negative"),
});

export type CreateVendorProductInput = z.infer<typeof createVendorProductSchema>;

export const updateVendorProductSchema = z
  .object({
    unit_price: z.number().positive("unit_price must be greater than 0").optional(),
    quality_rating: z
      .number()
      .min(0, "quality_rating must be between 0 and 5")
      .max(5, "quality_rating must be between 0 and 5")
      .optional(),
    delivery_days: z
      .number()
      .int("delivery_days must be a whole number")
      .min(0, "delivery_days cannot be negative")
      .optional(),
  })
  .refine((data) => Object.keys(data).length > 0, {
    message: "At least one field must be provided",
  });

export type UpdateVendorProductInput = z.infer<typeof updateVendorProductSchema>;

export const vendorProductIdParamSchema = z.object({
  id: z.string().trim().min(1, "id is required"),
});
