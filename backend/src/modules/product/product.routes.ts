import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import { uploadSingleImage } from "../../middleware/upload.ts";
import * as productController from "./product.controller.ts";
import * as stockController from "./stock.controller.ts";

const router = Router();

router.use(authenticate, requireRetailer);

router.get("/", productController.listProducts);
router.post("/", productController.createProduct);

// Module 5 Phase C. Static path — registered before "/:id/..." to avoid capture.
router.post("/rebuild-index", productController.rebuildProductIndex);

router.get("/:id", productController.getProduct);
router.patch("/:id", productController.updateProduct);
router.delete("/:id", productController.deleteProduct);
router.post("/:id/reactivate", productController.reactivateProduct);
// Module 4 — product variants. A variant is itself a Product, so its price/
// stock/image edits reuse PATCH /:id, /:id/adjust-stock and /:id/image.
router.get("/:id/variants", productController.listVariants);
router.post("/:id/variants", productController.addVariant);
router.post("/:id/generate-keywords", productController.generateProductKeywords);
// Module 4 — product photo upload (multipart, field "image").
router.post("/:id/image", uploadSingleImage, productController.uploadProductImage);

// Stock ledger (all quantity changes flow through here).
router.post("/:id/adjust-stock", stockController.adjustStock);
router.get("/:id/stock-history", stockController.getStockHistory);

export default router;
