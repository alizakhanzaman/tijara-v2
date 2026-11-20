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
- [ ] S: greeting with the retailer's name · skeleton · error + retry · pull-to-refresh (`AppRefresh`)
- [ ] A: AppBar notifications bell + unread badge → `/notifications` (reloads on return)
- [ ] A: "Finish setting up your shop" card (shown when there's no shop OR the catalog is empty) → `/onboarding`; Dismiss (X)
- [ ] A: KPI cards (`EntranceFx` + `AnimatedCounter`): Products → `/products` · Low stock → `/products` · Unread alerts → `/notifications` · Revenue → `/analytics`
- [ ] S: Low-stock `InfoBanner` (when lowStock > 0) with a View button → `/products`
- [ ] A: Quick actions (legacy `Entrance`, kept for the A/B profiling): Analytics · AI Marketing `/marketing` · Promotions · Forecasting `/forecasting/recommendations`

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
**Header / summary**
- [ ] S: title = "New product" or the product name · skeleton · load error + retry
- [ ] S (edit simple/child): stock card — "IN STOCK" number (danger colour when low) + "At/below low-stock threshold" text + Active/Deactivated pill
- [ ] S (edit parent): parent summary card "Variant product · N variants"
- [ ] S (child): "Variant of <parent>" banner + value chips + **Open** → `/products/<parentId>`
- [ ] S: live discount banner (% off, discounted price, time remaining) when `discounted_price != null`

**Actions (edit simple/child — stock card chips)**
- [ ] A: Adjust stock → `_AdjustStockSheet` (D) — change type selector, F: quantity (non-zero int, minus to remove), Apply adjustment, `AppHaptics.confirm()`, reload
- [ ] A: History → `StockHistoryScreen` (pushed with `MaterialPageRoute`)
- [ ] A: Marketing → `/marketing/new?productId=`
- [ ] A: Forecast → `/forecasting/product/:id?name=`
- [ ] A: Recommend vendor → blocking progress dialog → `vendorService.generateRecommendation` → `/vendors/recommendations` (generated:false → snack)
- [ ] A: Deactivate (danger) / Reactivate

**Actions (edit parent — summary card)**
- [ ] A: Overall analytics → `/analytics/product/:id?name=`
- [ ] A: Marketing → `/marketing/new?productId=`
- [ ] A: Deactivate / Reactivate

**Create-mode toggle + variant builder**
- [ ] F: "This product has variants" SwitchListTile (default off)
- [ ] A: Add attribute · F: attribute name · F: add value (chips, removable) · remove attribute
- [ ] A: Generate variants (cartesian matrix; error snack "Add at least one attribute with a value first.")
- [ ] F per variant: SKU (auto-suggested from base SKU) · Price · Stock; remove variant row
- [ ] Validation: name/category/description required; ≥1 attribute with values; ≥1 variant; every variant needs SKU + price + stock

**Parent edit — variants list**
- [ ] A: tap a variant row → `/products/<variantId>`
- [ ] A: Add variant → `_AddVariantSheet` (D): pick a value per axis ("Choose a value for X"), F: SKU, Price, Stock, Low-stock; backend 409/400 surfaced

**Form fields**
- [ ] F: Product name · Category · Description (3 lines) · SKU ("Base SKU…" in variant create) · Price (hidden for variant create/parent) · Low-stock threshold (hidden on parent; "per variant" label in variant create)
- [ ] F: Unit · Pack size (hidden on parent)
- [ ] F: Initial stock quantity (create simple only)
- [ ] Validation (simple): name, category, description, SKU, price, threshold all required → snack

**Photo**
- [ ] A: Upload/Replace photo (image_picker); edit = upload immediately; create = held locally, uploaded right after create
- [ ] A: Remove photo → D: "Remove photo?" confirm (edit = PATCH image_url null; create = drop the local pick)

**Keywords (edit only)**
- [ ] S: keyword chips + language · A: Regenerate (loading)

**Save**
- [ ] A: "Create product" / "Create product + variants" / "Save changes" (loading) → success check (+ pop on create)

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
- [ ] F: date range presets (This week / This month / All time) · Day/Week `SegmentedButton`
- [ ] S: 4 KPIs (Revenue, Orders, Avg order, Items sold) with count-up · sales-trend `LineChart` with `ChartReveal`
- [ ] A: Vendor performance card → `/analytics/vendors`
- [ ] S: skeleton · error + Retry · pull-to-refresh

### vendor_performance_screen.dart
- [ ] S: vendors ranked by score with cost/quality/delivery breakdown · skeleton · empty · error · pull-to-refresh

### product_rollup_screen.dart (570)
- [ ] S: header (parent name) · 4 total tiles (Units sold, Revenue, Orders, In stock + low-stock/discount counts)
- [ ] F: Daily/Weekly `SegmentedButton` → reload
- [ ] S: overall demand `LineChart` · per-variant breakdown bars · live promotions card (only when present)
- [ ] S: skeleton · error + retry · pull-to-refresh

### product_forecast_screen.dart (801)
- [ ] S: auto-train when stale/never trained ("Updating forecast…" skeleton) · cached forecast shown instantly when fresh
- [ ] A: AppBar Refresh (tooltip "Refresh (retrain now)") — force retrain
- [ ] S: red stock-out risk banner (only when `stockout_risk.at_risk`)
- [ ] S: headline total · history (solid) → forecast (dashed) `LineChart` + legend + `ChartReveal` · upcoming-period rows · "Last updated X ago" · model footnote
- [ ] S: insufficient data → friendly empty state with N/10 records · no-forecast empty · error · pull-to-refresh
- [ ] A: "Get restocking recommendation" (loading) → `/forecasting/recommendations`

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

### marketing_content_screen.dart (658)
- [ ] S: header (product/bundle/promo name, campaign, status)
- [ ] A: AppBar Delete → D: "Delete content?" → pop(true)
- [ ] A per image: Download (saves to gallery via `gal`, shows "Saving…") · Instagram Story (native ADD_TO_STORY → `share_plus` fallback) · WhatsApp Status (image + caption share)
- [ ] A per caption: Edit → D: edit dialog → save (success check) · Copy · Share
- [ ] S: legacy SVG branch (`MarketingImage`) · error + retry

---

## Bundles & promotions

### bundles_list_screen.dart (559)
- [ ] A: tabs **Bundles** / **AI Suggestions**; `/bundles/suggestions` opens on the Suggestions tab
- [ ] A: FAB "New bundle" (Bundles tab only) → `/bundles/new` · tap a bundle → `/bundles/:id` (reloads on return)
- [ ] S: source badge, item summary, `WhyBanner` only for AI bundles that have metadata (`bundleWhy`) · skeleton · empty · error · pull-to-refresh
- [ ] A (Suggestions): Generate suggestions (`sufficient_data:false` → "not enough history" empty) · Approve (success check, refreshes Bundles tab via GlobalKey) · Reject → D: "Reject suggestion?" confirm

### bundle_detail_screen.dart (827)
- [ ] F: Bundle name · Bundle price (create/edit) · `InfoBanner` hint
- [ ] A: Add item → `_AddBundleItemSheet` (D: product dropdown excluding already-added items + qty stepper → "Add to bundle")
- [ ] A: remove item (tooltip "Remove"; hidden on the last item)
- [ ] A: Save / Create (success check; create pops)
- [ ] A: Marketing (edit of an active saved bundle only) → `_BundlePromoSheet` (campaign chips + custom, Caption/Image/Both, creative direction, Generate) → `_promoOverlay` loading → `/marketing/content/:id`
- [ ] A: Deactivate / Reactivate · status row
- [ ] S: skeleton · load error + retry

### promotions_screen.dart (1171)
- [ ] A: AppBar wand (tooltip "Generate suggestions") → generate (`sufficient_data:false` → empty-state message)
- [ ] A: FAB "New promotion" → `_ManualPromoSheet` (D): product picker · discount presets + Custom… "Discount % (1–99)" · duration presets + Custom… "Days (1–365)" · live price/end-date preview · Start promotion → success check → Active tab
- [ ] F: Pending / Active / Handled `SegmentedButton`
- [ ] A (PENDING): Apply → `_ApplyPromoSheet` (D: 3/7/14/30 + Custom… days, live preview) → `AppHaptics.confirm()` + success check · Dismiss
- [ ] A (APPLIED): strikethrough price + "X% OFF" + time remaining · Marketing → `_PromoContentSheet` → progress dialog → `/marketing/content/:id` · End → D: "End discount?" → `AppHaptics.revert()`
- [ ] A (DISMISSED/EXPIRED): Reopen
- [ ] S: status pill · `WhyBanner` (rationale, only when present) · skeleton · empty per tab · error · pull-to-refresh

---

## Vendors

### vendors_list_screen.dart
- [ ] A: AppBar "Recalculate all scores" · FAB "New vendor" / empty "Add vendor" → `/vendors/new` · tap → `/vendors/:id` · inline Reactivate on deactivated rows
- [ ] S: skeleton · empty · error · pull-to-refresh

### vendor_detail_screen.dart (662)
- [ ] F: vendor details form (name, contact, phone, email, address …) · A: Save/Create (success check; create pops)
- [ ] S: score card (composite score + breakdown) · A: Recalculate
- [ ] A: Deactivate / Reactivate
- [ ] A: linked products header "+ Add" → `_AddProductSheet` (D: `ProductPickerSheet` excluding linked products, F: Unit price · Quality rating (0–5) · Delivery days → Link product)
- [ ] S: linked product rows (price/quality/delivery stats) · skeleton · load error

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

### onboarding_wizard_screen.dart (897)
- [ ] S: 6-page `PageView` + 4-segment progress bar · AppBar Exit
- [ ] A: Welcome → Get started
- [ ] Shop step: F: Shop name · Short description · logo picker → Save & continue (create/update + logo upload)
- [ ] Brand step: accent swatches (`_WizardSwatch`) → Save & continue
- [ ] Channels step: status rows · Open channel setup → `/channels` (refreshes status on return) · Continue
- [ ] Product step: F: Product name · Category · SKU · Price · Opening stock → Add product
- [ ] Done step: completed summary + `InfoBanner` → Go to dashboard
- [ ] A: Back · Skip on every skippable step · prefill from existing shop/branding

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
