import { prisma } from "../../lib/prisma.ts";
import { storage } from "../../lib/storage/index.ts";
import { extensionForMime } from "../../middleware/upload.ts";
import { AppError } from "../../utils/AppError.ts";
import type {
  UpdateAgentSettingsInput,
  UpdateBrandingInput,
  UpdateProfileInput,
} from "./retailer.validators.ts";

const agentSettingsSelect = {
  session_expiry_minutes: true,
  cancellation_window_hours: true,
} as const;

const brandingSelect = {
  brand_accent_color: true,
  brand_logo_url: true,
} as const;

const userSummarySelect = {
  user_id: true,
  email: true,
  full_name: true,
  is_active: true,
  created_at: true,
} as const;

/** Returns the retailer's own record with profile + linked User info. */
export async function getProfile(retailerId: string) {
  const retailer = await prisma.retailer.findUnique({
    where: { retailer_id: retailerId },
    include: {
      profile: true,
      user: { select: userSummarySelect },
    },
  });

  if (!retailer) {
    throw new AppError("Retailer not found", 404);
  }

  return retailer;
}

/**
 * Updates the retailer's own profile. Scoped by retailer_id — the where clause
 * is the authenticated retailer's id, so a retailer can never touch another's row.
 *
 * The retailer's personal name (FE-3) lives on the linked User (`full_name`), the
 * business fields on RetailerProfile, so we split the write across both tables in
 * one transaction. `full_name` is optional and independent — a retailer can update
 * just their name, just business fields, or both in a single call.
 */
export async function updateProfile(
  retailerId: string,
  input: UpdateProfileInput,
) {
  const retailer = await prisma.retailer.findUnique({
    where: { retailer_id: retailerId },
    select: { user_id: true, profile: { select: { profile_id: true } } },
  });

  if (!retailer || !retailer.profile) {
    throw new AppError("Retailer profile not found", 404);
  }

  const { full_name, ...profileFields } = input;

  await prisma.$transaction(async (tx) => {
    if (full_name !== undefined) {
      await tx.user.update({
        where: { user_id: retailer.user_id },
        data: { full_name },
      });
    }
    // Zod's refine guarantees at least one field overall; only write the profile
    // when at least one of ITS columns was supplied (a name-only update skips it).
    if (Object.keys(profileFields).length > 0) {
      await tx.retailerProfile.update({
        where: { retailer_id: retailerId },
        data: profileFields,
      });
    }
  });

  // Return the fresh profile + the User's name/email so the client sees both.
  return prisma.retailerProfile.findUnique({
    where: { retailer_id: retailerId },
    include: { retailer: { select: { user: { select: userSummarySelect } } } },
  });
}

/**
 * Agent timing settings (Module 5) — the retailer's configurable session/draft
 * expiry + post-order cancellation window. Scoped by retailer_id.
 */
export async function getAgentSettings(retailerId: string) {
  const retailer = await prisma.retailer.findUnique({
    where: { retailer_id: retailerId },
    select: agentSettingsSelect,
  });
  if (!retailer) {
    throw new AppError("Retailer not found", 404);
  }
  return retailer;
}

/** Update the retailer's agent timing settings (bounds enforced by the validator). */
export async function updateAgentSettings(
  retailerId: string,
  input: UpdateAgentSettingsInput,
) {
  const retailer = await prisma.retailer.findUnique({
    where: { retailer_id: retailerId },
    select: { retailer_id: true },
  });
  if (!retailer) {
    throw new AppError("Retailer not found", 404);
  }
  return prisma.retailer.update({
    where: { retailer_id: retailerId },
    data: input,
    select: agentSettingsSelect,
  });
}

/**
 * Retailer branding (Module 7) — the accent colour + logo auto-applied to
 * generated marketing images. Scoped by retailer_id.
 */
export async function getBranding(retailerId: string) {
  const retailer = await prisma.retailer.findUnique({
    where: { retailer_id: retailerId },
    select: brandingSelect,
  });
  if (!retailer) {
    throw new AppError("Retailer not found", 404);
  }
  return retailer;
}

/** Set or clear the retailer's brand accent colour (hex validated upstream). */
export async function updateBranding(
  retailerId: string,
  input: UpdateBrandingInput,
) {
  const retailer = await prisma.retailer.findUnique({
    where: { retailer_id: retailerId },
    select: { retailer_id: true },
  });
  if (!retailer) {
    throw new AppError("Retailer not found", 404);
  }
  return prisma.retailer.update({
    where: { retailer_id: retailerId },
    data: { brand_accent_color: input.brand_accent_color },
    select: brandingSelect,
  });
}

