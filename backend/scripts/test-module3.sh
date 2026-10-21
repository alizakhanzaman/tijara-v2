#!/usr/bin/env bash
# End-to-end smoke test for Module 3: Shop Profiling & Vendor Intelligence.
#   - Shop CRUD (GET/POST/PATCH /shop)
#   - Vendor CRUD + soft delete (/vendors)
#   - Vendor-product linking (/vendors/:id/products, /vendor-products/:id)
#   - Vendor evaluation config (/vendor-evaluation-config)
#   - Composite scoring (/vendors/:id/recalculate-score + auto-recalc)
#
# Requires the server running (npm run dev) and a reachable database.
# Creates its own throwaway admin + two retailers (unique per run).
# Usage: bash scripts/test-module3.sh
set -e

BASE="${BASE_URL:-http://localhost:4000}"
STAMP=$(date +%s)
ADMIN_EMAIL="m3-admin-$STAMP@example.com"
ADMIN_PASSWORD="AdminPass123"
R1_EMAIL="m3-r1-$STAMP@example.com"
R2_EMAIL="m3-r2-$STAMP@example.com"
RPASS="Passw0rd123"

pass() { echo "  OK   $1"; }
fail() { echo "  FAIL $1 (expected $2, got $3)"; exit 1; }
check() { [ "$2" = "$3" ] && pass "$1" || fail "$1" "$2" "$3"; }
json_field() { node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log($1)})"; }
numgt() { node -e "process.exit(Number(process.argv[1])>Number(process.argv[2])?0:1)" "$1" "$2"; }
numeq() { node -e "process.exit(Number(process.argv[1])===Number(process.argv[2])?0:1)" "$1" "$2"; }

login_token() { curl -s -X POST "$BASE/auth/login" -H "Content-Type: application/json" -d "{\"email\":\"$1\",\"password\":\"$2\"}" | json_field "v.token"; }
auth() { echo "Authorization: Bearer $1"; }
register_retailer() {
  curl -s -X POST "$BASE/auth/register/retailer" -H "Content-Type: application/json" \
    -d "{\"email\":\"$1\",\"password\":\"$RPASS\",\"full_name\":\"M3 Tester\",\"business_name\":\"Biz\",\"business_type\":\"Grocery\",\"operating_hours\":\"9-9\",\"city\":\"Karachi\",\"phone_number\":\"+92-300-0000000\"}" \
    | json_field "v.user.retailer.retailer_id"
}

echo "== setup =="
npx tsx scripts/create-admin.ts --email "$ADMIN_EMAIL" --password "$ADMIN_PASSWORD" --full-name "M3 Admin" > /dev/null
ADMIN_TOKEN=$(login_token "$ADMIN_EMAIL" "$ADMIN_PASSWORD")
R1_ID=$(register_retailer "$R1_EMAIL"); R2_ID=$(register_retailer "$R2_EMAIL")
curl -s -o /dev/null -X PATCH "$BASE/admin/retailers/$R1_ID/approve" -H "$(auth "$ADMIN_TOKEN")"
curl -s -o /dev/null -X PATCH "$BASE/admin/retailers/$R2_ID/approve" -H "$(auth "$ADMIN_TOKEN")"
R1=$(login_token "$R1_EMAIL" "$RPASS"); R2=$(login_token "$R2_EMAIL" "$RPASS")
[ -n "$R1" ] && [ "$R1" != "undefined" ] && pass "retailer 1 ready ($R1_ID)" || fail "r1 setup" "token" "$R1"
[ -n "$R2" ] && [ "$R2" != "undefined" ] && pass "retailer 2 ready ($R2_ID)" || fail "r2 setup" "token" "$R2"
P1=$(npx tsx scripts/create-product.ts --retailer-id "$R1_ID" --name "Rice 5kg" --sku "RICE-$STAMP" --price 1200)
P2=$(npx tsx scripts/create-product.ts --retailer-id "$R1_ID" --name "Flour 10kg" --sku "FLOUR-$STAMP" --price 900)
P_R2=$(npx tsx scripts/create-product.ts --retailer-id "$R2_ID" --name "Sugar 1kg" --sku "SUGAR-$STAMP" --price 150)
pass "seeded products P1=$P1 P2=$P2 (R2 owns P_R2)"

