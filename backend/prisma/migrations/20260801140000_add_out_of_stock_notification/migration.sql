-- AlterTable
ALTER TABLE `notifications` MODIFY `notification_type` ENUM('LOW_STOCK', 'ORDER', 'SYSTEM', 'OUT_OF_STOCK') NOT NULL;

