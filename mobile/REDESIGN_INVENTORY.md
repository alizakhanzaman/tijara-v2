# Tijara Mobile — Redesign Functionality Inventory

This is the contract for the visual refresh and long-screen restructure. Every item below must still exist and work afterwards. Tick `[x]` once an item has been re-checked against the new UI. Fill in **New location** whenever an item moves.

Legend: **A** = action · **F** = field (validation) · **D** = dialog/sheet · **S** = state · **R** = route it navigates to

---

## Shell & navigation

### app_shell.dart (bottom nav)
**Brand pass:** dark bottle-green bar, bone icons + labels, soft bone pill on the selected tab. Same 5 tabs, same order. Main tabs (Catalog, Orders, Chats, More) show a branded title (Tarazu-T mark + name); detail screens use a bone app bar whose back button is a soft green circle chip (theme `actionIconTheme`).
Restyle only via the new tokens (green app bar, bone surfaces). App-bar actions use `OnAppBar` where needed. No layout change.
- [x] A: 5 tabs in this order: Home `/dashboard` · Catalog `/products` · Orders `/orders` · Chats `/conversations` · More `/more`
- [x] A: tapping the active tab returns that tab to its root (`goBranch(initialLocation: true)`)
- [x] S: `StatefulShellRoute.indexedStack` (instant switch, no crossfade); detail routes push over the bar

### more_screen.dart
**Now** regrouped into **Business** (Analytics, Demand forecasting, Vendors, Vendor recommendations, Evaluation weights) · **Grow sales** (AI Marketing, Bundles, Promotions) · **Shop & account** (Setup guide, Shop setup, Connect channels, Agent settings, Brand settings, Notifications, Retailer profile), each with a one-line description. All 15 entries + Log out kept, same routes, icons and subtitles.
- [x] R: Analytics `/analytics` · AI Marketing `/marketing` · Bundles `/bundles` · Promotions `/promotions` · Demand forecasting `/forecasting/recommendations`
- [x] R: Vendors `/vendors` · Vendor recommendations `/vendors/recommendations` · Evaluation weights `/vendor-eval-config`
- [x] R: Setup guide `/onboarding` · Retailer profile `/profile` · Shop setup `/shop` · Connect channels `/channels` · Agent settings `/agent-settings` · Brand settings `/brand-settings` · Notifications `/notifications`
- [x] A: Log out → `authController` logout → `/login`
- [x] S: staggered `Entrance` per group

---

## Auth
**Brand pass (Modern Bazaar):** all three screens now sit on the shared `AuthScaffold` (green jaali hero + line art + awning edge → bone sheet with a Fraunces heading + sprig). Only `build()` changed; `_submit` / `_requestCode` / `_resetPassword`, validators, messages and navigation are unchanged.

### splash (NEW, presentational)
- [x] `TijaraBoot` shows `BrandSplash` (deep green, jaali, logo lockup rising in, small-caps tagline, thin bone progress bar) ONLY while the same startup work runs (`authController.bootstrap()` then `themeController.load()`), then swaps to the router. No added delay. Native splash (Android pre-12, 12+, iOS) is the same green + mark.

### welcome_screen.dart (NEW, presentational, route `/welcome`)
- [x] Logged-out users land here (redirect target changed from `/login` to `/welcome`; `/welcome` added to the public routes; no existing path changed)
- [x] A: **Sign in** → `/login` · **Create an account** → `/register`

### login_screen.dart
- [x] F: Email (required) · Password (required, show/hide toggle). Email now shows a green tick once it looks valid (visual only, validator unchanged)
- [x] A: Log in (loading) → `/dashboard` · Shake on invalid input
- [x] R: Forgot password? `/forgot-password` · Create an account `/register`
- NEW: hero back chip → `/welcome`

### register_screen.dart
- [x] F: same 8 fields, same validators, under small-caps **ACCOUNT** / **BUSINESS DETAILS** labels (were section headers + cards); email tick
- [x] A: Create account (loading)
- [x] D: "Registration submitted" → Back to login `/login`
- [x] R: "Already have an account? Log in" `/login`
- Was an app-bar screen; now a back chip → `/welcome`

### forgot_password_screen.dart
- [x] F: Email → A: Send code (step 1)
- [x] F: 6-digit code · new password → A: Reset password (step 2) → success check → `/login` · "Code expired? Request a new one"
- [x] R: Back to login (footer) + back chip → `/login`

---

## Home tab