/**
 * Set the brand logo from an uploaded image (multipart), reusing the SAME shared
 * storage path as product photos / the shop logo: store the bytes via the storage
 * driver (Cloudinary or local), point `Retailer.brand_logo_url` at the returned
 * URL, and clean up the previously-stored logo.
 */
export async function setBrandLogo(
  retailerId: string,
  file: { buffer: Buffer; mimetype: string },
) {
  const retailer = await prisma.retailer.findUnique({
    where: { retailer_id: retailerId },
    select: { brand_logo_url: true },
  });
  if (!retailer) {
    throw new AppError("Retailer not found", 404);
  }

  const url = await storage.upload({
    retailerId,
    category: "brand",
    bytes: file.buffer,
    extension: extensionForMime(file.mimetype),
    contentType: file.mimetype,
  });

  const updated = await prisma.retailer.update({
    where: { retailer_id: retailerId },
    data: { brand_logo_url: url },
    select: brandingSelect,
  });

  if (retailer.brand_logo_url && retailer.brand_logo_url !== url) {
    await storage.deleteByUrls([retailer.brand_logo_url]).catch(() => {});
  }
  return updated;
}

/** Remove the brand logo (clear the field + delete the stored file). Idempotent. */
export async function removeBrandLogo(retailerId: string) {
  const retailer = await prisma.retailer.findUnique({
    where: { retailer_id: retailerId },
    select: { brand_logo_url: true },
  });
  if (!retailer) {
    throw new AppError("Retailer not found", 404);
  }
  if (retailer.brand_logo_url) {
    await storage.deleteByUrls([retailer.brand_logo_url]).catch(() => {});
  }
  return prisma.retailer.update({
    where: { retailer_id: retailerId },
    data: { brand_logo_url: null },
    select: brandingSelect,
  });
}

/**
 * FE-5 — retailer self-service account deletion, implemented as a SOFT delete.
 *
 * Why soft, not hard: a Retailer is the tenant root that products, vendors,
 * orders, order items, draft orders, customers, conversations, message events,
 * analytics, forecasts, etc. all FK back to. Hard-deleting the row would force a
 * destructive cascade across that whole graph, erasing order/conversation history
 * that other records (and any audit/analytics) reference — the exact thing the
 * project's soft-delete convention exists to prevent (products/vendors/bundles
 * deactivate rather than hard-delete "to preserve historical order/stock
 * references"). Instead we flip the linked User's existing `is_active` flag off,
 * which the login flow already treats as "account deactivated" (blocks sign-in
 * platform-wide), and revoke every active session so the retailer is signed out
 * everywhere immediately. Reversible by an admin (set is_active=true) if it was a
 * mistake.
 *
 * PII scrub (GDPR-style erasure of identifying fields, WITHOUT cascading): in the
 * same transaction we anonymise ONLY the identifying fields on the account row —
 * User.full_name -> "Deleted User", User.email -> a unique placeholder
 * `deleted-<user_id>@removed.local` (keeps the @unique constraint safe), and the
 * RetailerProfile.phone_number is cleared. Nothing else is touched: the FK
 * skeleton (retailer_id) and ALL other tables (orders, products, conversations,
 * analytics, …) are left exactly as-is so history/referential integrity stay
 * intact. is_active stays false, so the account remains blocked from login.
 */
export async function deactivateAccount(retailerId: string) {
  const retailer = await prisma.retailer.findUnique({
    where: { retailer_id: retailerId },
    select: { user_id: true, user: { select: { is_active: true } } },
  });
  if (!retailer) {
    throw new AppError("Retailer not found", 404);
  }
  if (!retailer.user.is_active) {
    // Idempotent: already deactivated. 409 rather than a silent success so the
    // client can tell the difference (mirrors the enforced-transition 409s).
    throw new AppError("This account is already deactivated", 409);
  }

  await prisma.$transaction([
    prisma.user.update({
      where: { user_id: retailer.user_id },
      data: {
        is_active: false,
        // Scrub PII on the account row itself (nothing cascades).
        full_name: "Deleted User",
        // Unique placeholder so the @unique email constraint is never violated;
        // user_id is unique, so this can never collide across deleted accounts.
        email: `deleted-${retailer.user_id}@removed.local`,
      },
    }),
    prisma.authSession.updateMany({
      where: { user_id: retailer.user_id, is_revoked: false },
      data: { is_revoked: true },
    }),
    // Clear the phone number on the profile if one exists (updateMany → no-op when
    // the retailer never created a profile; phone_number is non-nullable, so we
    // clear it to an empty string rather than null).
    prisma.retailerProfile.updateMany({
      where: { retailer_id: retailerId },
      data: { phone_number: "" },
    }),
  ]);

  return { deactivated: true as const };
}
