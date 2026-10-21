#!/usr/bin/env bash
# End-to-end smoke test for Module 4: AI-Powered Catalog & Inventory Control.
#   - Product CRUD + filtering/search + soft delete
#   - Stock ledger (opening balance, adjust-stock, history, atomicity)
#   - Low-stock notifications (edge-triggered de-dup) + read/unread
#
# Requires the server running (npm run dev) and a reachable database.
# Creates its own throwaway admin + two retailers (unique per run).
# Usage: bash scripts/test-module4.sh
set -e

BASE="${BASE_URL:-http://localhost:4000}"
STAMP=$(date +%s)
ADMIN_EMAIL="m4-admin-$STAMP@example.com"
ADMIN_PASSWORD="AdminPass123"
R1_EMAIL="m4-r1-$STAMP@example.com"
R2_EMAIL="m4-r2-$STAMP@example.com"
RPASS="Passw0rd123"

pass() { echo "  OK   $1"; }
fail() { echo "  FAIL $1 (expected $2, got $3)"; exit 1; }
check() { [ "$2" = "$3" ] && pass "$1" || fail "$1" "$2" "$3"; }
json_field() { node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log($1)})"; }
auth() { echo "Authorization: Bearer $1"; }
login_token() { curl -s -X POST "$BASE/auth/login" -H "Content-Type: application/json" -d "{\"email\":\"$1\",\"password\":\"$2\"}" | json_field "v.token"; }
register_retailer() {
  curl -s -X POST "$BASE/auth/register/retailer" -H "Content-Type: application/json" \
    -d "{\"email\":\"$1\",\"password\":\"$RPASS\",\"full_name\":\"M4\",\"business_name\":\"Biz\",\"business_type\":\"Grocery\",\"operating_hours\":\"9-9\",\"city\":\"Karachi\",\"phone_number\":\"+92-300-0000000\"}" \
    | json_field "v.user.retailer.retailer_id"
}

echo "== setup =="
npx tsx scripts/create-admin.ts --email "$ADMIN_EMAIL" --password "$ADMIN_PASSWORD" --full-name "M4 Admin" > /dev/null
ADMIN_TOKEN=$(login_token "$ADMIN_EMAIL" "$ADMIN_PASSWORD")
R1_ID=$(register_retailer "$R1_EMAIL"); R2_ID=$(register_retailer "$R2_EMAIL")
curl -s -o /dev/null -X PATCH "$BASE/admin/retailers/$R1_ID/approve" -H "$(auth "$ADMIN_TOKEN")"
curl -s -o /dev/null -X PATCH "$BASE/admin/retailers/$R2_ID/approve" -H "$(auth "$ADMIN_TOKEN")"
R1=$(login_token "$R1_EMAIL" "$RPASS"); R2=$(login_token "$R2_EMAIL" "$RPASS")
[ -n "$R1" ] && [ "$R1" != "undefined" ] && pass "retailer 1 ready" || fail "r1" "token" "$R1"
[ -n "$R2" ] && [ "$R2" != "undefined" ] && pass "retailer 2 ready" || fail "r2" "token" "$R2"

echo
echo "======================  PRODUCT CRUD  ======================"
check "GET /products (empty)" "0" "$(curl -s -H "$(auth "$R1")" "$BASE/products" | json_field "v.products.length")"
echo "== create product (stock 20, threshold 5) -> 201 =="
resp=$(curl -s -w "\n%{http_code}" -X POST "$BASE/products" -H "$(auth "$R1")" -H "Content-Type: application/json" \
  -d "{\"product_name\":\"Basmati Rice 5kg\",\"category\":\"Grains\",\"description\":\"Premium rice\",\"sku\":\"RICE-$STAMP\",\"price\":1200,\"stock_quantity\":20,\"low_stock_threshold\":5}")
