import { z } from "zod";

export const orderIdParamSchema = z.object({
  id: z.string().trim().min(1, "id is required"),
});

// POST /orders/manual (Module 4 FE-6) — log a walk-in / phone sale directly.
export const createManualOrderSchema = z.object({
  items: z
    .array(
      z.object({
        product_id: z.string().trim().min(1, "product_id is required"),
        quantity: z.number().int().positive("quantity must be a positive integer"),
      }),
    )
    .min(1, "At least one item is required"),
});

export type CreateManualOrderInput = z.infer<typeof createManualOrderSchema>;
