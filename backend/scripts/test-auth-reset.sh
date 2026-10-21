#!/usr/bin/env bash
# End-to-end smoke test for the OTP password-reset endpoints.
#
# Sends a REAL email via SendGrid, so it targets an inbox you control and reads
# the received 6-digit code back interactively — nothing is mocked.
#
# Requires:
#   - the server running (npm run dev) with valid SENDGRID_API_KEY / SENDGRID_FROM_EMAIL
#   - a reachable database
#   - access to the RESET_EMAIL inbox to read the code
#
# Usage:
#   bash scripts/test-auth-reset.sh
#   RESET_EMAIL=you@example.com bash scripts/test-auth-reset.sh
set -e

BASE="${BASE_URL:-http://localhost:4000}"
# Defaults to the project's own address (SENDGRID_FROM_EMAIL) — a real inbox you own.
EMAIL="${RESET_EMAIL:-tijara.fyp@gmail.com}"
OLD_PASSWORD="Passw0rd123"
NEW_PASSWORD="Fresh0rdPass9"
WRONG_PASSWORD="TotallyWrong1"

pass() { echo "  OK   $1"; }
fail() { echo "  FAIL $1 (expected $2, got $3)"; exit 1; }
check() { [ "$2" = "$3" ] && pass "$1" || fail "$1" "$2" "$3"; }

echo "== health check =="
code=$(curl -s -o /dev/null -w "%{http_code}" "$BASE/health")
check "GET /health" 200 "$code"

echo "== ensure a test account exists for $EMAIL =="
# 201 (created) or 409 (already registered) are both fine here.
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/register/retailer" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$OLD_PASSWORD\",\"full_name\":\"Reset Tester\",\"business_name\":\"Reset Store\",\"business_type\":\"Grocery\",\"operating_hours\":\"9am-9pm\",\"city\":\"Lahore\",\"phone_number\":\"+92-300-1111111\"}")
[ "$code" = "201" ] || [ "$code" = "409" ] || fail "register/ensure account" "201 or 409" "$code"
pass "account exists ($code)"

echo "== invalid email is rejected =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/forgot-password" \
  -H "Content-Type: application/json" -d '{"email":"not-an-email"}')
check "POST /auth/forgot-password (bad email)" 400 "$code"

echo "== unknown email still returns generic success (no enumeration) =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/forgot-password" \
  -H "Content-Type: application/json" -d '{"email":"definitely-not-registered-9999@example.com"}')
check "POST /auth/forgot-password (unknown email)" 200 "$code"

echo "== request OTP for real account (sends a real email) =="
resp=$(curl -s -w "\n%{http_code}" -X POST "$BASE/auth/forgot-password" \
  -H "Content-Type: application/json" -d "{\"email\":\"$EMAIL\"}")
code=$(echo "$resp" | tail -1)
body=$(echo "$resp" | sed '$d')
check "POST /auth/forgot-password (real email)" 200 "$code"
echo "  -> $body"

echo
echo ">> A 6-digit code was just emailed to: $EMAIL"
printf ">> Enter the OTP you received: "
read -r OTP

echo "== reset with wrong OTP is rejected =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/reset-password" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"otp\":\"000000\",\"new_password\":\"$NEW_PASSWORD\"}")
check "POST /auth/reset-password (wrong OTP)" 400 "$code"

echo "== reset with correct OTP succeeds =="
resp=$(curl -s -w "\n%{http_code}" -X POST "$BASE/auth/reset-password" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"otp\":\"$OTP\",\"new_password\":\"$NEW_PASSWORD\"}")
code=$(echo "$resp" | tail -1)
body=$(echo "$resp" | sed '$d')
check "POST /auth/reset-password (valid OTP)" 200 "$code"
echo "  -> $body"

echo "== reusing the same OTP is rejected (is_used = true) =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/reset-password" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"otp\":\"$OTP\",\"new_password\":\"$NEW_PASSWORD\"}")
check "POST /auth/reset-password (reused OTP)" 400 "$code"

echo "== password actually changed =="
# Login checks the password BEFORE the account-status gate, so we can tell an
# accepted password (403 PENDING) from a rejected one (401) without approving.
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/login" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$OLD_PASSWORD\"}")
check "login with OLD password is now rejected" 401 "$code"

code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/login" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$NEW_PASSWORD\"}")
check "login with NEW password is accepted (403 = PENDING gate, password OK)" 403 "$code"

echo
echo "All automated checks passed."
echo "NOTE: NEW password for $EMAIL is now: $NEW_PASSWORD"
