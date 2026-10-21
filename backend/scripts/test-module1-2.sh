#!/usr/bin/env bash
# End-to-end smoke test for:
#   - Retailer profile management  (GET/PATCH /retailer/profile)       [Module 2]
#   - Admin knowledge-base CRUD    (GET/POST/PATCH /admin/knowledge-base) [Module 1]
#
# Requires the server running (npm run dev) and a reachable database.
# Creates its own throwaway admin + two retailer accounts (unique per run).
# Usage: bash scripts/test-module1-2.sh
set -e

BASE="${BASE_URL:-http://localhost:4000}"
STAMP=$(date +%s)
ADMIN_EMAIL="kb-admin-$STAMP@example.com"
ADMIN_PASSWORD="AdminPass123"
R1_EMAIL="prof-r1-$STAMP@example.com"
R2_EMAIL="prof-r2-$STAMP@example.com"
RPASS="Passw0rd123"

pass() { echo "  OK   $1"; }
fail() { echo "  FAIL $1 (expected $2, got $3)"; exit 1; }
check() { [ "$2" = "$3" ] && pass "$1" || fail "$1" "$2" "$3"; }
json_field() { node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log($1)})"; }

login_token() { # email password -> token
  curl -s -X POST "$BASE/auth/login" -H "Content-Type: application/json" \
    -d "{\"email\":\"$1\",\"password\":\"$2\"}" | json_field "v.token"
}

register_retailer() { # email city -> retailer_id
  curl -s -X POST "$BASE/auth/register/retailer" -H "Content-Type: application/json" \
    -d "{\"email\":\"$1\",\"password\":\"$RPASS\",\"full_name\":\"Prof Tester\",\"business_name\":\"Orig Store\",\"business_type\":\"Grocery\",\"operating_hours\":\"9am-9pm\",\"city\":\"$2\",\"phone_number\":\"+92-300-0000000\"}" \
    | json_field "v.user.retailer.retailer_id"
}

echo "== setup: throwaway admin + two retailers =="
npx tsx scripts/create-admin.ts --email "$ADMIN_EMAIL" --password "$ADMIN_PASSWORD" --full-name "KB Admin" > /dev/null
pass "admin created"
ADMIN_TOKEN=$(login_token "$ADMIN_EMAIL" "$ADMIN_PASSWORD")
[ -n "$ADMIN_TOKEN" ] && [ "$ADMIN_TOKEN" != "undefined" ] && pass "admin token" || fail "admin login" "token" "$ADMIN_TOKEN"

R1_ID=$(register_retailer "$R1_EMAIL" "Karachi")
R2_ID=$(register_retailer "$R2_EMAIL" "Lahore")
pass "retailer 1 registered ($R1_ID)"
pass "retailer 2 registered ($R2_ID)"

# Approve both so they can log in.
curl -s -o /dev/null -X PATCH "$BASE/admin/retailers/$R1_ID/approve" -H "Authorization: Bearer $ADMIN_TOKEN"
curl -s -o /dev/null -X PATCH "$BASE/admin/retailers/$R2_ID/approve" -H "Authorization: Bearer $ADMIN_TOKEN"
R1_TOKEN=$(login_token "$R1_EMAIL" "$RPASS")
R2_TOKEN=$(login_token "$R2_EMAIL" "$RPASS")
[ -n "$R1_TOKEN" ] && [ "$R1_TOKEN" != "undefined" ] && pass "retailer 1 token" || fail "r1 login" "token" "$R1_TOKEN"
[ -n "$R2_TOKEN" ] && [ "$R2_TOKEN" != "undefined" ] && pass "retailer 2 token" || fail "r2 login" "token" "$R2_TOKEN"

echo
echo "======================  MODULE 2: retailer profile  ======================"

echo "== GET /retailer/profile without token -> 401 =="
code=$(curl -s -o /dev/null -w "%{http_code}" "$BASE/retailer/profile")
check "GET /retailer/profile (no token)" 401 "$code"

echo "== admin token rejected on retailer route -> 403 =="
code=$(curl -s -o /dev/null -w "%{http_code}" -H "Authorization: Bearer $ADMIN_TOKEN" "$BASE/retailer/profile")
check "GET /retailer/profile (admin token)" 403 "$code"

echo "== GET own profile returns profile + user info =="
resp=$(curl -s -H "Authorization: Bearer $R1_TOKEN" "$BASE/retailer/profile")
rid=$(echo "$resp" | json_field "v.retailer.retailer_id")
bname=$(echo "$resp" | json_field "v.retailer.profile.business_name")
email=$(echo "$resp" | json_field "v.retailer.user.email")
check "returns own retailer_id" "$R1_ID" "$rid"
check "includes profile.business_name" "Orig Store" "$bname"
check "includes user.email" "$R1_EMAIL" "$email"