check "POST /products" 201 "$(echo "$resp" | tail -1)"
P1=$(echo "$resp" | sed '$d' | json_field "v.product.product_id")
echo "== duplicate SKU -> 409 =="
check "POST /products (dup sku)" 409 "$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/products" -H "$(auth "$R1")" -H "Content-Type: application/json" -d "{\"product_name\":\"X\",\"category\":\"Y\",\"description\":\"Z\",\"sku\":\"RICE-$STAMP\",\"price\":1,\"stock_quantity\":1,\"low_stock_threshold\":1}")"
echo "== missing field -> 400 =="
check "POST /products (missing)" 400 "$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/products" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"product_name":"X"}')"
echo "== second product (different category) =="
P2=$(curl -s -X POST "$BASE/products" -H "$(auth "$R1")" -H "Content-Type: application/json" \
  -d "{\"product_name\":\"Sunflower Oil 1L\",\"category\":\"Oils\",\"description\":\"Cooking oil\",\"sku\":\"OIL-$STAMP\",\"price\":600,\"stock_quantity\":8,\"low_stock_threshold\":3}" | json_field "v.product.product_id")
pass "created P1=$P1 P2=$P2"
echo "== GET one -> 200 =="
check "GET /products/:id" "Basmati Rice 5kg" "$(curl -s -H "$(auth "$R1")" "$BASE/products/$P1" | json_field "v.product.product_name")"
echo "== TENANT: R2 GET R1's product -> 404 =="
check "GET /products/:id (other tenant)" 404 "$(curl -s -o /dev/null -w "%{http_code}" -H "$(auth "$R2")" "$BASE/products/$P1")"
echo "== PATCH product -> 200 =="
check "PATCH /products/:id price" "1350" "$(curl -s -X PATCH "$BASE/products/$P1" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"price":1350}' | json_field "Number(v.product.price)")"
echo "== filter by category -> only Oils =="
check "GET /products?category=Oils" "1" "$(curl -s -H "$(auth "$R1")" "$BASE/products?category=Oils" | json_field "v.products.length")"
echo "== search by name (case-insensitive) -> finds 'rice' =="
check "GET /products?search=rice" "1" "$(curl -s -H "$(auth "$R1")" "$BASE/products?search=rice" | json_field "v.products.length")"

echo
echo "======================  STOCK LEDGER  ======================"
echo "== opening balance entry exists from creation =="
check "GET stock-history (opening)" "1" "$(curl -s -H "$(auth "$R1")" "$BASE/products/$P1/stock-history" | json_field "v.stock_history.length")"
echo "== restock +10 -> stock 30, ledger grows =="
resp=$(curl -s -X POST "$BASE/products/$P1/adjust-stock" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"change_type":"RESTOCK","quantity_changed":10}')
check "adjust-stock RESTOCK new qty" "30" "$(echo "$resp" | json_field "v.product.stock_quantity")"
check "no low-stock notification (above threshold)" "null" "$(echo "$resp" | json_field "v.low_stock_notification")"
check "stock-history now 2 (most recent first)" "RESTOCK" "$(curl -s -H "$(auth "$R1")" "$BASE/products/$P1/stock-history" | json_field "v.stock_history[0].change_type")"
echo "== oversell -> 400 (atomic: no negative stock) =="
check "adjust-stock negative guard" 400 "$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/products/$P1/adjust-stock" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"change_type":"SALE","quantity_changed":-1000}')"
check "stock unchanged after failed adjust" "30" "$(curl -s -H "$(auth "$R1")" "$BASE/products/$P1" | json_field "v.product.stock_quantity")"
echo "== TENANT: R2 adjust R1's product -> 404 =="
check "adjust-stock (other tenant)" 404 "$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/products/$P1/adjust-stock" -H "$(auth "$R2")" -H "Content-Type: application/json" -d '{"change_type":"SALE","quantity_changed":-1}')"

