-- DropForeignKey
ALTER TABLE `marketing_content` DROP FOREIGN KEY `marketing_content_product_id_fkey`;

-- DropForeignKey
ALTER TABLE `marketing_requests` DROP FOREIGN KEY `marketing_requests_product_id_fkey`;

-- AlterTable
ALTER TABLE `marketing_content` ADD COLUMN `bundle_id` VARCHAR(191) NULL,
    MODIFY `product_id` VARCHAR(191) NULL;

-- AlterTable
ALTER TABLE `marketing_requests` ADD COLUMN `bundle_id` VARCHAR(191) NULL,
    MODIFY `product_id` VARCHAR(191) NULL;

-- CreateIndex
CREATE INDEX `marketing_content_bundle_id_fkey` ON `marketing_content`(`bundle_id`);

-- CreateIndex
CREATE INDEX `marketing_requests_bundle_id_fkey` ON `marketing_requests`(`bundle_id`);

-- AddForeignKey
ALTER TABLE `marketing_requests` ADD CONSTRAINT `marketing_requests_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `marketing_requests` ADD CONSTRAINT `marketing_requests_bundle_id_fkey` FOREIGN KEY (`bundle_id`) REFERENCES `bundles`(`bundle_id`) ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `marketing_content` ADD CONSTRAINT `marketing_content_product_id_fkey` FOREIGN KEY (`product_id`) REFERENCES `products`(`product_id`) ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `marketing_content` ADD CONSTRAINT `marketing_content_bundle_id_fkey` FOREIGN KEY (`bundle_id`) REFERENCES `bundles`(`bundle_id`) ON DELETE SET NULL ON UPDATE CASCADE;

