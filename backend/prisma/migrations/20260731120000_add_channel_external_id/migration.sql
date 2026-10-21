-- AlterTable
ALTER TABLE `channel_connectors` ADD COLUMN `external_id` VARCHAR(191) NULL;

-- Backfill external_id from the JSON api_credentials of existing connectors so the
-- new indexed webhook lookup keeps resolving them (rows created before self-service
-- onboarding stored the identifier only inside api_credentials).
UPDATE `channel_connectors`
  SET `external_id` = JSON_UNQUOTE(JSON_EXTRACT(`api_credentials`, '$.phone_number_id'))
  WHERE `platform` = 'WHATSAPP' AND `external_id` IS NULL AND JSON_VALID(`api_credentials`);
UPDATE `channel_connectors`
  SET `external_id` = JSON_UNQUOTE(JSON_EXTRACT(`api_credentials`, '$.instagram_business_account_id'))
  WHERE `platform` = 'INSTAGRAM' AND `external_id` IS NULL AND JSON_VALID(`api_credentials`);

-- CreateIndex
CREATE UNIQUE INDEX `channel_connectors_platform_external_id_key` ON `channel_connectors`(`platform`, `external_id`);
