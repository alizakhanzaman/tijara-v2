-- CreateTable
CREATE TABLE `users` (
    `user_id` VARCHAR(191) NOT NULL,
    `email` VARCHAR(191) NOT NULL,
    `password_hash` VARCHAR(191) NOT NULL,
    `role` ENUM('ADMIN', 'RETAILER') NOT NULL,
    `is_active` BOOLEAN NOT NULL DEFAULT true,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `updated_at` DATETIME(3) NOT NULL,

    UNIQUE INDEX `users_email_key`(`email`),
    PRIMARY KEY (`user_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `admins` (
    `admin_id` VARCHAR(191) NOT NULL,
    `user_id` VARCHAR(191) NOT NULL,
    `full_name` VARCHAR(191) NOT NULL,

    UNIQUE INDEX `admins_user_id_key`(`user_id`),
    PRIMARY KEY (`admin_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `retailers` (
    `retailer_id` VARCHAR(191) NOT NULL,
    `user_id` VARCHAR(191) NOT NULL,
    `account_status` ENUM('PENDING', 'APPROVED', 'SUSPENDED', 'REJECTED') NOT NULL,
    `approved_at` DATETIME(3) NULL,
    `last_login_at` DATETIME(3) NULL,

    UNIQUE INDEX `retailers_user_id_key`(`user_id`),
    PRIMARY KEY (`retailer_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `otp_verifications` (
    `otp_id` VARCHAR(191) NOT NULL,
    `user_id` VARCHAR(191) NOT NULL,
    `otp_hash` VARCHAR(191) NOT NULL,
    `expires_at` DATETIME(3) NOT NULL,
    `is_used` BOOLEAN NOT NULL DEFAULT false,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

    PRIMARY KEY (`otp_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `auth_sessions` (
    `session_id` VARCHAR(191) NOT NULL,
    `user_id` VARCHAR(191) NOT NULL,
    `token_hash` VARCHAR(191) NOT NULL,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `expires_at` DATETIME(3) NOT NULL,
    `is_revoked` BOOLEAN NOT NULL DEFAULT false,

    PRIMARY KEY (`session_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `retailer_profiles` (
    `profile_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `business_name` VARCHAR(191) NOT NULL,
    `business_type` VARCHAR(191) NOT NULL,
    `operating_hours` VARCHAR(191) NOT NULL,
    `city` VARCHAR(191) NOT NULL,
    `phone_number` VARCHAR(191) NOT NULL,
    `updated_at` DATETIME(3) NOT NULL,

    UNIQUE INDEX `retailer_profiles_retailer_id_key`(`retailer_id`),
    PRIMARY KEY (`profile_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `ai_knowledge_base` (
    `knowledge_base_id` VARCHAR(191) NOT NULL,
    `updated_by` VARCHAR(191) NOT NULL,
    `version` INTEGER NOT NULL,
    `updated_at` DATETIME(3) NOT NULL,

    PRIMARY KEY (`knowledge_base_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `knowledge_base_entries` (
    `entry_id` VARCHAR(191) NOT NULL,
    `knowledge_base_id` VARCHAR(191) NOT NULL,
    `trigger_pattern` VARCHAR(191) NOT NULL,
    `agent_response` TEXT NOT NULL,
    `agent_action` VARCHAR(191) NOT NULL,
    `is_active` BOOLEAN NOT NULL DEFAULT true,

    PRIMARY KEY (`entry_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `shops` (
    `shop_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `shop_name` VARCHAR(191) NOT NULL,
    `description` TEXT NOT NULL,
    `logo_url` VARCHAR(191) NULL,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

    UNIQUE INDEX `shops_retailer_id_key`(`retailer_id`),
    PRIMARY KEY (`shop_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `vendors` (
    `vendor_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `vendor_name` VARCHAR(191) NOT NULL,
    `contact_email` VARCHAR(191) NOT NULL,
    `contact_phone` VARCHAR(191) NOT NULL,
    `product_categories` VARCHAR(191) NOT NULL,
    `composite_score` DECIMAL(5, 2) NOT NULL,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `updated_at` DATETIME(3) NOT NULL,

    PRIMARY KEY (`vendor_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `vendor_products` (
    `vendor_product_id` VARCHAR(191) NOT NULL,
    `vendor_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `unit_price` DECIMAL(10, 2) NOT NULL,
    `quality_rating` DECIMAL(3, 2) NOT NULL,
    `delivery_days` INTEGER NOT NULL,
    `last_updated` DATETIME(3) NOT NULL,

    PRIMARY KEY (`vendor_product_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `vendor_evaluation_configs` (
    `config_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `cost_weight` DECIMAL(3, 2) NOT NULL,
    `quality_weight` DECIMAL(3, 2) NOT NULL,
    `delivery_weight` DECIMAL(3, 2) NOT NULL,
    `updated_at` DATETIME(3) NOT NULL,

    UNIQUE INDEX `vendor_evaluation_configs_retailer_id_key`(`retailer_id`),
    PRIMARY KEY (`config_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `vendor_recommendations` (
    `recommendation_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `vendor_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `justification` TEXT NOT NULL,
    `generated_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `is_overridden` BOOLEAN NOT NULL DEFAULT false,
    `overridden_vendor_id` VARCHAR(191) NULL,

    PRIMARY KEY (`recommendation_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `products` (
    `product_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `product_name` VARCHAR(191) NOT NULL,
    `category` VARCHAR(191) NOT NULL,
    `description` TEXT NOT NULL,
    `sku` VARCHAR(191) NOT NULL,
    `price` DECIMAL(10, 2) NOT NULL,
    `stock_quantity` INTEGER NOT NULL,
    `low_stock_threshold` INTEGER NOT NULL,
    `image_url` VARCHAR(191) NULL,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `updated_at` DATETIME(3) NOT NULL,

    UNIQUE INDEX `products_sku_key`(`sku`),
    PRIMARY KEY (`product_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `product_keyword_mappings` (
    `mapping_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `keywords` JSON NOT NULL,
    `language` VARCHAR(191) NOT NULL,
    `generated_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `last_updated_at` DATETIME(3) NOT NULL,

    UNIQUE INDEX `product_keyword_mappings_product_id_key`(`product_id`),
    PRIMARY KEY (`mapping_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `product_vector_indexes` (
    `index_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `index_file_path` VARCHAR(191) NOT NULL,
    `last_synced_at` DATETIME(3) NULL,
    `is_corrupted` BOOLEAN NOT NULL DEFAULT false,

    UNIQUE INDEX `product_vector_indexes_retailer_id_key`(`retailer_id`),
    PRIMARY KEY (`index_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `stock_ledger` (
    `ledger_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `change_type` ENUM('SALE', 'RESTOCK', 'ADJUSTMENT', 'RETURN') NOT NULL,
    `quantity_changed` INTEGER NOT NULL,
    `reference_id` VARCHAR(191) NULL,
    `reference_type` ENUM('ORDER', 'MANUAL', 'VENDOR_DELIVERY') NOT NULL,
    `recorded_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

    PRIMARY KEY (`ledger_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `notifications` (
    `notification_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `notification_type` ENUM('LOW_STOCK', 'ORDER', 'SYSTEM') NOT NULL,
    `message` TEXT NOT NULL,
    `is_read` BOOLEAN NOT NULL DEFAULT false,
    `delivery_channel` VARCHAR(191) NOT NULL,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

    PRIMARY KEY (`notification_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `customers` (
    `customer_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `platform_identifier` VARCHAR(191) NOT NULL,
    `platform` ENUM('WHATSAPP', 'INSTAGRAM') NOT NULL,
    `display_name` VARCHAR(191) NOT NULL,
    `first_contact_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `last_contact_at` DATETIME(3) NOT NULL,

    PRIMARY KEY (`customer_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `agent_sessions` (
    `session_id` VARCHAR(191) NOT NULL,
    `customer_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `session_status` ENUM('ACTIVE', 'COMPLETED', 'EXPIRED', 'ABANDONED') NOT NULL,
    `context_prompt` TEXT NOT NULL,
    `started_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `expires_at` DATETIME(3) NOT NULL,
    `completed_at` DATETIME(3) NULL,

    PRIMARY KEY (`session_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `conversation_logs` (
    `log_id` VARCHAR(191) NOT NULL,
    `session_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `sender_type` ENUM('CUSTOMER', 'AGENT', 'SYSTEM') NOT NULL,
    `message_content` TEXT NOT NULL,
    `intent_classified` VARCHAR(191) NULL,
    `timestamp` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

    PRIMARY KEY (`log_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `message_events` (
    `event_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `platform_identifier` VARCHAR(191) NOT NULL,
    `platform` ENUM('WHATSAPP', 'INSTAGRAM') NOT NULL,
    `raw_content` TEXT NOT NULL,
    `received_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `is_processed` BOOLEAN NOT NULL DEFAULT false,

    PRIMARY KEY (`event_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `channel_connectors` (
    `connector_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `platform` ENUM('WHATSAPP', 'INSTAGRAM') NOT NULL,
    `api_credentials` TEXT NOT NULL,
    `is_connected` BOOLEAN NOT NULL DEFAULT false,
    `last_connected_at` DATETIME(3) NULL,

    PRIMARY KEY (`connector_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `ai_agent_configs` (
    `agent_config_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `gemini_api_key` TEXT NOT NULL,
    `is_active` BOOLEAN NOT NULL DEFAULT true,

    UNIQUE INDEX `ai_agent_configs_retailer_id_key`(`retailer_id`),
    PRIMARY KEY (`agent_config_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `draft_orders` (
    `draft_id` VARCHAR(191) NOT NULL,
    `session_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `customer_id` VARCHAR(191) NOT NULL,
    `draft_status` ENUM('PENDING', 'CONFIRMED', 'EXPIRED', 'CANCELLED') NOT NULL,
    `draft_content` JSON NOT NULL,
    `expires_at` DATETIME(3) NOT NULL,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

    PRIMARY KEY (`draft_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `orders` (
    `order_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `customer_id` VARCHAR(191) NOT NULL,
    `session_id` VARCHAR(191) NOT NULL,
    `draft_id` VARCHAR(191) NOT NULL,
    `order_status` ENUM('PENDING', 'CONFIRMED', 'PROCESSING', 'COMPLETED', 'CANCELLED') NOT NULL,
    `origin_channel` ENUM('WHATSAPP', 'INSTAGRAM') NOT NULL,
    `total_amount` DECIMAL(10, 2) NOT NULL,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `updated_at` DATETIME(3) NOT NULL,

    UNIQUE INDEX `orders_draft_id_key`(`draft_id`),
    PRIMARY KEY (`order_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `order_items` (
    `order_item_id` VARCHAR(191) NOT NULL,
    `order_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `quantity` INTEGER NOT NULL,
    `unit_price` DECIMAL(10, 2) NOT NULL,
    `line_total` DECIMAL(10, 2) NOT NULL,

    PRIMARY KEY (`order_item_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `sales_analytics` (
    `analytics_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `total_revenue` DECIMAL(12, 2) NOT NULL,
    `total_orders` INTEGER NOT NULL,
    `period_start` DATETIME(3) NOT NULL,
    `period_end` DATETIME(3) NOT NULL,
    `computed_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

    PRIMARY KEY (`analytics_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `vendor_analytics` (
    `vendor_analytics_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `vendor_id` VARCHAR(191) NOT NULL,
    `avg_cost_score` DECIMAL(5, 2) NOT NULL,
    `avg_quality_score` DECIMAL(5, 2) NOT NULL,
    `avg_delivery_score` DECIMAL(5, 2) NOT NULL,
    `composite_score` DECIMAL(5, 2) NOT NULL,
    `reported_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

    PRIMARY KEY (`vendor_analytics_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `product_performance` (
    `performance_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `total_units_sold` INTEGER NOT NULL,
    `total_revenue` DECIMAL(12, 2) NOT NULL,
    `performance_tag` ENUM('TOP_SELLER', 'UNDERPERFORMER', 'AVERAGE') NOT NULL,
    `period_start` DATETIME(3) NOT NULL,
    `period_end` DATETIME(3) NOT NULL,

    PRIMARY KEY (`performance_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `marketing_requests` (
    `request_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `campaign_type` VARCHAR(191) NOT NULL,
    `additional_instructions` TEXT NULL,
    `requested_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `status` ENUM('PENDING', 'PROCESSING', 'COMPLETED', 'FAILED') NOT NULL,

    PRIMARY KEY (`request_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `marketing_content` (
    `content_id` VARCHAR(191) NOT NULL,
    `request_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `content_type` ENUM('IMAGE', 'CAPTION', 'BOTH') NOT NULL,
    `caption_text` TEXT NULL,
    `image_url` VARCHAR(191) NULL,
    `variations` JSON NULL,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `is_deleted` BOOLEAN NOT NULL DEFAULT false,

    PRIMARY KEY (`content_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `bundles` (
    `bundle_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `bundle_name` VARCHAR(191) NOT NULL,
    `bundle_price` DECIMAL(10, 2) NOT NULL,
    `is_active` BOOLEAN NOT NULL DEFAULT true,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `source` ENUM('AI_GENERATED', 'MANUAL') NOT NULL,

    PRIMARY KEY (`bundle_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `bundle_items` (
    `bundle_item_id` VARCHAR(191) NOT NULL,
    `bundle_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `quantity` INTEGER NOT NULL,

    PRIMARY KEY (`bundle_item_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `promotion_suggestions` (
    `suggestion_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `suggestion_type` ENUM('DISCOUNT', 'BUNDLE', 'CLEARANCE') NOT NULL,
    `suggested_discount` DECIMAL(5, 2) NOT NULL,
    `rationale` TEXT NOT NULL,
    `generated_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `is_acted_upon` BOOLEAN NOT NULL DEFAULT false,

    PRIMARY KEY (`suggestion_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `forecast_models` (
    `model_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `model_parameters` JSON NOT NULL,
    `trained_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `data_points_used` INTEGER NOT NULL,
    `is_stale` BOOLEAN NOT NULL DEFAULT false,
    `model_file_path` VARCHAR(191) NOT NULL,

    UNIQUE INDEX `forecast_models_product_id_key`(`product_id`),
    PRIMARY KEY (`model_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `forecast_results` (
    `result_id` VARCHAR(191) NOT NULL,
    `model_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `forecast_period` VARCHAR(191) NOT NULL,
    `predicted_demand` DECIMAL(10, 2) NOT NULL,
    `generated_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

    PRIMARY KEY (`result_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `restocking_recommendations` (
    `recommendation_id` VARCHAR(191) NOT NULL,
    `retailer_id` VARCHAR(191) NOT NULL,
    `product_id` VARCHAR(191) NOT NULL,
    `vendor_id` VARCHAR(191) NOT NULL,
    `suggested_quantity` INTEGER NOT NULL,
    `suggested_timing` VARCHAR(191) NOT NULL,
    `justification` TEXT NOT NULL,
    `generated_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

    PRIMARY KEY (`recommendation_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- AddForeignKey
ALTER TABLE `admins` ADD CONSTRAINT `admins_user_id_fkey` FOREIGN KEY (`user_id`) REFERENCES `users`(`user_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `retailers` ADD CONSTRAINT `retailers_user_id_fkey` FOREIGN KEY (`user_id`) REFERENCES `users`(`user_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `otp_verifications` ADD CONSTRAINT `otp_verifications_user_id_fkey` FOREIGN KEY (`user_id`) REFERENCES `users`(`user_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `auth_sessions` ADD CONSTRAINT `auth_sessions_user_id_fkey` FOREIGN KEY (`user_id`) REFERENCES `users`(`user_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `retailer_profiles` ADD CONSTRAINT `retailer_profiles_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `ai_knowledge_base` ADD CONSTRAINT `ai_knowledge_base_updated_by_fkey` FOREIGN KEY (`updated_by`) REFERENCES `users`(`user_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `knowledge_base_entries` ADD CONSTRAINT `knowledge_base_entries_knowledge_base_id_fkey` FOREIGN KEY (`knowledge_base_id`) REFERENCES `ai_knowledge_base`(`knowledge_base_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `shops` ADD CONSTRAINT `shops_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `vendors` ADD CONSTRAINT `vendors_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `vendor_products` ADD CONSTRAINT `vendor_products_vendor_id_fkey` FOREIGN KEY (`vendor_id`) REFERENCES `vendors`(`vendor_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `vendor_products` ADD CONSTRAINT `vendor_products_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `vendor_evaluation_configs` ADD CONSTRAINT `vendor_evaluation_configs_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `vendor_recommendations` ADD CONSTRAINT `vendor_recommendations_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `vendor_recommendations` ADD CONSTRAINT `vendor_recommendations_vendor_id_fkey` FOREIGN KEY (`vendor_id`) REFERENCES `vendors`(`vendor_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `vendor_recommendations` ADD CONSTRAINT `vendor_recommendations_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `vendor_recommendations` ADD CONSTRAINT `vendor_recommendations_overridden_vendor_id_fkey` FOREIGN KEY (`overridden_vendor_id`) REFERENCES `vendors`(`vendor_id`) ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `products` ADD CONSTRAINT `products_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `product_keyword_mappings` ADD CONSTRAINT `product_keyword_mappings_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `product_keyword_mappings` ADD CONSTRAINT `product_keyword_mappings_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `product_vector_indexes` ADD CONSTRAINT `product_vector_indexes_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `stock_ledger` ADD CONSTRAINT `stock_ledger_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `stock_ledger` ADD CONSTRAINT `stock_ledger_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `notifications` ADD CONSTRAINT `notifications_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `notifications` ADD CONSTRAINT `notifications_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `customers` ADD CONSTRAINT `customers_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `agent_sessions` ADD CONSTRAINT `agent_sessions_customer_id_fkey` FOREIGN KEY (`customer_id`) REFERENCES `customers`(`customer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `agent_sessions` ADD CONSTRAINT `agent_sessions_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `conversation_logs` ADD CONSTRAINT `conversation_logs_session_id_fkey` FOREIGN KEY (`session_id`) REFERENCES `agent_sessions`(`session_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `conversation_logs` ADD CONSTRAINT `conversation_logs_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `message_events` ADD CONSTRAINT `message_events_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `channel_connectors` ADD CONSTRAINT `channel_connectors_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `ai_agent_configs` ADD CONSTRAINT `ai_agent_configs_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `draft_orders` ADD CONSTRAINT `draft_orders_session_id_fkey` FOREIGN KEY (`session_id`) REFERENCES `agent_sessions`(`session_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `draft_orders` ADD CONSTRAINT `draft_orders_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `draft_orders` ADD CONSTRAINT `draft_orders_customer_id_fkey` FOREIGN KEY (`customer_id`) REFERENCES `customers`(`customer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `orders` ADD CONSTRAINT `orders_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `orders` ADD CONSTRAINT `orders_customer_id_fkey` FOREIGN KEY (`customer_id`) REFERENCES `customers`(`customer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `orders` ADD CONSTRAINT `orders_session_id_fkey` FOREIGN KEY (`session_id`) REFERENCES `agent_sessions`(`session_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `orders` ADD CONSTRAINT `orders_draft_id_fkey` FOREIGN KEY (`draft_id`) REFERENCES `draft_orders`(`draft_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `order_items` ADD CONSTRAINT `order_items_order_id_fkey` FOREIGN KEY (`order_id`) REFERENCES `orders`(`order_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `order_items` ADD CONSTRAINT `order_items_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `sales_analytics` ADD CONSTRAINT `sales_analytics_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `vendor_analytics` ADD CONSTRAINT `vendor_analytics_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `vendor_analytics` ADD CONSTRAINT `vendor_analytics_vendor_id_fkey` FOREIGN KEY (`vendor_id`) REFERENCES `vendors`(`vendor_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `product_performance` ADD CONSTRAINT `product_performance_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `product_performance` ADD CONSTRAINT `product_performance_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `marketing_requests` ADD CONSTRAINT `marketing_requests_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `marketing_requests` ADD CONSTRAINT `marketing_requests_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `marketing_content` ADD CONSTRAINT `marketing_content_request_id_fkey` FOREIGN KEY (`request_id`) REFERENCES `marketing_requests`(`request_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `marketing_content` ADD CONSTRAINT `marketing_content_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `marketing_content` ADD CONSTRAINT `marketing_content_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `bundles` ADD CONSTRAINT `bundles_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `bundle_items` ADD CONSTRAINT `bundle_items_bundle_id_fkey` FOREIGN KEY (`bundle_id`) REFERENCES `bundles`(`bundle_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `bundle_items` ADD CONSTRAINT `bundle_items_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `promotion_suggestions` ADD CONSTRAINT `promotion_suggestions_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `promotion_suggestions` ADD CONSTRAINT `promotion_suggestions_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `forecast_models` ADD CONSTRAINT `forecast_models_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `forecast_models` ADD CONSTRAINT `forecast_models_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `forecast_results` ADD CONSTRAINT `forecast_results_model_id_fkey` FOREIGN KEY (`model_id`) REFERENCES `forecast_models`(`model_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `forecast_results` ADD CONSTRAINT `forecast_results_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `forecast_results` ADD CONSTRAINT `forecast_results_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `restocking_recommendations` ADD CONSTRAINT `restocking_recommendations_retailer_id_fkey` FOREIGN KEY (`retailer_id`) REFERENCES `retailers`(`retailer_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `restocking_recommendations` ADD CONSTRAINT `restocking_recommendations_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `restocking_recommendations` ADD CONSTRAINT `restocking_recommendations_vendor_id_fkey` FOREIGN KEY (`vendor_id`) REFERENCES `vendors`(`vendor_id`) ON DELETE RESTRICT ON UPDATE CASCADE;