echo
echo "======================  SHOP PROFILING  ======================"
echo "== no token -> 401 =="
check "GET /shop (no token)" 401 "$(curl -s -o /dev/null -w "%{http_code}" "$BASE/shop")"
echo "== admin token -> 403 =="
check "GET /shop (admin token)" 403 "$(curl -s -o /dev/null -w "%{http_code}" -H "$(auth "$ADMIN_TOKEN")" "$BASE/shop")"
echo "== GET before create -> 404 =="
check "GET /shop (none yet)" 404 "$(curl -s -o /dev/null -w "%{http_code}" -H "$(auth "$R1")" "$BASE/shop")"
echo "== POST create -> 201 =="
resp=$(curl -s -w "\n%{http_code}" -X POST "$BASE/shop" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"shop_name":"Ali Kiryana","description":"Neighbourhood store","logo_url":"https://cdn.example.com/logo.png"}')
check "POST /shop" 201 "$(echo "$resp" | tail -1)"
echo "== POST twice -> 409 =="
check "POST /shop (duplicate)" 409 "$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/shop" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"shop_name":"X","description":"Y"}')"
echo "== PATCH update -> 200 =="
check "PATCH /shop shop_name" "Ali Superstore" "$(curl -s -X PATCH "$BASE/shop" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"shop_name":"Ali Superstore"}' | json_field "v.shop.shop_name")"
check "GET /shop reflects update" "Ali Superstore" "$(curl -s -H "$(auth "$R1")" "$BASE/shop" | json_field "v.shop.shop_name")"

echo
echo "======================  VENDOR CRUD  ======================"
echo "== list empty =="
check "GET /vendors (empty)" "0" "$(curl -s -H "$(auth "$R1")" "$BASE/vendors" | json_field "v.vendors.length")"
echo "== create vendor -> 201, composite_score = 0 (not fabricated) =="
resp=$(curl -s -w "\n%{http_code}" -X POST "$BASE/vendors" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"vendor_name":"Metro Wholesale","contact_email":"metro@example.com","contact_phone":"+92-300-1111111","product_categories":"grains,staples"}')
check "POST /vendors" 201 "$(echo "$resp" | tail -1)"
V1=$(echo "$resp" | sed '$d' | json_field "v.vendor.vendor_id")
numeq "$(echo "$resp" | sed '$d' | json_field "v.vendor.composite_score")" 0 && pass "new vendor composite_score = 0" || fail "composite_score at create" "0" "not 0"
V2=$(curl -s -X POST "$BASE/vendors" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"vendor_name":"City Traders","contact_email":"city@example.com","contact_phone":"+92-300-2222222","product_categories":"grains"}' | json_field "v.vendor.vendor_id")
V3=$(curl -s -X POST "$BASE/vendors" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"vendor_name":"Empty Vendor","contact_email":"empty@example.com","contact_phone":"+92-300-3333333","product_categories":"misc"}' | json_field "v.vendor.vendor_id")
pass "created vendors V1=$V1 V2=$V2 V3=$V3"
echo "== GET one -> 200 =="
check "GET /vendors/:id" "Metro Wholesale" "$(curl -s -H "$(auth "$R1")" "$BASE/vendors/$V1" | json_field "v.vendor.vendor_name")"
echo "== TENANT: R2 GET R1's vendor -> 404 (not 403) =="
check "GET /vendors/:id (other tenant)" 404 "$(curl -s -o /dev/null -w "%{http_code}" -H "$(auth "$R2")" "$BASE/vendors/$V1")"
echo "== PATCH vendor -> 200 =="
check "PATCH /vendors/:id" "+92-321-9999999" "$(curl -s -X PATCH "$BASE/vendors/$V1" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"contact_phone":"+92-321-9999999"}' | json_field "v.vendor.contact_phone")"

