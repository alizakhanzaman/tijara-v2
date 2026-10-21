/**
 * One-off CLI tool to create an Admin user directly in the database.
 * There is no self-registration endpoint for admins by design (Module 1 of
 * the SRS: admin accounts are platform-level and not publicly creatable).
 *
 * Usage:
 *   npx tsx scripts/create-admin.ts --email admin@tijara.com --password "StrongPass1" --full-name "Aliza Zaman"
 */
import { z } from "zod";
import { UserRole } from "../generated/prisma/enums.ts";
import { hashPassword } from "../src/lib/password.ts";
import { prisma } from "../src/lib/prisma.ts";
import { passwordSchema } from "../src/modules/auth/auth.validators.ts";

function parseArgs(argv: string[]): Record<string, string> {
  const out: Record<string, string> = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg?.startsWith("--")) {
      const key = arg.slice(2);
      const value = argv[i + 1];
      if (value === undefined || value.startsWith("--")) {
        throw new Error(`Missing value for --${key}`);
      }
      out[key] = value;
      i++;
    }
  }
  return out;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));

  if (!args.email || !args.password || !args["full-name"]) {
    console.error(
      'Usage: npx tsx scripts/create-admin.ts --email <email> --password <password> --full-name "<name>"',
    );
    process.exit(1);
  }

  const emailResult = z.email().safeParse(args.email);
  if (!emailResult.success) {
    console.error("Invalid email address");
    process.exit(1);
  }

  const passwordResult = passwordSchema.safeParse(args.password);
  if (!passwordResult.success) {
    console.error(
      "Invalid password:",
      passwordResult.error.issues.map((i) => i.message).join(", "),
    );
    process.exit(1);
  }

  const email = emailResult.data;
  const fullName = args["full-name"];

  const existing = await prisma.user.findUnique({ where: { email } });
  if (existing) {
    console.error(
      `A user with email ${email} already exists (role: ${existing.role}).`,
    );
    process.exit(1);
  }

  const password_hash = await hashPassword(passwordResult.data);

  const user = await prisma.user.create({
    data: {
      email,
      password_hash,
      full_name: fullName,
      role: UserRole.ADMIN,
      admin: { create: {} },
    },
    include: { admin: true },
  });

  console.log("Admin user created:");
  console.log(`  user_id:   ${user.user_id}`);
  console.log(`  admin_id:  ${user.admin?.admin_id}`);
  console.log(`  email:     ${user.email}`);
  console.log(`  full_name: ${user.full_name}`);
  console.log();
  console.log("Log in with:");
  console.log(
    `  curl -X POST http://localhost:4000/auth/login -H "Content-Type: application/json" -d '{"email":"${email}","password":"<the password you passed>"}'`,
  );

  process.exit(0);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
