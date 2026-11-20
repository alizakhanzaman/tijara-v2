# Tijara Mobile — Redesign Functionality Inventory

This is the contract for the visual refresh and long-screen restructure. Every item below must still exist and work afterwards. Tick `[x]` once an item has been re-checked against the new UI. Fill in **New location** whenever an item moves.

Legend: **A** = action · **F** = field (validation) · **D** = dialog/sheet · **S** = state · **R** = route it navigates to

---

## Shell & navigation

### app_shell.dart (bottom nav)
- [ ] A: 5 tabs in this order: Home `/dashboard` · Catalog `/products` · Orders `/orders` · Chats `/conversations` · More `/more`
- [ ] A: tapping the active tab returns that tab to its root (`goBranch(initialLocation: true)`)
- [ ] S: `StatefulShellRoute.indexedStack` (instant switch, no crossfade); detail routes push over the bar

### more_screen.dart
- [ ] R: Analytics `/analytics` · AI Marketing `/marketing` · Bundles `/bundles` · Promotions `/promotions` · Demand forecasting `/forecasting/recommendations`
- [ ] R: Vendors `/vendors` · Vendor recommendations `/vendors/recommendations` · Evaluation weights `/vendor-eval-config`
- [ ] R: Setup guide `/onboarding` · Retailer profile `/profile` · Shop setup `/shop` · Connect channels `/channels` · Agent settings `/agent-settings` · Brand settings `/brand-settings` · Notifications `/notifications`
- [ ] A: Log out → `authController` logout → `/login`
- [ ] S: staggered `Entrance` per group

---

## Auth

### login_screen.dart
- [ ] F: Email (required) · Password (required, show/hide toggle)
- [ ] A: Log in (loading state) → `/dashboard` · Shake on invalid input
- [ ] R: Forgot password? `/forgot-password` · Create an account `/register`

### register_screen.dart
- [ ] F: full name + business fields (each required) · email · password
- [ ] A: Create account (loading)
- [ ] D: "Registration submitted" (pending approval) → Back to login `/login`
- [ ] R: "Already have an account? Log in" `/login`

### forgot_password_screen.dart
- [ ] F: Email → A: Send code (step 1)
- [ ] F: 6-digit code · new password → A: Reset password (step 2) → success check → `/login`
- [ ] R: Back to login

---

## Home tab