### dashboard_screen.dart
**Brand pass:** no app bar; a green jaali **hero** (logo, notifications chip, time-of-day eyebrow, "Assalam-o-Alaikum, {first name}", shop name · weekday) ending in an awning edge.
- [x] S: greeting (now the hero) · skeleton · error + retry · pull-to-refresh (`AppRefresh`)
- [x] A: notifications bell + unread badge (vermillion) → `/notifications` (reloads on return) — now a round chip in the hero
- [x] A: "Finish setting up your shop" card (same condition) → `/onboarding`; Dismiss (X)
- [x] A: KPI cards (`EntranceFx` + `AnimatedCounter`, big Fraunces figures, small-caps labels): **TOTAL SALES** (wide, revenue + order count) → `/analytics` · PRODUCTS → `/products` · LOW STOCK (vermillion when > 0) → `/products` · UNREAD → `/notifications`
- [x] S: Low-stock `InfoBanner` (when lowStock > 0) with View → `/products`
- [x] A: Quick actions (legacy `Entrance`, kept for the A/B) → now **circular line-art tiles**: Analytics · AI Marketing `/marketing` · Promotions · Forecasting `/forecasting/recommendations`
- NEW (additive): "QUICK ACTIONS · VIEW ALL" → More tab; **TODAY'S AI INSIGHT** card = the top existing restocking recommendation (qty, product, timing, AI justification) → `/forecasting/recommendations`; hidden when there is none (read-only `listRecommendations()`, nothing invented)
- Label change: "Revenue" → "TOTAL SALES", "Unread alerts" → "UNREAD" (same figures)

### notifications_screen.dart
Restyle only via the new tokens (green app bar, bone surfaces). App-bar actions use `OnAppBar` where needed. No layout change.
- [x] A: "Unread only" `Switch` filter in the AppBar
- [x] A: tap an unread row → mark read · swipe (Slidable, unread only) → Mark read
- [x] S: per-type icon/tone (LOW_STOCK, OUT_OF_STOCK `remove_shopping_cart`, FORECAST_ALERT `trending_down`, ORDER …) · skeleton · empty · error · pull-to-refresh

---

## Catalog tab

### products_list_screen.dart
**Brand pass:** product cards = 84px soft image well (photo, or crate/bag line-art placeholder for no-photo products), name, SKU, price in Fraunces (discounted price + strikethrough original), stock pill (vermillion "Low stock · N" chip when low, "N variants" on a parent), and a round green action button that opens the product (same as tapping the card). Branded title + pill search.
**Now** `screens/products_list/` (shell + widgets part). Restyle only.
- [x] F: search by name (debounced reload) · category filter pills ("All" + each category)
- [x] A: FAB "New product" → `/products/new` (reloads on return)
- [x] A: tap a row → `/products/:id` (reloads on return)
- [x] S: low-stock indicator · discount strikethrough + "🏷️ X% OFF" badge · variant parent shows "N options" + "N variants" badge instead of stock
- [x] S: skeleton · empty (with "New product" / clear-filters action) · error · pull-to-refresh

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
Restyle only via the new tokens (green app bar, bone surfaces). App-bar actions use `OnAppBar` where needed. No layout change.
- [x] S: ledger rows (type, signed qty, reference, date) · skeleton · empty · error · pull-to-refresh

---

## Orders tab

### orders_list_screen.dart
Restyle only via the new tokens (green app bar, bone surfaces). App-bar actions use `OnAppBar` where needed. No layout change.
- [x] A: AppBar "+" (tooltip "New manual order") → `/orders/manual` (reloads when it returns true)
- [x] A: tap an order → `/orders/:id` · tap a draft → `/orders/draft/:id`
- [x] S: status pills · platform icons (DIRECT = storefront) · skeleton · empty (action "New manual order") · error · pull-to-refresh

### order_detail_screen.dart
Restyle only via the new tokens (green app bar, bone surfaces). App-bar actions use `OnAppBar` where needed. No layout change.
- [x] S: order/draft header (status, total, platform, "Walk-in / manual" label) · line items · skeleton · error + retry

### manual_order_screen.dart
Restyle only via the new tokens (green app bar, bone surfaces). App-bar actions use `OnAppBar` where needed. No layout change.
- [x] A: Add (AppBar) / empty-state "Add product" → `ProductPickerSheet` (in-stock only, excludes products already added)
- [x] A: per-line `QtyStepper` (capped at stock) · remove line
- [x] S: running total · empty "Build a walk-in sale"
- [x] A: "Create order · N items" → `showOrderCelebration` (Lottie, haptic success) → pop(true)

---

## Chats tab

### conversations_list_screen.dart
Restyle only via the new tokens (green app bar, bone surfaces). App-bar actions use `OnAppBar` where needed. No layout change.
- [x] A: tap → `/conversations/:id` (awaits, reloads on return)
- [x] A: swipe Delete → shared `confirmDeleteConversationDialog` → DELETE
- [x] S: skeleton · empty · error · pull-to-refresh

