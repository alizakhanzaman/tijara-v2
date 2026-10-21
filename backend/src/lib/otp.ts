import crypto from "node:crypto";
import bcrypt from "bcryptjs";

const BCRYPT_ROUNDS = 12;
const OTP_DIGITS = 6;

/** Generates a cryptographically-random 6-digit numeric OTP (zero-padded). */
export function generateOtp(): string {
  const max = 10 ** OTP_DIGITS;
  return crypto.randomInt(0, max).toString().padStart(OTP_DIGITS, "0");
}

export function hashOtp(otp: string): Promise<string> {
  return bcrypt.hash(otp, BCRYPT_ROUNDS);
}

export function compareOtp(otp: string, hash: string): Promise<boolean> {
  return bcrypt.compare(otp, hash);
}