echo
echo "======================  VENDOR-PRODUCT LINKING  ======================"
echo "== link P1 to V1 -> 201 =="
resp=$(curl -s -w "\n%{http_code}" -X POST "$BASE/vendors/$V1/products" -H "$(auth "$R1")" -H "Content-Type: application/json" -d "{\"product_id\":\"$P1\",\"unit_price\":1000,\"quality_rating\":4.5,\"delivery_days\":3}")
check "POST /vendors/:id/products" 201 "$(echo "$resp" | tail -1)"
VP1=$(echo "$resp" | sed '$d' | json_field "v.vendor_product.vendor_product_id")
echo "== duplicate link -> 409 =="
check "POST link (duplicate)" 409 "$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/vendors/$V1/products" -H "$(auth "$R1")" -H "Content-Type: application/json" -d "{\"product_id\":\"$P1\",\"unit_price\":1,\"quality_rating\":1,\"delivery_days\":1}")"
echo "== link R2's product to R1's vendor -> 404 (not owned) =="
check "POST link (cross-tenant product)" 404 "$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/vendors/$V1/products" -H "$(auth "$R1")" -H "Content-Type: application/json" -d "{\"product_id\":\"$P_R2\",\"unit_price\":1,\"quality_rating\":1,\"delivery_days\":1}")"
echo "== link P2 to V1, and P1 to V2 =="
curl -s -o /dev/null -X POST "$BASE/vendors/$V1/products" -H "$(auth "$R1")" -H "Content-Type: application/json" -d "{\"product_id\":\"$P2\",\"unit_price\":800,\"quality_rating\":4.0,\"delivery_days\":4}"
curl -s -o /dev/null -X POST "$BASE/vendors/$V2/products" -H "$(auth "$R1")" -H "Content-Type: application/json" -d "{\"product_id\":\"$P1\",\"unit_price\":1200,\"quality_rating\":3.5,\"delivery_days\":6}"
pass "linked P2->V1 and P1->V2"
echo "== list V1 products -> 2 =="
check "GET /vendors/:id/products count" "2" "$(curl -s -H "$(auth "$R1")" "$BASE/vendors/$V1/products" | json_field "v.vendor_products.length")"
echo "== PATCH vendor-product -> 200 =="
check "PATCH /vendor-products/:id" "950" "$(curl -s -X PATCH "$BASE/vendor-products/$VP1" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"unit_price":950}' | json_field "Number(v.vendor_product.unit_price)")"
echo "== TENANT: R2 PATCH R1's link -> 404 =="
check "PATCH /vendor-products/:id (other tenant)" 404 "$(curl -s -o /dev/null -w "%{http_code}" -X PATCH "$BASE/vendor-products/$VP1" -H "$(auth "$R2")" -H "Content-Type: application/json" -d '{"unit_price":1}')"

echo
echo "======================  EVALUATION CONFIG  ======================"
echo "== GET before set -> 404 =="
check "GET /vendor-evaluation-config (none)" 404 "$(curl -s -o /dev/null -w "%{http_code}" -H "$(auth "$R1")" "$BASE/vendor-evaluation-config")"
echo "== PUT invalid (weights don't sum to 1) -> 400 =="
check "PUT config (bad sum)" 400 "$(curl -s -o /dev/null -w "%{http_code}" -X PUT "$BASE/vendor-evaluation-config" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"cost_weight":0.5,"quality_weight":0.5,"delivery_weight":0.5}')"
echo "== PUT valid -> 200 (upsert create) =="
check "PUT config (create)" 200 "$(curl -s -o /dev/null -w "%{http_code}" -X PUT "$BASE/vendor-evaluation-config" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"cost_weight":0.4,"quality_weight":0.35,"delivery_weight":0.25}')"
echo "== PUT again -> 200 (upsert update) =="
check "PUT config (update)" "0.5" "$(curl -s -X PUT "$BASE/vendor-evaluation-config" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"cost_weight":0.5,"quality_weight":0.3,"delivery_weight":0.2}' | json_field "Number(v.config.cost_weight)")"

echo
echo "======================  COMPOSITE SCORING  ======================"
echo "== auto-recalc happened on link: V1 (cheaper/better/faster) > V2 =="
S1=$(curl -s -H "$(auth "$R1")" "$BASE/vendors/$V1" | json_field "Number(v.vendor.composite_score)")
S2=$(curl -s -H "$(auth "$R1")" "$BASE/vendors/$V2" | json_field "Number(v.vendor.composite_score)")
echo "  V1 score=$S1  V2 score=$S2"
numgt "$S1" "$S2" && pass "V1 scores higher than V2" || fail "relative scoring" "V1>V2" "V1=$S1 V2=$S2"
echo "== explicit recalc endpoint -> 200 =="
resp=$(curl -s -w "\n%{http_code}" -X POST "$BASE/vendors/$V1/recalculate-score" -H "$(auth "$R1")")
check "POST /vendors/:id/recalculate-score" 200 "$(echo "$resp" | tail -1)"
echo "  recalculated V1 score = $(echo "$resp" | sed '$d' | json_field "Number(v.composite_score)")"
echo "== vendor with no products recalc -> score 0 =="
numeq "$(curl -s -X POST "$BASE/vendors/$V3/recalculate-score" -H "$(auth "$R1")" | json_field "Number(v.composite_score)")" 0 && pass "empty vendor scores 0" || fail "empty vendor score" "0" "nonzero"
echo "== TENANT: R2 recalc R1's vendor -> 404 =="
check "POST recalc (other tenant)" 404 "$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/vendors/$V1/recalculate-score" -H "$(auth "$R2")")"