### conversation_detail_screen.dart
Restyle only via the new tokens (green app bar, bone surfaces). App-bar actions use `OnAppBar` where needed. No layout change.
- [x] A: AppBar trash (tooltip "Delete conversation") → `confirmDeleteConversationDialog` → success toast → pop(true)
- [x] S: chat bubbles with side-slide entrance · source labels · empty "No messages" · error + retry

---

## Analytics & forecasting

### analytics_screen.dart (559)
**Now** `screens/analytics/` (shell + controls/chart/widgets parts). Layout unchanged (already summary-first); chart series/grid from the chart palette.
- [x] F: date range presets (This week / This month / All time) · Day/Week `SegmentedButton`
- [x] S: 4 KPIs (Revenue, Orders, Avg order, Items sold) with count-up · sales-trend `LineChart` with `ChartReveal`
- [x] A: Vendor performance card → `/analytics/vendors`
- [x] S: skeleton · error + Retry · pull-to-refresh

### vendor_performance_screen.dart
Restyle only via the new tokens (green app bar, bone surfaces). App-bar actions use `OnAppBar` where needed. No layout change.
- [x] S: vendors ranked by score with cost/quality/delivery breakdown · skeleton · empty · error · pull-to-refresh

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
Restyle only via the new tokens (green app bar, bone surfaces). App-bar actions use `OnAppBar` where needed. No layout change.
- [x] A: FAB Generate / empty-state Generate → `ProductPickerSheet` → blocking progress dialog → recommend (generated:false → snack)
- [x] S: cards: reorder qty, timing, AI justification, preferred vendor
- [x] A: "View forecast" per card → `/forecasting/product/:id?name=`
- [x] S: skeleton · empty · error · pull-to-refresh

---

## Marketing

### marketing_history_screen.dart
Restyle only via the new tokens (green app bar, bone surfaces). App-bar actions use `OnAppBar` where needed. No layout change.
- [x] A: FAB Generate / empty "Generate content" → `/marketing/new` (reloads if something was generated)
- [x] A: tap a row → `/marketing/content/:id` (reloads if deleted)
- [x] S: thumbnails, status badges, bundle/promo name when `product_id` is null · skeleton · empty · error · pull-to-refresh

### marketing_hub_screen.dart
**Now** `screens/marketing_hub/` (shell + widgets part). Restyle only.
- [x] F: product picker (preselected from `?productId=`) · campaign preset chips + "Custom campaign type" field · Caption/Image/Both segmented · 1–5 variations slider · creative-direction field
- [x] A: Generate content → loading overlay → `pushReplacement('/marketing/content/:id')`
- [x] S: no products → empty "Add a product first" → `/products` · skeleton · error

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
Restyle only via the new tokens (green app bar, bone surfaces). App-bar actions use `OnAppBar` where needed. No layout change.
- [x] A: AppBar "Recalculate all scores" · FAB "New vendor" / empty "Add vendor" → `/vendors/new` · tap → `/vendors/:id` · inline Reactivate on deactivated rows
- [x] S: skeleton · empty · error · pull-to-refresh

### vendor_detail_screen.dart (662) → `screens/vendor_detail/` (shell 183 + layout/sheets parts)
- [x] F: vendor form (Vendor name, Contact email, Contact phone, Product categories) · A: Save/Create → create: single form + **sticky "Create vendor"**; edit: **Details tab** + **sticky "Save changes"** (same success check; create pops)
- [x] S: score card (ScoreBadge + composite score + status) → **SummaryHeaderCard** (score, products count, status) · A: Recalculate → header button
- [x] A: Deactivate / Reactivate → **Details tab** bottom "Stop using this vendor" card
- [x] A: linked products "+ Add" → **Products tab** sticky **"Link product"** (same `_AddProductSheet`: picker excluding linked, Unit price · Quality rating (0–5) · Delivery days → Link product)
- [x] S: linked product rows → **Products tab** · skeleton · load error
- NEW (additive): app-bar eyebrow "VENDOR" + name

### vendor_eval_config_screen.dart
Save weights → **sticky bottom bar** (still disabled until the weights sum to 1.0). Weight bar + legend use the chart tokens (no hardcoded colours).
- [x] F: cost/quality/delivery weight sliders (must sum to 1.0 ±0.01) + numeric fields · stacked weight bar + legend
- [x] A: Save weights · S: skeleton · error
- [x] Note: uses hardcoded `AppColors.brand500/accent400/info` → switch to `context.colors`

### vendor_recommendations_screen.dart
**Now** `screens/vendor_recommendations/` (shell + rec_card/vendor_picker_sheet parts). Restyle only.
- [x] A: FAB Generate → product picker → progress dialog → generate (generated:false → snack)
- [x] S: cards with `WhyBanner` "Why this vendor?" (justification) · AI pick struck through when overridden
- [x] A: Override → vendor picker sheet (AI pick tagged) → override
- [x] S: skeleton · empty · error · pull-to-refresh

