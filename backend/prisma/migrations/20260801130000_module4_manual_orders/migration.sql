-- DropForeignKey
ALTER TABLE `orders` DROP FOREIGN KEY `orders_customer_id_fkey`;

-- DropForeignKey
ALTER TABLE `orders` DROP FOREIGN KEY `orders_draft_id_fkey`;

-- DropForeignKey
ALTER TABLE `orders` DROP FOREIGN KEY `orders_session_id_fkey`;

-- AlterTable
ALTER TABLE `channel_connectors` MODIFY `platform` ENUM('WHATSAPP', 'INSTAGRAM', 'DIRECT') NOT NULL;

-- AlterTable
ALTER TABLE `customers` MODIFY `platform` ENUM('WHATSAPP', 'INSTAGRAM', 'DIRECT') NOT NULL;

-- AlterTable
ALTER TABLE `message_events` MODIFY `platform` ENUM('WHATSAPP', 'INSTAGRAM', 'DIRECT') NOT NULL;

-- AlterTable
ALTER TABLE `orders` MODIFY `customer_id` VARCHAR(191) NULL,
    MODIFY `session_id` VARCHAR(191) NULL,
    MODIFY `draft_id` VARCHAR(191) NULL,
    MODIFY `origin_channel` ENUM('WHATSAPP', 'INSTAGRAM', 'DIRECT') NOT NULL;

-- AddForeignKey
ALTER TABLE `orders` ADD CONSTRAINT `orders_customer_id_fkey` FOREIGN KEY (`customer_id`) REFERENCES `customers`(`customer_id`) ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `orders` ADD CONSTRAINT `orders_draft_id_fkey` FOREIGN KEY (`draft_id`) REFERENCES `draft_orders`(`draft_id`) ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `orders` ADD CONSTRAINT `orders_session_id_fkey` FOREIGN KEY (`session_id`) REFERENCES `agent_sessions`(`session_id`) ON DELETE SET NULL ON UPDATE CASCADE;

