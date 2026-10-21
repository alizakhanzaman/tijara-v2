-- AlterTable
ALTER TABLE `products` ADD COLUMN `is_variant_parent` BOOLEAN NOT NULL DEFAULT false,
    ADD COLUMN `parent_product_id` VARCHAR(191) NULL,
    ADD COLUMN `variant_attributes` JSON NULL,
    ADD COLUMN `variant_values` JSON NULL;

-- CreateIndex
CREATE INDEX `products_parent_product_id_idx` ON `products`(`parent_product_id`);

-- AddForeignKey
ALTER TABLE `products` ADD CONSTRAINT `products_parent_product_id_fkey` FOREIGN KEY (`parent_product_id`) REFERENCES `products`(`product_id`) ON DELETE SET NULL ON UPDATE CASCADE;

