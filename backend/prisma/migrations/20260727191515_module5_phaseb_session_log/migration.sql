-- AlterTable
ALTER TABLE `agent_sessions` ADD COLUMN `last_activity_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    ADD COLUMN `session_context` JSON NULL;

-- AlterTable
ALTER TABLE `conversation_logs` ADD COLUMN `source` ENUM('KNOWLEDGE_BASE', 'AI_AGENT', 'SYSTEM') NULL;

-- CreateIndex
CREATE UNIQUE INDEX `customers_retailer_platform_identifier_key` ON `customers`(`retailer_id`, `platform_identifier`, `platform`);

