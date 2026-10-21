import { asyncHandler } from "../../utils/asyncHandler.ts";
import { AppError } from "../../utils/AppError.ts";
import * as authService from "./auth.service.ts";
import {
  forgotPasswordSchema,
  loginSchema,
  registerRetailerSchema,
  resetPasswordSchema,
} from "./auth.validators.ts";

// Deliberately generic so registered emails can't be enumerated.
const FORGOT_PASSWORD_MESSAGE =
  "If an account exists for that email, a password reset code has been sent.";

export const registerRetailer = asyncHandler(async (req, res) => {
  const input = registerRetailerSchema.parse(req.body);
  const user = await authService.registerRetailer(input);
  res.status(201).json({ user });
});

export const login = asyncHandler(async (req, res) => {
  const input = loginSchema.parse(req.body);
  const result = await authService.login(input);
  res.status(200).json(result);
});

export const forgotPassword = asyncHandler(async (req, res) => {
  const input = forgotPasswordSchema.parse(req.body);
  await authService.requestPasswordReset(input.email);
  res.status(200).json({ message: FORGOT_PASSWORD_MESSAGE });
});

export const resetPassword = asyncHandler(async (req, res) => {
  const input = resetPasswordSchema.parse(req.body);
  await authService.resetPassword(input);
  res.status(200).json({
    message: "Password has been reset. Please log in with your new password.",
  });
});

export const logout = asyncHandler(async (req, res) => {
  if (!req.user || !req.token) {
    throw new AppError("Not authenticated", 401);
  }
  await authService.logout(req.user.id, req.token);
  res.status(200).json({ message: "Logged out successfully" });
});
