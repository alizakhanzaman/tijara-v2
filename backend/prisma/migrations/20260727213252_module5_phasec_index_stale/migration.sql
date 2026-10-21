-- AlterTable
ALTER TABLE `product_vector_indexes` ADD COLUMN `is_stale` BOOLEAN NOT NULL DEFAULT false;

-- CreateIndex
CREATE INDEX `customers_retailer_id_fkey` ON `customers`(`retailer_id`);

