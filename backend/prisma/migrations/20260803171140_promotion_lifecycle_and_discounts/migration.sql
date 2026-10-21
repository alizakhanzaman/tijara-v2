-- AlterTable
ALTER TABLE `marketing_content` ADD COLUMN `promotion_id` VARCHAR(191) NULL;

-- AlterTable
ALTER TABLE `marketing_requests` ADD COLUMN `promotion_id` VARCHAR(191) NULL;

-- AlterTable
ALTER TABLE `products` ADD COLUMN `discount_expires_at` DATETIME(3) NULL,
    ADD COLUMN `discount_percent` DECIMAL(5, 2) NULL,
    ADD COLUMN `discounted_price` DECIMAL(10, 2) NULL;

-- AlterTable
ALTER TABLE `promotion_suggestions` DROP COLUMN `is_acted_upon`,
    ADD COLUMN `applied_at` DATETIME(3) NULL,
    ADD COLUMN `discount_expires_at` DATETIME(3) NULL,
    ADD COLUMN `duration_days` INTEGER NULL,
    ADD COLUMN `ended_at` DATETIME(3) NULL,
    ADD COLUMN `status` ENUM('PENDING', 'APPLIED', 'DISMISSED', 'EXPIRED') NOT NULL DEFAULT 'PENDING';

-- CreateIndex
CREATE INDEX `marketing_content_promotion_id_fkey` ON `marketing_content`(`promotion_id`);

-- CreateIndex
CREATE INDEX `marketing_requests_promotion_id_fkey` ON `marketing_requests`(`promotion_id`);

-- AddForeignKey
ALTER TABLE `marketing_requests` ADD CONSTRAINT `marketing_requests_promotion_id_fkey` FOREIGN KEY (`promotion_id`) REFERENCES `promotion_suggestions`(`suggestion_id`) ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `marketing_content` ADD CONSTRAINT `marketing_content_promotion_id_fkey` FOREIGN KEY (`promotion_id`) REFERENCES `promotion_suggestions`(`suggestion_id`) ON DELETE SET NULL ON UPDATE CASCADE;

