import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import * as authController from "./auth.controller.ts";

const router = Router();

router.post("/register/retailer", authController.registerRetailer);
router.post("/login", authController.login);
router.post("/forgot-password", authController.forgotPassword);
router.post("/reset-password", authController.resetPassword);
router.post("/logout", authenticate, authController.logout);

export default router;
