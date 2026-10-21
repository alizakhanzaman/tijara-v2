import { Router } from "express";
import { authenticate } from "../../middleware/auth.ts";
import { requireRetailer } from "../../middleware/requireRetailer.ts";
import * as conversationController from "./conversation.controller.ts";

// Module 5 read API — retailer-scoped, read-only conversation history.
const router = Router();

router.use(authenticate, requireRetailer);

router.get("/", conversationController.listConversations);
router.get("/:id", conversationController.getConversation);
router.delete("/:id", conversationController.deleteConversation);

export default router;
