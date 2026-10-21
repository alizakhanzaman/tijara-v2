import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import { uploadSingleImage } from "../../middleware/upload.ts";
import * as shopController from "./shop.controller.ts";

const router = Router();

router.use(authenticate, requireRetailer);

router.get("/", shopController.getShop);
router.post("/", shopController.createShop);
router.patch("/", shopController.updateShop);
// Shop logo photo upload (multipart, field "image"). Requires the shop to exist.
router.post("/logo", uploadSingleImage, shopController.uploadShopLogo);

export default router;
