import { AccountStatus, UserRole } from "../../../generated/prisma/enums.ts";
import { env } from "../../config/env.ts";
import { hashToken } from "../../lib/hashToken.ts";
import { signToken } from "../../lib/jwt.ts";
import { sendPasswordResetOtp } from "../../lib/mailer.ts";
import { compareOtp, generateOtp, hashOtp } from "../../lib/otp.ts";
import { comparePassword, hashPassword } from "../../lib/password.ts";
import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";
import type {
  LoginInput,
  RegisterRetailerInput,
  ResetPasswordInput,
} from "./auth.validators.ts";

function sanitizeUser<T extends { password_hash: string }>(user: T) {
  const { password_hash: _password_hash, ...rest } = user;
  return rest;
}

export async function registerRetailer(input: RegisterRetailerInput) {
  const existing = await prisma.user.findUnique({
    where: { email: input.email },
  });
  if (existing) {
    throw new AppError("An account with this email already exists", 409);
  }

  const password_hash = await hashPassword(input.password);

  try {
    const user = await prisma.user.create({
      data: {
        email: input.email,
        password_hash,
        full_name: input.full_name,
        role: UserRole.RETAILER,
        retailer: {
          create: {
            account_status: AccountStatus.PENDING,
            profile: {
              create: {
                business_name: input.business_name,
                business_type: input.business_type,
                operating_hours: input.operating_hours,
                city: input.city,
                phone_number: input.phone_number,
              },
            },
          },
        },
      },
      include: {
        retailer: { include: { profile: true } },
      },
    });

    return sanitizeUser(user);
  } catch (err) {
    // Race-condition safety net if two requests register the same email concurrently.
    if (isUniqueConstraintError(err)) {
      throw new AppError("An account with this email already exists", 409);
    }
    throw err;
  }
}

export async function login(input: LoginInput) {
  const user = await prisma.user.findUnique({
    where: { email: input.email },
    include: { retailer: true },
  });

  if (!user) {
    throw new AppError("Invalid email or password", 401);
  }

  const passwordMatches = await comparePassword(
    input.password,
    user.password_hash,
  );
  if (!passwordMatches) {
    throw new AppError("Invalid email or password", 401);
  }

  if (!user.is_active) {
    throw new AppError(
      "This account has been deactivated. Contact support.",
      403,
    );
  }

  if (user.role === UserRole.RETAILER) {
    if (!user.retailer) {
      throw new AppError("Invalid email or password", 401);
    }
    if (user.retailer.account_status === AccountStatus.PENDING) {
      throw new AppError(
        "This account is awaiting administrator approval",
        403,
      );
    }
    if (user.retailer.account_status === AccountStatus.SUSPENDED) {
      throw new AppError("This account has been suspended", 403);
    }
    if (user.retailer.account_status === AccountStatus.REJECTED) {
      throw new AppError("This account's registration was rejected", 403);
    }
  }

  const retailerId = user.retailer?.retailer_id ?? null;

  const token = signToken({
    sub: user.user_id,
    role: user.role,
    retailer_id: retailerId,
  });

  const expiresAt = new Date(
    Date.now() + env.JWT_EXPIRES_IN_SECONDS * 1000,
  );

  await prisma.authSession.create({
    data: {
      user_id: user.user_id,
      token_hash: hashToken(token),
      expires_at: expiresAt,
    },
  });

  if (user.role === UserRole.RETAILER && user.retailer) {
    await prisma.retailer.update({
      where: { retailer_id: user.retailer.retailer_id },
      data: { last_login_at: new Date() },
    });
  }

  return {
    token,
    expires_at: expiresAt,
    user: sanitizeUser(user),
  };
}

export async function logout(userId: string, token: string) {
  const tokenHash = hashToken(token);

  const session = await prisma.authSession.findFirst({
    where: {
      user_id: userId,
      token_hash: tokenHash,
      is_revoked: false,
    },
  });

  if (!session) {
    throw new AppError("Session not found or already logged out", 401);
  }

  await prisma.authSession.update({
    where: { session_id: session.session_id },
    data: { is_revoked: true },
  });
}

/**
 * Starts the OTP-based password-reset flow.
 *
 * Rate-limiting strategy: invalidate-and-reissue. Any outstanding (unused) OTPs
 * for the user are marked used before a fresh one is generated, so only the most
 * recent code is ever valid.
 *
 * Always resolves the same way whether or not the email is registered — the
 * controller returns a generic message — so registered emails can't be
 * enumerated. Email-send failures are logged and swallowed for the same reason
 * (a 5xx only for real emails would itself be an enumeration oracle).
 */
export async function requestPasswordReset(email: string): Promise<void> {
  const user = await prisma.user.findUnique({ where: { email } });
  if (!user) {
    return;
  }

  // Invalidate any previously-issued, still-unused codes for this user.
  await prisma.otpVerification.updateMany({
    where: { user_id: user.user_id, is_used: false },
    data: { is_used: true },
  });

  const otp = generateOtp();
  const otp_hash = await hashOtp(otp);
  const expires_at = new Date(Date.now() + env.OTP_EXPIRY_MINUTES * 60_000);

  await prisma.otpVerification.create({
    data: { user_id: user.user_id, otp_hash, expires_at },
  });

  try {
    await sendPasswordResetOtp(user.email, otp);
  } catch (err) {
    console.error(`Failed to send password-reset OTP to ${user.email}:`, err);
  }
}

/**
 * Completes the reset: validates the OTP, updates the password, marks the OTP
 * used, and revokes every active session so the user must re-login everywhere.
 * All failure modes return the same generic error to avoid leaking whether the
 * email exists or the OTP was merely wrong vs. expired.
 */
export async function resetPassword(input: ResetPasswordInput): Promise<void> {
  const invalidOtp = new AppError("Invalid or expired OTP", 400);

  const user = await prisma.user.findUnique({ where: { email: input.email } });
  if (!user) {
    throw invalidOtp;
  }

  const candidates = await prisma.otpVerification.findMany({
    where: {
      user_id: user.user_id,
      is_used: false,
      expires_at: { gt: new Date() },
    },
    orderBy: { created_at: "desc" },
  });

  let matched: (typeof candidates)[number] | null = null;
  for (const candidate of candidates) {
    if (await compareOtp(input.otp, candidate.otp_hash)) {
      matched = candidate;
      break;
    }
  }
  if (!matched) {
    throw invalidOtp;
  }

  const password_hash = await hashPassword(input.new_password);

  await prisma.$transaction([
    prisma.user.update({
      where: { user_id: user.user_id },
      data: { password_hash },
    }),
    prisma.otpVerification.update({
      where: { otp_id: matched.otp_id },
      data: { is_used: true },
    }),
    prisma.authSession.updateMany({
      where: { user_id: user.user_id, is_revoked: false },
      data: { is_revoked: true },
    }),
  ]);
}

function isUniqueConstraintError(err: unknown): boolean {
  return (
    typeof err === "object" &&
    err !== null &&
    "code" in err &&
    (err as { code?: string }).code === "P2002"
  );
}
