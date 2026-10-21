import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";
import type { CreateVendorInput, UpdateVendorInput } from "./vendor.validators.ts";

/**
 * Fetches a vendor that belongs to the retailer. Returns 404 (never 403) when the
 * vendor doesn't exist OR belongs to another retailer, so we never confirm the
 * existence of another tenant's data. Soft-deleted (is_active=false) vendors are
 * treated as not found from the retailer's active view.
 */
export async function getOwnedVendorOr404(retailerId: string, vendorId: string) {
  const vendor = await prisma.vendor.findFirst({
    where: { vendor_id: vendorId, retailer_id: retailerId, is_active: true },
  });
  if (!vendor) {
    throw new AppError("Vendor not found", 404);
  }
  return vendor;
}

export async function listVendors(retailerId: string) {
  return prisma.vendor.findMany({
    where: { retailer_id: retailerId, is_active: true },
    orderBy: { created_at: "desc" },
  });
}

export async function getVendor(retailerId: string, vendorId: string) {
  return getOwnedVendorOr404(retailerId, vendorId);
}

export async function createVendor(retailerId: string, input: CreateVendorInput) {
  return prisma.vendor.create({
    data: {
      retailer_id: retailerId,
      vendor_name: input.vendor_name,
      contact_email: input.contact_email,
      contact_phone: input.contact_phone,
      product_categories: input.product_categories,
      // Not fabricated — starts at 0 until POST /vendors/:id/recalculate-score
      // (or a vendor-product write) computes it. The column is non-nullable.
      composite_score: 0,
    },
  });
}

export async function updateVendor(
  retailerId: string,
  vendorId: string,
  input: UpdateVendorInput,
) {
  await getOwnedVendorOr404(retailerId, vendorId);
  return prisma.vendor.update({
    where: { vendor_id: vendorId },
    data: input,
  });
}

/**
 * Soft-deletes (deactivates) a vendor. Hard deletion is intentionally avoided:
 * a vendor is FK-referenced by VendorProduct, VendorRecommendation,
 * VendorAnalytics and RestockingRecommendation, so deleting the row would orphan
 * or destroy history. Deactivation hides it from the retailer's list while
 * preserving those references (CLAUDE.md soft-delete convention).
 */
export async function deactivateVendor(retailerId: string, vendorId: string) {
  await getOwnedVendorOr404(retailerId, vendorId);
  return prisma.vendor.update({
    where: { vendor_id: vendorId },
    data: { is_active: false },
  });
}

/**
 * Reactivates a soft-deleted vendor. Unlike the other operations this must find
 * inactive vendors too, so it scopes by (vendor_id, retailer_id) directly rather
 * than via getOwnedVendorOr404 (which is active-only). 404 for another tenant's
 * vendor, same as everywhere else. Idempotent if already active.
 */
export async function reactivateVendor(retailerId: string, vendorId: string) {
  const vendor = await prisma.vendor.findFirst({
    where: { vendor_id: vendorId, retailer_id: retailerId },
  });
  if (!vendor) {
    throw new AppError("Vendor not found", 404);
  }
  return prisma.vendor.update({
    where: { vendor_id: vendorId },
    data: { is_active: true },
  });
}