echo
echo "======================  SOFT DELETE  ======================"
echo "== DELETE vendor -> 200 (deactivated) =="
check "DELETE /vendors/:id" 200 "$(curl -s -o /dev/null -w "%{http_code}" -X DELETE "$BASE/vendors/$V2" -H "$(auth "$R1")")"
echo "== deleted vendor no longer visible =="
check "GET /vendors/:id after delete" 404 "$(curl -s -o /dev/null -w "%{http_code}" -H "$(auth "$R1")" "$BASE/vendors/$V2")"
found=$(curl -s -H "$(auth "$R1")" "$BASE/vendors" | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log(v.vendors.some(x=>x.vendor_id==='$V2'))})")
check "list excludes soft-deleted vendor" "false" "$found"

echo
echo "======================  REACTIVATE  ======================"
echo "== TENANT: R2 reactivate R1's vendor -> 404 =="
check "POST /vendors/:id/reactivate (other tenant)" 404 "$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/vendors/$V2/reactivate" -H "$(auth "$R2")")"
echo "== reactivate soft-deleted vendor -> 200 =="
resp=$(curl -s -w "\n%{http_code}" -X POST "$BASE/vendors/$V2/reactivate" -H "$(auth "$R1")")
check "POST /vendors/:id/reactivate" 200 "$(echo "$resp" | tail -1)"
check "vendor is_active back to true" "true" "$(echo "$resp" | sed '$d' | json_field "v.vendor.is_active")"
echo "== reactivated vendor visible again =="
check "GET /vendors/:id after reactivate" 200 "$(curl -s -o /dev/null -w "%{http_code}" -H "$(auth "$R1")" "$BASE/vendors/$V2")"
found=$(curl -s -H "$(auth "$R1")" "$BASE/vendors" | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log(v.vendors.some(x=>x.vendor_id==='$V2'))})")
check "list includes reactivated vendor" "true" "$found"

echo
echo "======================  RECALCULATE-ALL  ======================"
echo "== no token -> 401 =="
check "POST /vendors/recalculate-all (no token)" 401 "$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/vendors/recalculate-all")"
echo "== admin token -> 403 =="
check "POST /vendors/recalculate-all (admin)" 403 "$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/vendors/recalculate-all" -H "$(auth "$ADMIN_TOKEN")")"
echo "== recalc all active vendors (V1,V2,V3) -> 200 with summary =="
resp=$(curl -s -w "\n%{http_code}" -X POST "$BASE/vendors/recalculate-all" -H "$(auth "$R1")")
code=$(echo "$resp" | tail -1); body=$(echo "$resp" | sed '$d')
check "POST /vendors/recalculate-all" 200 "$code"
check "recalculated count = 3" "3" "$(echo "$body" | json_field "v.recalculated")"
check "changes array length = 3" "3" "$(echo "$body" | json_field "v.changes.length")"
hasfields=$(echo "$body" | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log(v.changes.every(c=>c.vendor_id&&'old_score'in c&&'new_score'in c))})")
check "each change has vendor_id/old_score/new_score" "true" "$hasfields"
find_new() { echo "$body" | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);const c=v.changes.find(x=>x.vendor_id==='$1');console.log(c?c.new_score:'missing')})"; }
V1n=$(find_new "$V1"); V2n=$(find_new "$V2"); V3n=$(find_new "$V3")
echo "  new scores: V1=$V1n V2=$V2n V3(no products)=$V3n"
numgt "$V1n" "$V2n" && pass "pool consistent: V1 > V2 across full recalc" || fail "recalc-all ranking" "V1>V2" "V1=$V1n V2=$V2n"
numeq "$V3n" 0 && pass "empty vendor V3 scored 0" || fail "V3 score" "0" "$V3n"
echo "== TENANT: R2 recalc-all only touches R2's vendors (none) -> 0 changes =="
check "recalculated count for R2 = 0" "0" "$(curl -s -X POST "$BASE/vendors/recalculate-all" -H "$(auth "$R2")" | json_field "v.recalculated")"

echo
echo "All automated checks passed."
echo "Test data left in DB: $ADMIN_EMAIL, $R1_EMAIL, $R2_EMAIL"
