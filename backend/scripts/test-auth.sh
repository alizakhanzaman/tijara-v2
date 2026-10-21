#!/usr/bin/env bash
# Quick end-to-end smoke test for the auth endpoints.
# Requires the server running (npm run dev) and a reachable database.
# Usage: bash scripts/test-auth.sh

set -e
BASE="${BASE_URL:-http://localhost:4000}"
EMAIL="test-$(date +%s)@example.com"
PASSWORD="Passw0rd123"

pass() { echo "  OK   $1"; }
fail() { echo "  FAIL $1 (expected $2, got $3)"; exit 1; }
check() { [ "$2" = "$3" ] && pass "$1" || fail "$1" "$2" "$3"; }

echo "== health check =="
code=$(curl -s -o /dev/null -w "%{http_code}" "$BASE/health")
check "GET /health" 200 "$code"

echo "== register retailer =="
resp=$(curl -s -w "\n%{http_code}" -X POST "$BASE/auth/register/retailer" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\",\"full_name\":\"Test Retailer\",\"business_name\":\"Test Store\",\"business_type\":\"Grocery\",\"operating_hours\":\"9am-9pm\",\"city\":\"Islamabad\",\"phone_number\":\"+92-300-0000000\"}")
code=$(echo "$resp" | tail -1)
body=$(echo "$resp" | sed '$d')
check "POST /auth/register/retailer (new email)" 201 "$code"
echo "  -> $body"

echo "== duplicate registration is rejected =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/register/retailer" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\",\"full_name\":\"X\",\"business_name\":\"X\",\"business_type\":\"X\",\"operating_hours\":\"X\",\"city\":\"X\",\"phone_number\":\"X\"}")
check "POST /auth/register/retailer (duplicate email)" 409 "$code"

echo "== invalid email is rejected =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/register/retailer" \
  -H "Content-Type: application/json" \
  -d '{"email":"not-an-email","password":"Passw0rd123","full_name":"X","business_name":"X","business_type":"X","operating_hours":"X","city":"X","phone_number":"X"}')
check "POST /auth/register/retailer (bad email)" 400 "$code"

echo "== weak password is rejected =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/register/retailer" \
  -H "Content-Type: application/json" \
  -d '{"email":"someoneelse@example.com","password":"weak","full_name":"X","business_name":"X","business_type":"X","operating_hours":"X","city":"X","phone_number":"X"}')
check "POST /auth/register/retailer (weak password)" 400 "$code"

echo "== missing full_name is rejected =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/register/retailer" \
  -H "Content-Type: application/json" \
  -d '{"email":"someoneelse2@example.com","password":"Passw0rd123","business_name":"X","business_type":"X","operating_hours":"X","city":"X","phone_number":"X"}')
check "POST /auth/register/retailer (missing full_name)" 400 "$code"

echo "== login before approval is blocked (PENDING) =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/login" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\"}")
check "POST /auth/login (PENDING account)" 403 "$code"

echo "== login with wrong password =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/login" \
  -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"WrongPassword1\"}")
check "POST /auth/login (wrong password)" 401 "$code"

echo
echo "NOTE: the newly registered retailer is stuck in PENDING status."
echo "There is no approval endpoint yet (out of scope for this task),"
echo "so a successful login (200) and logout (200) cannot be smoke-tested"
echo "without manually approving the account in the database first, e.g.:"
echo
echo "  UPDATE retailers r JOIN users u ON u.user_id = r.user_id"
echo "  SET r.account_status = 'APPROVED' WHERE u.email = '$EMAIL';"
echo
echo "All automated checks passed."
