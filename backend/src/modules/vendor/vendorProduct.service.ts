import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";
import { recalculateVendorScore } from "./scoring.service.ts";
import { getOwnedVendorOr404 } from "./vendor.service.ts";
import type {
  CreateVendorProductInput,
  UpdateVendorProductInput,
} from "./vendorProduct.validators.ts";

const productSummarySelect = {
  product_id: true,
  product_name: true,
  sku: true,
  category: true,
  price: true,
} as const;

/**
 * Links a product to a vendor. Both the vendor and the product must belong to the
 * authenticated retailer. Duplicate (vendor, product) links are rejected with 409
 * — the schema doesn't enforce uniqueness, but one offer per vendor-product pair
 * is the sensible domain rule (flagged as a judgment call).
 */
export async function linkProduct(
  retailerId: string,
  vendorId: string,
  input: CreateVendorProductInput,
) {
  await getOwnedVendorOr404(retailerId, vendorId);

  const product = await prisma.product.findFirst({
    where: { product_id: input.product_id, retailer_id: retailerId },
  });
  if (!product) {
    // 404 (not 400) so we don't confirm existence of another tenant's product.
    throw new AppError("Product not found", 404);
  }

  const duplicate = await prisma.vendorProduct.findFirst({
    where: { vendor_id: vendorId, product_id: input.product_id },
  });
  if (duplicate) {
    throw new AppError("This product is already linked to this vendor", 409);
  }

  const vendorProduct = await prisma.vendorProduct.create({
    data: {
      vendor_id: vendorId,
      product_id: input.product_id,
      unit_price: input.unit_price,
      quality_rating: input.quality_rating,
      delivery_days: input.delivery_days,
    },
  });

  // Keep the vendor's composite score fresh as its offer data changes.
  await recalculateVendorScore(retailerId, vendorId);

  return vendorProduct;
}

export async function listVendorProducts(retailerId: string, vendorId: string) {
  await getOwnedVendorOr404(retailerId, vendorId);
  return prisma.vendorProduct.findMany({
    where: { vendor_id: vendorId },
    include: { product: { select: productSummarySelect } },
    orderBy: { last_updated: "desc" },
  });
}

/**
 * Updates pricing/rating/delivery for an existing link. Scoped by walking the
 * link -> vendor -> retailer_id, so a retailer can only touch its own links.
 */
export async function updateVendorProduct(
  retailerId: string,
  vendorProductId: string,
  input: UpdateVendorProductInput,
) {
  const existing = await prisma.vendorProduct.findUnique({
    where: { vendor_product_id: vendorProductId },
    include: { vendor: true },
  });

  if (
    !existing ||
    existing.vendor.retailer_id !== retailerId ||
    !existing.vendor.is_active
  ) {
    throw new AppError("Vendor product not found", 404);
  }

  const updated = await prisma.vendorProduct.update({
    where: { vendor_product_id: vendorProductId },
    data: input,
  });

  await recalculateVendorScore(retailerId, existing.vendor_id);

  return updated;
}
