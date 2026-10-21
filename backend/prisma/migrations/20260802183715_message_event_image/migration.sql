-- AlterTable
ALTER TABLE `message_events` ADD COLUMN `media_id` VARCHAR(191) NULL,
    ADD COLUMN `media_mime` VARCHAR(191) NULL,
    ADD COLUMN `media_url` TEXT NULL,
    ADD COLUMN `message_type` VARCHAR(191) NOT NULL DEFAULT 'text';

