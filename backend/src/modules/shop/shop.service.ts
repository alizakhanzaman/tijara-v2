import { extensionForMime } from "../../middleware/upload.ts";
import { prisma } from "../../lib/prisma.ts";
import { storage } from "../../lib/storage/index.ts";
import { AppError } from "../../utils/AppError.ts";
import type { CreateShopInput, UpdateShopInput } from "./shop.validators.ts";

/** Returns the retailer's own Shop, or 404 if not created yet. */
export async function getShop(retailerId: string) {
  const shop = await prisma.shop.findUnique({
    where: { retailer_id: retailerId },
  });
  if (!shop) {
    throw new AppError("Shop not found", 404);
  }
  return shop;
}

/** Creates the retailer's Shop. Shop.retailer_id is unique -> one per retailer. */
export async function createShop(retailerId: string, input: CreateShopInput) {
  const existing = await prisma.shop.findUnique({
    where: { retailer_id: retailerId },
  });
  if (existing) {
    throw new AppError("Shop already exists for this retailer", 409);
  }

  return prisma.shop.create({
    data: {
      retailer_id: retailerId,
      shop_name: input.shop_name,
      description: input.description,
      logo_url: input.logo_url ?? null,
    },
  });
}

export async function updateShop(retailerId: string, input: UpdateShopInput) {
  const existing = await prisma.shop.findUnique({
    where: { retailer_id: retailerId },
  });
  if (!existing) {
    throw new AppError("Shop not found", 404);
  }

  return prisma.shop.update({
    where: { retailer_id: retailerId },
    data: input,
  });
}

/**
 * Sets the shop logo from an uploaded image (multipart), mirroring the Module 4
 * product-photo flow (`setProductImage`): store the bytes via the shared storage
 * driver, point `Shop.logo_url` at the returned URL, and clean up the previous
 * file. The shop must already exist (create it first).
 */
export async function setShopLogo(
  retailerId: string,
  file: { buffer: Buffer; mimetype: string },
) {
  const shop = await prisma.shop.findUnique({
    where: { retailer_id: retailerId },
  });
  if (!shop) {
    throw new AppError("Shop not found", 404);
  }

  const url = await storage.upload({
    retailerId,
    category: "shop",
    bytes: file.buffer,
    extension: extensionForMime(file.mimetype),
    contentType: file.mimetype,
  });

  const updated = await prisma.shop.update({
    where: { retailer_id: retailerId },
    data: { logo_url: url },
  });

  // Clean up the previously-stored logo (the driver no-ops on URLs it doesn't
  // own, so a retailer-typed external URL is never touched).
  if (shop.logo_url && shop.logo_url !== url) {
    await storage.deleteByUrls([shop.logo_url]).catch(() => {});
  }
  return updated;
}
