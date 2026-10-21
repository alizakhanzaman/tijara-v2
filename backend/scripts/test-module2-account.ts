/**
 * Module 2 account-management smoke test — FE-3 (personal info / full_name update)
 * and FE-5 (self-service account deletion).
 *
 * Fully OFFLINE (no ai-service): seeds APPROVED retailers with REAL password
 * hashes, drives retailer.service + auth.service directly, and asserts:
 *   [A] FE-3 — updateProfile splits the write: full_name -> User, business fields
 *       -> RetailerProfile; name-only, business-only, and combined updates all work.
 *   [B] FE-5 — deactivateAccount flips User.is_active off, revokes every active
 *       session, is idempotent-guarded (409 on a second call), and a real login
 *       is BLOCKED afterwards (the existing "account deactivated" 403 path).
 *   [C] Tenant isolation — deactivating retailer A leaves retailer B untouched.
 *
 * Run from backend/:  npx tsx scripts/test-module2-account.ts
 */
async function main() {
  const { prisma } = await import("../src/lib/prisma.ts");
  const { AppError } = await import("../src/utils/AppError.ts");
  const { hashPassword } = await import("../src/lib/password.ts");
  const retailerSvc = await import("../src/modules/retailer/retailer.service.ts");
  const authSvc = await import("../src/modules/auth/auth.service.ts");

  const stamp = Date.now();
  const PASSWORD = "Secret123!";
  let failures = 0;
  const check = (name: string, cond: boolean, detail?: string) => {
    console.log(`  ${cond ? "PASS" : "FAIL"}: ${name}${!cond && detail ? ` -> ${detail}` : ""}`);
    if (!cond) failures += 1;
  };
  const expectError = async (
    fn: () => Promise<unknown>,
    status: number,
  ): Promise<boolean> => {
    try {
      await fn();
      return false;
    } catch (err) {
      return err instanceof AppError && err.statusCode === status;
    }
  };

  const userIds: string[] = [];
  const retailerIds: string[] = [];

  async function seedRetailer(tag: string) {
    const u = await prisma.user.create({
      data: {
        email: `m2-${tag}-${stamp}@tijara.test`,
        password_hash: await hashPassword(PASSWORD),
        full_name: `Original ${tag}`,
        role: "RETAILER",
        retailer: {
          create: {
            account_status: "APPROVED",
            profile: {
              create: {
                business_name: `${tag} Store`,
                business_type: "grocery",
                operating_hours: "9-9",
                city: "Karachi",
                phone_number: "03001234567",
              },
            },
          },
        },
      },
      include: { retailer: true },
    });
    userIds.push(u.user_id);
    retailerIds.push(u.retailer!.retailer_id);
    return { userId: u.user_id, retailerId: u.retailer!.retailer_id, email: u.email };
  }

  try {
    const a = await seedRetailer("a");
    const b = await seedRetailer("b");

    // [A] FE-3 — personal info + business field updates -------------------------
    // Name-only update: touches User.full_name, leaves the profile alone.
    await retailerSvc.updateProfile(a.retailerId, { full_name: "New Name A" });
    let user = await prisma.user.findUnique({ where: { user_id: a.userId } });
    let profile = await prisma.retailerProfile.findUnique({ where: { retailer_id: a.retailerId } });
    check("name-only: full_name updated on User", user?.full_name === "New Name A");
    check("name-only: business_name untouched", profile?.business_name === "a Store");

    // Business-only update: touches the profile, leaves full_name alone.
    await retailerSvc.updateProfile(a.retailerId, { business_name: "A Superstore", city: "Lahore" });
    user = await prisma.user.findUnique({ where: { user_id: a.userId } });
    profile = await prisma.retailerProfile.findUnique({ where: { retailer_id: a.retailerId } });
    check("business-only: full_name unchanged", user?.full_name === "New Name A");
    check("business-only: business_name updated", profile?.business_name === "A Superstore");
    check("business-only: city updated", profile?.city === "Lahore");

    // Combined update: both tables in one call.
    const combined = await retailerSvc.updateProfile(a.retailerId, {
      full_name: "Final Name A",
      phone_number: "03119998877",
    });
    user = await prisma.user.findUnique({ where: { user_id: a.userId } });
    profile = await prisma.retailerProfile.findUnique({ where: { retailer_id: a.retailerId } });
    check("combined: full_name updated", user?.full_name === "Final Name A");
    check("combined: phone_number updated", profile?.phone_number === "03119998877");
    // The returned payload surfaces the User's fresh name (nested include).
    check(
      "updateProfile returns fresh user name",
      (combined as { retailer?: { user?: { full_name?: string } } })?.retailer?.user?.full_name ===
        "Final Name A",
    );

    // [B] FE-5 — account deletion ----------------------------------------------
    // A real login works before deletion (proves the block is caused by deletion).
    const loginBefore = await authSvc.login({ email: a.email, password: PASSWORD });
    check("login works before deletion", Boolean(loginBefore.token));
    const sessionsBefore = await prisma.authSession.count({
      where: { user_id: a.userId, is_revoked: false },
    });
    check("has an active session before deletion", sessionsBefore >= 1);

    const result = await retailerSvc.deactivateAccount(a.retailerId);
    check("deactivateAccount returns deactivated:true", result.deactivated === true);
    user = await prisma.user.findUnique({ where: { user_id: a.userId } });
    check("User.is_active is now false", user?.is_active === false);
    const activeSessionsAfter = await prisma.authSession.count({
      where: { user_id: a.userId, is_revoked: false },
    });
    check("all active sessions revoked", activeSessionsAfter === 0);

    // PII scrub — identifying fields on the account row are anonymised, nothing else.
    profile = await prisma.retailerProfile.findUnique({ where: { retailer_id: a.retailerId } });
    check("full_name scrubbed to 'Deleted User'", user?.full_name === "Deleted User");
    check(
      "email scrubbed to a unique placeholder",
      user?.email === `deleted-${a.userId}@removed.local`,
    );
    check("original email no longer present", user?.email !== a.email);
    check("phone_number cleared on the profile", profile?.phone_number === "");
    // Scope guard: non-identifying business fields are NOT scrubbed (no cascade).
    check("business_name left intact (not scrubbed)", profile?.business_name === "A Superstore");

    // Login is still blocked afterwards (existing behavior). With the email now
    // scrubbed, the ORIGINAL email no longer resolves -> 401 (not found)…
    check(
      "login with the original email is blocked (401 — email scrubbed)",
      await expectError(() => authSvc.login({ email: a.email, password: PASSWORD }), 401),
    );
    // …and even the placeholder email is blocked by the inactive-user path (403),
    // proving is_active=false still gates login.
    check(
      "login via the placeholder email blocked by is_active (403)",
      await expectError(
        () =>
          authSvc.login({
            email: `deleted-${a.userId}@removed.local`,
            password: PASSWORD,
          }),
        403,
      ),
    );

    // Second deletion is a guarded 409, not a silent success.
    check(
      "second deactivate -> 409",
      await expectError(() => retailerSvc.deactivateAccount(a.retailerId), 409),
    );

    // [C] Tenant isolation — B is completely unaffected by A's deletion ---------
    const userB = await prisma.user.findUnique({ where: { user_id: b.userId } });
    check("retailer B still active", userB?.is_active === true);
    const loginB = await authSvc.login({ email: b.email, password: PASSWORD });
    check("retailer B can still log in", Boolean(loginB.token));
  } finally {
    await prisma.authSession.deleteMany({ where: { user_id: { in: userIds } } });
    await prisma.retailerProfile.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.retailer.deleteMany({ where: { retailer_id: { in: retailerIds } } });
    await prisma.user.deleteMany({ where: { user_id: { in: userIds } } });
    await prisma.$disconnect();
  }

  console.log(`\n${failures === 0 ? "ALL PASS" : `${failures} FAILURE(S)`}`);
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