### dashboard_screen.dart
**Now** `screens/dashboard/` (shell + sections/widgets parts). Order kept: greeting → setup card (dismissible nudge, kept near the top) → KPIs → low-stock banner → quick actions. Notification badge is vermillion (badge theme).
- [x] S: greeting with the retailer's name · skeleton · error + retry · pull-to-refresh (`AppRefresh`)
- [x] A: AppBar notifications bell + unread badge → `/notifications` (reloads on return)
- [x] A: "Finish setting up your shop" card (shown when there's no shop OR the catalog is empty) → `/onboarding`; Dismiss (X)
- [x] A: KPI cards (`EntranceFx` + `AnimatedCounter`): Products → `/products` · Low stock → `/products` · Unread alerts → `/notifications` · Revenue → `/analytics`
- [x] S: Low-stock `InfoBanner` (when lowStock > 0) with a View button → `/products`
- [x] A: Quick actions (legacy `Entrance`, kept for the A/B profiling): Analytics · AI Marketing `/marketing` · Promotions · Forecasting `/forecasting/recommendations`

### notifications_screen.dart
- [ ] A: "Unread only" `Switch` filter in the AppBar
- [ ] A: tap an unread row → mark read · swipe (Slidable, unread only) → Mark read
- [ ] S: per-type icon/tone (LOW_STOCK, OUT_OF_STOCK `remove_shopping_cart`, FORECAST_ALERT `trending_down`, ORDER …) · skeleton · empty · error · pull-to-refresh

---

## Catalog tab

### products_list_screen.dart
- [ ] F: search by name (debounced reload) · category filter pills ("All" + each category)
- [ ] A: FAB "New product" → `/products/new` (reloads on return)
- [ ] A: tap a row → `/products/:id` (reloads on return)
- [ ] S: low-stock indicator · discount strikethrough + "🏷️ X% OFF" badge · variant parent shows "N options" + "N variants" badge instead of stock
- [ ] S: skeleton · empty (with "New product" / clear-filters action) · error · pull-to-refresh

### product_detail_screen.dart (1960 lines) — 5 modes: create-simple, create-with-variants, edit-simple, edit-variant-parent, edit-variant-child
**Now** `screens/product_detail/` (shell 212 lines + parts). Edit = summary header + tabs; create = 5-step stepper. Logic/payload methods were moved verbatim (`save.dart`, `actions.dart`, `sheets.dart`, checked by whitespace-insensitive hash against the original).

**Header / summary**
- [x] S: title = "New product" / product name → app bar now shows an eyebrow (PRODUCT / VARIANT / VARIANT PRODUCT) above the name · skeleton · load error + retry
- [x] S (edit simple/child): stock + low-stock + Active/Deactivated → **SummaryHeaderCard** facts (Price/Sale price, In stock / vermillion "Low stock" chip, Pack) + status pill; the big number + "At/below low-stock threshold" text → **Stock tab**
- [x] S (edit parent): "Variant product · N variants" → header (Variants, Total stock facts, "Stock & price live on each variant")
- [x] S (child): "Variant of <parent>" banner + value chips + **Open** → under the header
- [x] S: live discount banner → under the header (and repeated on the Marketing tab)

**Actions (edit simple/child — were stock-card chips)**
- [x] A: Adjust stock → **Stock tab**, primary button (same sheet, haptic, reload)
- [x] A: History → **Stock tab** row "Stock history" (same `StockHistoryScreen` push)
- [x] A: Marketing → **Marketing tab** "Marketing" button (`/marketing/new?productId=`)
- [x] A: Forecast → **Stock tab** row "Forecast"
- [x] A: Recommend vendor → **Stock tab** row "Recommend vendor" (same progress dialog → `/vendors/recommendations`)
- [x] A: Deactivate / Reactivate → **Details tab**, bottom "Stop selling this product" card

**Actions (edit parent — were summary-card chips)**
- [x] A: Overall analytics → header button
- [x] A: Marketing → **Marketing tab**
- [x] A: Deactivate / Reactivate → **Details tab** bottom card

**Create-mode toggle + variant builder**
- [x] F: "This product has variants" toggle → **Step 1 Basics**
- [x] A: Add attribute / name / values chips / remove → **Step 3 Variants**
- [x] A: Generate variants (same error snack) → **Step 3 Variants**
- [x] F per variant SKU/Price/Stock + remove row → **Step 3 Variants**
- [x] Validation: same rules now checked on Next per step (step 1 name/category/description; step 2 SKU/price/threshold or base SKU; step 3 attributes, matrix, per-variant SKU/price/stock) AND still by `_save()` in full

**Parent edit — variants list**
- [x] A: tap a variant row → `/products/<variantId>` → **Variants tab**
- [x] A: Add variant → **Variants tab** sticky bar (same sheet, 409/400 surfaced)

**Form fields**
- [x] F: name/category/description/SKU/price/threshold (same visibility + labels) → edit: **Details tab** "Product details"; create: **Steps 1–2**
- [x] F: Unit · Pack size → edit: **Details tab** collapsible "Unit & packaging" (open when non-default); create: **Step 2**
- [x] F: Initial stock quantity → **Step 3 Stock**
- [x] Validation (simple): unchanged in `_save()` (+ per-step pre-check)

**Photo**
- [x] A: Upload/Replace (edit = immediate, create = deferred) → edit: **Details tab** top; create: **Step 4 Photo**; header shows a thumbnail
- [x] A: Remove + "Remove photo?" confirm → same places

**Keywords (edit only)**
- [x] S: chips + language · A: Regenerate → **Details tab** collapsible "Search keywords & synonyms" (expanded)

**Save**
- [x] A: Create product / Create product + variants → **Step 5 Review** sticky bar · Save changes → **Details tab** sticky bar (same loading + success check + pop on create)
- [x] NEW (additive): Step 5 review summary with per-section Edit links; Android back steps backwards in the stepper; Marketing tab "Manage in Promotions" link when a discount is live; "add a photo" tip

### stock_history_screen.dart
- [ ] S: ledger rows (type, signed qty, reference, date) · skeleton · empty · error · pull-to-refresh

---

## Orders tab

### orders_list_screen.dart
- [ ] A: AppBar "+" (tooltip "New manual order") → `/orders/manual` (reloads when it returns true)
- [ ] A: tap an order → `/orders/:id` · tap a draft → `/orders/draft/:id`
- [ ] S: status pills · platform icons (DIRECT = storefront) · skeleton · empty (action "New manual order") · error · pull-to-refresh

### order_detail_screen.dart
- [ ] S: order/draft header (status, total, platform, "Walk-in / manual" label) · line items · skeleton · error + retry

### manual_order_screen.dart
- [ ] A: Add (AppBar) / empty-state "Add product" → `ProductPickerSheet` (in-stock only, excludes products already added)
- [ ] A: per-line `QtyStepper` (capped at stock) · remove line
- [ ] S: running total · empty "Build a walk-in sale"
- [ ] A: "Create order · N items" → `showOrderCelebration` (Lottie, haptic success) → pop(true)

---

## Chats tab

### conversations_list_screen.dart
- [ ] A: tap → `/conversations/:id` (awaits, reloads on return)
- [ ] A: swipe Delete → shared `confirmDeleteConversationDialog` → DELETE
- [ ] S: skeleton · empty · error · pull-to-refresh

### conversation_detail_screen.dart
- [ ] A: AppBar trash (tooltip "Delete conversation") → `confirmDeleteConversationDialog` → success toast → pop(true)
- [ ] S: chat bubbles with side-slide entrance · source labels · empty "No messages" · error + retry

---

## Analytics & forecasting

### analytics_screen.dart (559)
**Now** `screens/analytics/` (shell + controls/chart/widgets parts). Layout unchanged (already summary-first); chart series/grid from the chart palette.
- [x] F: date range presets (This week / This month / All time) · Day/Week `SegmentedButton`
- [x] S: 4 KPIs (Revenue, Orders, Avg order, Items sold) with count-up · sales-trend `LineChart` with `ChartReveal`
- [x] A: Vendor performance card → `/analytics/vendors`
- [x] S: skeleton · error + Retry · pull-to-refresh

### vendor_performance_screen.dart
- [ ] S: vendors ranked by score with cost/quality/delivery breakdown · skeleton · empty · error · pull-to-refresh

### product_rollup_screen.dart (570)
**Now** `screens/product_rollup/` (shell 129 + chart/sections/widgets parts). Layout unchanged; chart palette.
- [x] S: header (parent name) · 4 total tiles (Units sold, Revenue, Orders, In stock + low-stock/discount counts)
- [x] F: Daily/Weekly `SegmentedButton` → reload
- [x] S: overall demand `LineChart` · per-variant breakdown bars · live promotions card (only when present)
- [x] S: skeleton · error + retry · pull-to-refresh

### product_forecast_screen.dart (801) → `screens/product_forecast/` (shell 215 + parts)
- [x] S: auto-train when stale/never trained ("Updating forecast…" skeleton) · cached forecast when fresh — unchanged (`_load`/`_train` untouched)
- [x] A: AppBar Refresh (tooltip "Refresh (retrain now)") — unchanged
- [x] S: red stock-out risk banner (only when `at_risk`) → directly under the summary card (was the very top)
- [x] S: headline total + "Last updated X ago" (+ stale pill) → one **summary card** · chart + legend + `ChartReveal` (history = brand, forecast = vermillion dashed) unchanged · upcoming periods → **CollapsibleSection "Upcoming periods"** (expanded) · model footnote → **CollapsibleSection "How this forecast works"** (collapsed)
- [x] S: insufficient data N/10 empty state · no-forecast empty · error · pull-to-refresh — unchanged
- [x] A: "Get restocking recommendation" → **sticky bottom bar** (only while a forecast is shown, as before)

### recommendations_screen.dart (Restocking)
- [ ] A: FAB Generate / empty-state Generate → `ProductPickerSheet` → blocking progress dialog → recommend (generated:false → snack)
- [ ] S: cards: reorder qty, timing, AI justification, preferred vendor
- [ ] A: "View forecast" per card → `/forecasting/product/:id?name=`
- [ ] S: skeleton · empty · error · pull-to-refresh

---

## Marketing

### marketing_history_screen.dart
- [ ] A: FAB Generate / empty "Generate content" → `/marketing/new` (reloads if something was generated)
- [ ] A: tap a row → `/marketing/content/:id` (reloads if deleted)
- [ ] S: thumbnails, status badges, bundle/promo name when `product_id` is null · skeleton · empty · error · pull-to-refresh

### marketing_hub_screen.dart
- [ ] F: product picker (preselected from `?productId=`) · campaign preset chips + "Custom campaign type" field · Caption/Image/Both segmented · 1–5 variations slider · creative-direction field
- [ ] A: Generate content → loading overlay → `pushReplacement('/marketing/content/:id')`
- [ ] S: no products → empty "Add a product first" → `/products` · skeleton · error

### marketing_content_screen.dart (658) → `screens/marketing_content/` (shell 305 + cards/layout/share parts)
- [x] S: header (name, campaign, status) → **SummaryHeaderCard** (campaign + image/caption counts)
- [x] A: AppBar Delete → "Delete content?" → pop(true) — unchanged
- [x] A per image: Download ("Saving…") · Instagram Story · WhatsApp Status — unchanged; when captions also exist → **Images (n)** tab
- [x] A per caption: Edit (dialog, success check) · Copy · Share — unchanged; buttons now wrap under "Variation N" (no overflow at 1.3× text); when images also exist → **Captions (n)** tab
- [x] S: only one kind → single list as before · legacy SVG via `MarketingImage` · error + retry

---

## Bundles & promotions

### bundles_list_screen.dart (559)
**Now** `screens/bundles_list/` (shell + active_tab / suggestions_tab parts; `sourceBadge`/`bundleItemsSummary`/`bundleWhy` still exported from the shell). Tab bar sits on a bone strip under the green app bar.
- [x] A: tabs **Bundles** / **AI Suggestions**; `/bundles/suggestions` opens on the Suggestions tab
- [x] A: FAB "New bundle" (Bundles tab only) → `/bundles/new` · tap a bundle → `/bundles/:id` (reloads on return)
- [x] S: source badge, item summary, `WhyBanner` only for AI bundles that have metadata (`bundleWhy`) · skeleton · empty · error · pull-to-refresh
- [x] A (Suggestions): Generate suggestions (`sufficient_data:false` → "not enough history" empty) · Approve (success check, refreshes Bundles tab via GlobalKey) · Reject → D: "Reject suggestion?" confirm

### bundle_detail_screen.dart (827) → `screens/bundle_detail/` (shell 305 + parts)
- [x] F: Bundle name · Bundle price (same helper text) → "Name & price" card · `InfoBanner` (no products) unchanged
- [x] A: Add item → "Products in bundle" header **Add** + a full-width **Add product** button (same `_AddBundleItemSheet`)
- [x] A: remove item (tooltip "Remove"; hidden on the last item) — unchanged
- [x] A: Save / Create → **sticky bottom bar** (same success check; create pops)
- [x] A: Marketing (saved bundle) → **sticky bar secondary** → shared `MarketingOptionsSheet` (same presets "Sale / Discount, Combo deal, Festive / Eid, General, Custom…", Caption/Image/Both, creative direction + hint, Generate) → same overlay → `/marketing/content/:id`; the explainer line sits under the form
- [x] A: Deactivate / Reactivate → bottom "Stop offering this bundle" card · status + source badge → **SummaryHeaderCard** (price, products, customer saving %)
- [x] S: skeleton · load error + retry
- NEW (additive): app-bar eyebrow "BUNDLE" + name; summary header with saving %

### promotions_screen.dart (1171) → `screens/promotions/` (shell 375 + parts)
- [x] A: AppBar wand (tooltip "Generate suggestions") — unchanged (spinner via `OnAppBar`)
- [x] A: FAB "New promotion" → now the screen's one **vermillion** action → `_ManualPromoSheet` (same fields/presets/preview); **Start promotion now pinned** under the scrolling form
- [x] F: Pending / Active / Handled — unchanged
- [x] A (PENDING): Apply → `_ApplyPromoSheet` (unchanged) · Dismiss
- [x] A (APPLIED): price/badge/time · Marketing → shared `MarketingOptionsSheet` (same presets "Sale / Discount, Clearance, Festive / Eid, General, Custom…") → progress → `/marketing/content/:id` · End + confirm + revert haptic
- [x] A (DISMISSED/EXPIRED): Reopen
- [x] S: status pill · `WhyBanner` (only when present) · skeleton · empty per tab · error · pull-to-refresh
- NEW (additive): Pending empty state gets a **Find slow movers** button (same `_generate` as the wand)

---

## Vendors

### vendors_list_screen.dart
- [ ] A: AppBar "Recalculate all scores" · FAB "New vendor" / empty "Add vendor" → `/vendors/new` · tap → `/vendors/:id` · inline Reactivate on deactivated rows
- [ ] S: skeleton · empty · error · pull-to-refresh

### vendor_detail_screen.dart (662) → `screens/vendor_detail/` (shell 183 + layout/sheets parts)
- [x] F: vendor form (Vendor name, Contact email, Contact phone, Product categories) · A: Save/Create → create: single form + **sticky "Create vendor"**; edit: **Details tab** + **sticky "Save changes"** (same success check; create pops)
- [x] S: score card (ScoreBadge + composite score + status) → **SummaryHeaderCard** (score, products count, status) · A: Recalculate → header button
- [x] A: Deactivate / Reactivate → **Details tab** bottom "Stop using this vendor" card
- [x] A: linked products "+ Add" → **Products tab** sticky **"Link product"** (same `_AddProductSheet`: picker excluding linked, Unit price · Quality rating (0–5) · Delivery days → Link product)
- [x] S: linked product rows → **Products tab** · skeleton · load error
- NEW (additive): app-bar eyebrow "VENDOR" + name

### vendor_eval_config_screen.dart
- [ ] F: cost/quality/delivery weight sliders (must sum to 1.0 ±0.01) + numeric fields · stacked weight bar + legend
- [ ] A: Save weights · S: skeleton · error
- [ ] Note: uses hardcoded `AppColors.brand500/accent400/info` → switch to `context.colors`

### vendor_recommendations_screen.dart
- [ ] A: FAB Generate → product picker → progress dialog → generate (generated:false → snack)
- [ ] S: cards with `WhyBanner` "Why this vendor?" (justification) · AI pick struck through when overridden
- [ ] A: Override → vendor picker sheet (AI pick tagged) → override
- [ ] S: skeleton · empty · error · pull-to-refresh

---

## Account & settings

### profile_screen.dart
- [ ] F: Your name · business fields (business name, type, hours, city, phone) · A: Save changes (success check)
- [ ] F: Appearance System/Light/Dark `SegmentedButton` (`themeController`, persisted)
- [ ] A: danger zone "Delete account" → D: confirm → DELETE → logout → `/login`
- [ ] S: skeleton · error

### shop_screen.dart
- [ ] F: Shop name · Description (+ other shop fields) · A: Save/Create (create uploads the held logo afterwards)
- [ ] A: Upload/Replace logo · Remove → D: "Remove logo?"
- [ ] S: "Set up your storefront" create header · skeleton · error

### connect_channels_screen.dart
- [ ] S: WhatsApp Business + Instagram cards with status / `last_connected_at`
- [ ] A: Connect form (platform-specific fields + "where to find this in Meta" help) → submit, Meta validation error shown inline
- [ ] A: Disconnect → D: "Disconnect X?"
- [ ] S: skeleton · error · pull-to-refresh

### agent_settings_screen.dart
- [ ] F: session expiry slider (5–120 min) · cancellation window slider (0–72 h) · A: Save settings (success check) · skeleton · error

### brand_settings_screen.dart (the RETAILER's brand — must not change behaviour)
- [ ] F: accent swatches · "Auto/Default" chip · custom hex field · scope hint · A: Save accent colour
- [ ] A: Upload logo · Remove logo
- [ ] S: skeleton · error
- [ ] Note: swatch check icon uses `Colors.white` → switch to a contrast-picked colour

### onboarding_wizard_screen.dart (897) → `screens/onboarding/` (shell 306 + chrome/steps/swatch parts)
- [x] S: 6-page `PageView` (unchanged) · progress bar → `StepProgress` "Step N of 4 · title" (active segment vermillion; empty on Welcome, full on Done) · AppBar Exit (via `OnAppBar`)
- [x] A: Welcome → Get started
- [x] Shop step: same fields + logo picker → Save & continue
- [x] Brand step: same swatches → Save & continue (the retailer's own colour — behaviour unchanged; check icon now contrast-picked)
- [x] Channels step: Open channel setup → `/channels` (refresh on return) · Continue
- [x] Product step: same 5 fields → Add product
- [x] Done step: summary + `InfoBanner` → Go to dashboard
- [x] A: Back · Skip on every content step → now a row **under** the full-width primary button (was squeezed beside it) · prefill unchanged

---

## Cross-cutting (must survive)
- [ ] Skeleton / empty / error states on every list & detail screen
- [ ] `AppRefresh` pull-to-refresh wherever it exists today
- [ ] Slidable swipe actions (conversations delete with confirm; notifications mark read)
- [ ] Haptics: success (celebration), confirm (stock adjust, promo apply), revert (promo end)
- [ ] Motion: `Entrance`/`EntranceFx`/`ChartReveal`/`AnimatedCounter`/`showSuccessCheck`/`showOrderCelebration`, all gated on reduce-motion
- [ ] Route transitions: slide-only drillDown/modal, no page-wide fade
- [ ] Decimal fields parsed with `num.tryParse('${x}')`
- [ ] `WhyBanner` only when a reason exists
