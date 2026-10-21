#!/usr/bin/env bash
# End-to-end smoke test for the admin-approval endpoints (Module 1, UC-08).
# Requires the server running (npm run dev) and a reachable database.
# Creates its own throwaway admin + retailer accounts (unique per run).
# Usage: bash scripts/test-admin.sh

set -e
BASE="${BASE_URL:-http://localhost:4000}"
STAMP=$(date +%s)
ADMIN_EMAIL="admin-test-$STAMP@example.com"
ADMIN_PASSWORD="AdminPass123"
RETAILER_EMAIL="retailer-test-$STAMP@example.com"
RETAILER_PASSWORD="Passw0rd123"

pass() { echo "  OK   $1"; }
fail() { echo "  FAIL $1 (expected $2, got $3)"; exit 1; }
check() { [ "$2" = "$3" ] && pass "$1" || fail "$1" "$2" "$3"; }

json_field() { node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log($1)})"; }

echo "== create throwaway admin =="
npx tsx scripts/create-admin.ts --email "$ADMIN_EMAIL" --password "$ADMIN_PASSWORD" --full-name "Test Admin" > /dev/null
pass "admin created ($ADMIN_EMAIL)"

echo "== admin logs in =="
resp=$(curl -s -X POST "$BASE/auth/login" -H "Content-Type: application/json" \
  -d "{\"email\":\"$ADMIN_EMAIL\",\"password\":\"$ADMIN_PASSWORD\"}")
ADMIN_TOKEN=$(echo "$resp" | json_field "v.token")
[ "$ADMIN_TOKEN" != "undefined" ] && [ -n "$ADMIN_TOKEN" ] && pass "admin login returned a token" || fail "admin login" "token" "$resp"

echo "== GET /admin/retailers with no token -> 401 =="
code=$(curl -s -o /dev/null -w "%{http_code}" "$BASE/admin/retailers")
check "GET /admin/retailers (no token)" 401 "$code"

echo "== register a retailer (PENDING) =="
resp=$(curl -s -X POST "$BASE/auth/register/retailer" -H "Content-Type: application/json" \
  -d "{\"email\":\"$RETAILER_EMAIL\",\"password\":\"$RETAILER_PASSWORD\",\"full_name\":\"Test Retailer\",\"business_name\":\"Admin Test Store\",\"business_type\":\"Grocery\",\"operating_hours\":\"9am-9pm\",\"city\":\"Karachi\",\"phone_number\":\"+92-300-1111111\"}")
RETAILER_ID=$(echo "$resp" | json_field "v.user.retailer.retailer_id")
[ -n "$RETAILER_ID" ] && [ "$RETAILER_ID" != "undefined" ] && pass "retailer registered ($RETAILER_ID)" || fail "register retailer" "retailer_id" "$resp"

echo "== GET /admin/retailers?account_status=PENDING (admin) -> includes our retailer =="
resp=$(curl -s -H "Authorization: Bearer $ADMIN_TOKEN" "$BASE/admin/retailers?account_status=PENDING")
found=$(echo "$resp" | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log(v.retailers.some(r=>r.retailer_id==='$RETAILER_ID'))})")
[ "$found" = "true" ] && pass "PENDING list includes new retailer" || fail "list PENDING" "true" "$found"

echo "== PATCH approve (admin) -> 200, APPROVED =="
resp=$(curl -s -w "\n%{http_code}" -X PATCH "$BASE/admin/retailers/$RETAILER_ID/approve" \
  -H "Authorization: Bearer $ADMIN_TOKEN")
code=$(echo "$resp" | tail -1)
body=$(echo "$resp" | sed '$d')
check "PATCH /admin/retailers/:id/approve" 200 "$code"
status=$(echo "$body" | json_field "v.retailer.account_status")
check "account_status after approve" "APPROVED" "$status"
approved_at=$(echo "$body" | json_field "v.retailer.approved_at")
[ "$approved_at" != "null" ] && [ -n "$approved_at" ] && pass "approved_at is set" || fail "approved_at" "a timestamp" "$approved_at"

echo "== re-approving an already-APPROVED retailer -> 409 =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X PATCH "$BASE/admin/retailers/$RETAILER_ID/approve" \
  -H "Authorization: Bearer $ADMIN_TOKEN")
check "PATCH approve (already approved)" 409 "$code"

echo "== approved retailer can now log in =="
resp=$(curl -s -X POST "$BASE/auth/login" -H "Content-Type: application/json" \
  -d "{\"email\":\"$RETAILER_EMAIL\",\"password\":\"$RETAILER_PASSWORD\"}")
RETAILER_TOKEN=$(echo "$resp" | json_field "v.token")
[ "$RETAILER_TOKEN" != "undefined" ] && [ -n "$RETAILER_TOKEN" ] && pass "retailer login returned a token" || fail "retailer login" "token" "$resp"

echo "== non-admin (retailer) token is rejected on admin routes -> 403 =="
code=$(curl -s -o /dev/null -w "%{http_code}" -H "Authorization: Bearer $RETAILER_TOKEN" "$BASE/admin/retailers")
check "GET /admin/retailers (retailer token)" 403 "$code"

code=$(curl -s -o /dev/null -w "%{http_code}" -X PATCH "$BASE/admin/retailers/$RETAILER_ID/suspend" \
  -H "Authorization: Bearer $RETAILER_TOKEN")
check "PATCH /admin/retailers/:id/suspend (retailer token)" 403 "$code"

echo "== PATCH suspend (admin) -> 200, SUSPENDED =="
resp=$(curl -s -X PATCH "$BASE/admin/retailers/$RETAILER_ID/suspend" -H "Authorization: Bearer $ADMIN_TOKEN")
status=$(echo "$resp" | json_field "v.retailer.account_status")
check "account_status after suspend" "SUSPENDED" "$status"

echo "== suspending a non-APPROVED retailer -> 409 =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X PATCH "$BASE/admin/retailers/$RETAILER_ID/suspend" \
  -H "Authorization: Bearer $ADMIN_TOKEN")
check "PATCH suspend (already suspended)" 409 "$code"

echo "== register a second retailer and reject it =="
REJECT_EMAIL="reject-test-$STAMP@example.com"
resp=$(curl -s -X POST "$BASE/auth/register/retailer" -H "Content-Type: application/json" \
  -d "{\"email\":\"$REJECT_EMAIL\",\"password\":\"$RETAILER_PASSWORD\",\"full_name\":\"Reject Me\",\"business_name\":\"X\",\"business_type\":\"X\",\"operating_hours\":\"X\",\"city\":\"X\",\"phone_number\":\"X\"}")
REJECT_ID=$(echo "$resp" | json_field "v.user.retailer.retailer_id")

resp=$(curl -s -X PATCH "$BASE/admin/retailers/$REJECT_ID/reject" -H "Authorization: Bearer $ADMIN_TOKEN")
status=$(echo "$resp" | json_field "v.retailer.account_status")
check "account_status after reject" "REJECTED" "$status"

echo "== PATCH approve/reject/suspend on unknown id -> 404 =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X PATCH "$BASE/admin/retailers/does-not-exist/approve" \
  -H "Authorization: Bearer $ADMIN_TOKEN")
check "PATCH approve (unknown id)" 404 "$code"

echo
echo "All automated checks passed."
echo "Test data created this run (left in the DB): $ADMIN_EMAIL, $RETAILER_EMAIL, $REJECT_EMAIL"
