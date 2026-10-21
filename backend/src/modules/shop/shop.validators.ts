import { z } from "zod";

export const createShopSchema = z.object({
  shop_name: z.string().trim().min(1, "shop_name is required"),
  description: z.string().trim().min(1, "description is required"),
  logo_url: z.url("logo_url must be a valid URL").optional(),
});

export type CreateShopInput = z.infer<typeof createShopSchema>;

export const updateShopSchema = z
  .object({
    shop_name: z.string().trim().min(1, "shop_name must not be empty").optional(),
    description: z.string().trim().min(1, "description must not be empty").optional(),
    logo_url: z.url("logo_url must be a valid URL").nullable().optional(),
  })
  .refine((data) => Object.keys(data).length > 0, {
    message: "At least one field must be provided",
  });

export type UpdateShopInput = z.infer<typeof updateShopSchema>;