echo "== PATCH own profile updates fields =="
resp=$(curl -s -w "\n%{http_code}" -X PATCH "$BASE/retailer/profile" -H "Authorization: Bearer $R1_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"business_name":"Renamed Mart","city":"Multan","operating_hours":"8am-10pm"}')
code=$(echo "$resp" | tail -1); body=$(echo "$resp" | sed '$d')
check "PATCH /retailer/profile" 200 "$code"
check "business_name updated" "Renamed Mart" "$(echo "$body" | json_field "v.profile.business_name")"
check "city updated" "Multan" "$(echo "$body" | json_field "v.profile.city")"

echo "== PATCH persists (GET reflects new values) =="
check "GET shows updated business_name" "Renamed Mart" \
  "$(curl -s -H "Authorization: Bearer $R1_TOKEN" "$BASE/retailer/profile" | json_field "v.retailer.profile.business_name")"

echo "== empty PATCH body -> 400 =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X PATCH "$BASE/retailer/profile" -H "Authorization: Bearer $R1_TOKEN" \
  -H "Content-Type: application/json" -d '{}')
check "PATCH /retailer/profile (empty body)" 400 "$code"

echo "== TENANT ISOLATION: retailer 2 cannot see retailer 1's data =="
r2name=$(curl -s -H "Authorization: Bearer $R2_TOKEN" "$BASE/retailer/profile" | json_field "v.retailer.profile.business_name")
[ "$r2name" != "Renamed Mart" ] && pass "retailer 2 sees its OWN profile ($r2name), not retailer 1's" \
  || fail "tenant isolation" "not 'Renamed Mart'" "$r2name"
# And R2 editing its own profile must not touch R1's.
curl -s -o /dev/null -X PATCH "$BASE/retailer/profile" -H "Authorization: Bearer $R2_TOKEN" \
  -H "Content-Type: application/json" -d '{"business_name":"R2 Only Store"}'
check "retailer 1 profile unaffected by retailer 2 edit" "Renamed Mart" \
  "$(curl -s -H "Authorization: Bearer $R1_TOKEN" "$BASE/retailer/profile" | json_field "v.retailer.profile.business_name")"

echo
echo "===================  MODULE 1: admin knowledge base  ==================="

echo "== retailer token rejected on KB routes -> 403 =="
code=$(curl -s -o /dev/null -w "%{http_code}" -H "Authorization: Bearer $R1_TOKEN" "$BASE/admin/knowledge-base")
check "GET /admin/knowledge-base (retailer token)" 403 "$code"

echo "== GET KB (may be empty or seeded) records baseline version =="
resp=$(curl -s -H "Authorization: Bearer $ADMIN_TOKEN" "$BASE/admin/knowledge-base")
V0=$(echo "$resp" | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log(v.knowledge_base?v.knowledge_base.version:0)})")
pass "baseline KB version = $V0"

echo "== POST create entry -> 201, version bumps =="
resp=$(curl -s -w "\n%{http_code}" -X POST "$BASE/admin/knowledge-base" -H "Authorization: Bearer $ADMIN_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"trigger_pattern":"track my order","agent_response":"Sure! Please share your order ID.","agent_action":"ORDER_STATUS"}')
code=$(echo "$resp" | tail -1); body=$(echo "$resp" | sed '$d')
check "POST /admin/knowledge-base" 201 "$code"
ENTRY_ID=$(echo "$body" | json_field "v.entry.entry_id")
check "new entry is active by default" "true" "$(echo "$body" | json_field "v.entry.is_active")"
[ -n "$ENTRY_ID" ] && [ "$ENTRY_ID" != "undefined" ] && pass "entry_id returned ($ENTRY_ID)" || fail "entry_id" "id" "$ENTRY_ID"

V1=$(curl -s -H "Authorization: Bearer $ADMIN_TOKEN" "$BASE/admin/knowledge-base" | json_field "v.knowledge_base.version")
[ "$V1" -gt "$V0" ] && pass "version bumped after create ($V0 -> $V1)" || fail "version bump on create" ">$V0" "$V1"

echo "== updated_by is the acting admin =="
updater_email=$(curl -s -H "Authorization: Bearer $ADMIN_TOKEN" "$BASE/admin/knowledge-base" | json_field "v.knowledge_base.updater.email")
check "knowledge_base.updater.email" "$ADMIN_EMAIL" "$updater_email"

echo "== GET lists the new entry =="
found=$(curl -s -H "Authorization: Bearer $ADMIN_TOKEN" "$BASE/admin/knowledge-base" | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log(v.entries.some(e=>e.entry_id==='$ENTRY_ID'))})")
check "entry appears in list" "true" "$found"

echo "== PATCH update entry text -> 200, version bumps again =="
resp=$(curl -s -X PATCH "$BASE/admin/knowledge-base/$ENTRY_ID" -H "Authorization: Bearer $ADMIN_TOKEN" \
  -H "Content-Type: application/json" -d '{"agent_response":"Please send your order number and I will check."}')
check "agent_response updated" "Please send your order number and I will check." "$(echo "$resp" | json_field "v.entry.agent_response")"
V2=$(curl -s -H "Authorization: Bearer $ADMIN_TOKEN" "$BASE/admin/knowledge-base" | json_field "v.knowledge_base.version")
[ "$V2" -gt "$V1" ] && pass "version bumped after update ($V1 -> $V2)" || fail "version bump on update" ">$V1" "$V2"

echo "== PATCH toggle is_active -> false (soft disable) =="
check "is_active toggled to false" "false" \
  "$(curl -s -X PATCH "$BASE/admin/knowledge-base/$ENTRY_ID" -H "Authorization: Bearer $ADMIN_TOKEN" -H "Content-Type: application/json" -d '{"is_active":false}' | json_field "v.entry.is_active")"

echo "== PATCH unknown entry id -> 404 =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X PATCH "$BASE/admin/knowledge-base/does-not-exist" \
  -H "Authorization: Bearer $ADMIN_TOKEN" -H "Content-Type: application/json" -d '{"is_active":true}')
check "PATCH KB (unknown id)" 404 "$code"

echo "== POST missing required field -> 400 =="
code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/admin/knowledge-base" \
  -H "Authorization: Bearer $ADMIN_TOKEN" -H "Content-Type: application/json" -d '{"trigger_pattern":"hi"}')
check "POST KB (missing fields)" 400 "$code"

echo
echo "All automated checks passed."
echo "Test data left in DB: $ADMIN_EMAIL, $R1_EMAIL, $R2_EMAIL"