echo
echo "======================  LOW-STOCK NOTIFICATIONS  ======================"
echo "== SALE -26 -> stock 4 (<=5), crosses threshold -> notification fires =="
resp=$(curl -s -X POST "$BASE/products/$P1/adjust-stock" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"change_type":"SALE","quantity_changed":-26}')
check "stock now 4" "4" "$(echo "$resp" | json_field "v.product.stock_quantity")"
[ "$(echo "$resp" | json_field "v.low_stock_notification===null?'null':'obj'")" = "obj" ] && pass "low-stock notification created on crossing" || fail "crossing notification" "obj" "null"
echo "== SALE -1 -> stock 3 (already below) -> NO new notification (de-dup) =="
resp=$(curl -s -X POST "$BASE/products/$P1/adjust-stock" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"change_type":"SALE","quantity_changed":-1}')
check "no duplicate notification while already low" "null" "$(echo "$resp" | json_field "v.low_stock_notification")"
lowcount() { curl -s -H "$(auth "$R1")" "$BASE/notifications" | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log(v.notifications.filter(n=>n.product_id==='$P1'&&n.notification_type==='LOW_STOCK').length)})"; }
check "exactly 1 LOW_STOCK notification so far" "1" "$(lowcount)"
echo "== restock above threshold then drop below again -> NEW crossing fires =="
curl -s -o /dev/null -X POST "$BASE/products/$P1/adjust-stock" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"change_type":"RESTOCK","quantity_changed":10}'
curl -s -o /dev/null -X POST "$BASE/products/$P1/adjust-stock" -H "$(auth "$R1")" -H "Content-Type: application/json" -d '{"change_type":"SALE","quantity_changed":-10}'
check "2 LOW_STOCK notifications after re-crossing" "2" "$(lowcount)"

echo "== list notifications, filter, mark read =="
check "GET /notifications?is_read=false has unread" "2" "$(curl -s -H "$(auth "$R1")" "$BASE/notifications?is_read=false" | json_field "v.notifications.filter(n=>n.product_id==='$P1').length")"
NID=$(curl -s -H "$(auth "$R1")" "$BASE/notifications" | json_field "v.notifications.find(n=>n.product_id==='$P1').notification_id")
check "PATCH /notifications/:id/read" "true" "$(curl -s -X PATCH "$BASE/notifications/$NID/read" -H "$(auth "$R1")" | json_field "v.notification.is_read")"
check "GET /notifications?is_read=true includes it" "true" "$(curl -s -H "$(auth "$R1")" "$BASE/notifications?is_read=true" | json_field "v.notifications.some(n=>n.notification_id==='$NID')")"
echo "== TENANT: R2 mark R1's notification read -> 404 =="
check "PATCH read (other tenant)" 404 "$(curl -s -o /dev/null -w "%{http_code}" -X PATCH "$BASE/notifications/$NID/read" -H "$(auth "$R2")")"

echo
echo "======================  SOFT DELETE  ======================"
check "DELETE /products/:id" 200 "$(curl -s -o /dev/null -w "%{http_code}" -X DELETE "$BASE/products/$P2" -H "$(auth "$R1")")"
check "GET deleted product -> 404" 404 "$(curl -s -o /dev/null -w "%{http_code}" -H "$(auth "$R1")" "$BASE/products/$P2")"
found=$(curl -s -H "$(auth "$R1")" "$BASE/products" | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log(v.products.some(p=>p.product_id==='$P2'))})")
check "list excludes soft-deleted product" "false" "$found"

echo
echo "======================  REACTIVATE  ======================"
echo "== TENANT: R2 reactivate R1's product -> 404 =="
check "POST /products/:id/reactivate (other tenant)" 404 "$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/products/$P2/reactivate" -H "$(auth "$R2")")"
echo "== reactivate soft-deleted product -> 200 =="
resp=$(curl -s -w "\n%{http_code}" -X POST "$BASE/products/$P2/reactivate" -H "$(auth "$R1")")
check "POST /products/:id/reactivate" 200 "$(echo "$resp" | tail -1)"
check "is_active back to true" "true" "$(echo "$resp" | sed '$d' | json_field "v.product.is_active")"
echo "== reactivated product visible again =="
check "GET /products/:id after reactivate" 200 "$(curl -s -o /dev/null -w "%{http_code}" -H "$(auth "$R1")" "$BASE/products/$P2")"
found=$(curl -s -H "$(auth "$R1")" "$BASE/products" | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const v=JSON.parse(d);console.log(v.products.some(p=>p.product_id==='$P2'))})")
check "list includes reactivated product" "true" "$found"

echo
echo "All automated checks passed."
echo "Test data left in DB: $ADMIN_EMAIL, $R1_EMAIL, $R2_EMAIL"
