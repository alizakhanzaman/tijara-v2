-- Retailer-configurable agent timing settings (Module 5). Replace the previously
-- hardcoded 30-minute session/draft expiry with a per-retailer value, and add a
-- separate post-order cancellation window. Both are NOT NULL with sensible
-- defaults so every existing retailer row is backfilled (30 min / 24 h).
ALTER TABLE `retailers` ADD COLUMN `session_expiry_minutes` INTEGER NOT NULL DEFAULT 30;
ALTER TABLE `retailers` ADD COLUMN `cancellation_window_hours` INTEGER NOT NULL DEFAULT 24;