---

## Account & settings

### profile_screen.dart
Save changes → **sticky bottom bar**. Everything else unchanged.
- [x] F: Your name · business fields (business name, type, hours, city, phone) · A: Save changes (success check)
- [x] F: Appearance System/Light/Dark `SegmentedButton` (`themeController`, persisted)
- [x] A: danger zone "Delete account" → D: confirm → DELETE → logout → `/login`
- [x] S: skeleton · error

### shop_screen.dart
**Now** `screens/shop/` (shell + sections/skeleton parts). Save/Create shop → **sticky bottom bar**.
- [x] F: Shop name · Description (+ other shop fields) · A: Save/Create (create uploads the held logo afterwards)
- [x] A: Upload/Replace logo · Remove → D: "Remove logo?"
- [x] S: "Set up your storefront" create header · skeleton · error

### connect_channels_screen.dart
**Now** `screens/connect_channels/` (shell + channel_card/connect_form parts). Restyle only.
- [x] S: WhatsApp Business + Instagram cards with status / `last_connected_at`
- [x] A: Connect form (platform-specific fields + "where to find this in Meta" help) → submit, Meta validation error shown inline
- [x] A: Disconnect → D: "Disconnect X?"
- [x] S: skeleton · error · pull-to-refresh

### agent_settings_screen.dart
Save settings → **sticky bottom bar**.
- [x] F: session expiry slider (5–120 min) · cancellation window slider (0–72 h) · A: Save settings (success check) · skeleton · error

### brand_settings_screen.dart (the RETAILER's brand — must not change behaviour)
**Now** `screens/brand_settings/` (shell + widgets part). Layout unchanged (colour save and logo upload are separate actions, so no single sticky bar). Swatch check icon is contrast-picked for any colour.
- [x] F: accent swatches · "Auto/Default" chip · custom hex field · scope hint · A: Save accent colour
- [x] A: Upload logo · Remove logo
- [x] S: skeleton · error
- [x] Note: swatch check icon uses `Colors.white` → switch to a contrast-picked colour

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

## Brand pass (step 5) — shared changes
- **Empty states:** every `EmptyState` now shows a brand line-art illustration (crate, parcel, AI chat, chart, ledger, bag, shopfront: picked from the icon each screen already passes) on a soft circle, a Fraunces title, the same message and the same next-step button (now pill-shaped). No call site changed.
- **Section headers:** `SectionHeader` is now a small-caps tracked label; its action renders as an underlined "VIEW ALL"-style link with a ≥48dp target (same callbacks).
- **Cards:** radius 20, warm umber shadows (never grey/black). **Inputs/buttons:** tinted pills (label inside the pill).
- **Celebration:** the order-confirmed card is bottle green with jaali, the animation on a bone disc, the message in Fraunces and the Tarazu-T mark (same trigger, timing, haptic and reduce-motion fallback).
- **Charts:** 3px round-capped lines on the chart palette; roll-up variant bars are rounded pills.

## Cross-cutting (must survive)
Verified by counting each pattern in `lib/screens` on `main` vs this branch: AppRefresh 21/21, Slidable 2/2, Entrance 23/23, EntranceFx 1/1, ChartReveal 2/2, AnimatedCounter 6/6, showSuccessCheck 18/18, showOrderCelebration 1/1, AppHaptics 3/3, SkeletonList 13/13, Skeleton 92/92, ErrorStateView 29/29, EmptyState 17/17, WhyBanner 4/4, confirmDeleteConversationDialog 3/3, showDialog 14/14, showModalBottomSheet 14/14, service calls 117/117, context.push 35/35, context.go 13/13, context.pop 6/6, FadeTransition 0/0. (showErrorSnack 103→102: the duplicated "Enter a campaign type" check now lives once in the shared `MarketingOptionsSheet`.)
- [x] Skeleton / empty / error states on every list & detail screen
- [x] `AppRefresh` pull-to-refresh wherever it exists today
- [x] Slidable swipe actions (conversations delete with confirm; notifications mark read)
- [x] Haptics: success (celebration), confirm (stock adjust, promo apply), revert (promo end)
- [x] Motion: `Entrance`/`EntranceFx`/`ChartReveal`/`AnimatedCounter`/`showSuccessCheck`/`showOrderCelebration`, all gated on reduce-motion
- [x] Route transitions: slide-only drillDown/modal, no page-wide fade
- [x] Decimal fields parsed with `num.tryParse('${x}')`
- [x] `WhyBanner` only when a reason exists
