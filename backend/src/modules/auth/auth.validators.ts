import { z } from "zod";

export const passwordSchema = z
  .string()
  .min(8, "Password must be at least 8 characters long")
  .max(72, "Password must be at most 72 characters long")
  .regex(/[a-z]/, "Password must contain at least one lowercase letter")
  .regex(/[A-Z]/, "Password must contain at least one uppercase letter")
  .regex(/[0-9]/, "Password must contain at least one number");

export const registerRetailerSchema = z.object({
  email: z.email("Invalid email address"),
  password: passwordSchema,
  full_name: z.string().trim().min(1, "full_name is required"),
  business_name: z.string().trim().min(1, "business_name is required"),
  business_type: z.string().trim().min(1, "business_type is required"),
  operating_hours: z.string().trim().min(1, "operating_hours is required"),
  city: z.string().trim().min(1, "city is required"),
  phone_number: z.string().trim().min(1, "phone_number is required"),
});

export type RegisterRetailerInput = z.infer<typeof registerRetailerSchema>;

export const loginSchema = z.object({
  email: z.email("Invalid email address"),
  password: z.string().min(1, "password is required"),
});

export type LoginInput = z.infer<typeof loginSchema>;

export const forgotPasswordSchema = z.object({
  email: z.email("Invalid email address"),
});

export type ForgotPasswordInput = z.infer<typeof forgotPasswordSchema>;

export const resetPasswordSchema = z.object({
  email: z.email("Invalid email address"),
  otp: z
    .string()
    .trim()
    .regex(/^\d{6}$/, "OTP must be a 6-digit code"),
  new_password: passwordSchema,
});

export type ResetPasswordInput = z.infer<typeof resetPasswordSchema>;
