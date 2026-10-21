import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import * as notificationService from "./notification.service.ts";
import {
  listNotificationsQuerySchema,
  notificationIdParamSchema,
} from "./notification.validators.ts";

export const listNotifications = asyncHandler(async (req, res) => {
  const query = listNotificationsQuerySchema.parse(req.query);
  const notifications = await notificationService.listNotifications(
    getRetailerId(req),
    query,
  );
  res.status(200).json({ notifications });
});

export const markRead = asyncHandler(async (req, res) => {
  const { id } = notificationIdParamSchema.parse(req.params);
  const notification = await notificationService.markRead(getRetailerId(req), id);
  res.status(200).json({ notification });
});
