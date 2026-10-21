import { Router } from "express";
import * as knowledgeController from "./knowledge.controller.ts";

// Mounted under the admin router, which already applies authenticate + requireAdmin,
// so every route here is admin-only.
const router = Router();

router.get("/", knowledgeController.listEntries);
router.post("/", knowledgeController.createEntry);
router.patch("/:id", knowledgeController.updateEntry);

export default router;
