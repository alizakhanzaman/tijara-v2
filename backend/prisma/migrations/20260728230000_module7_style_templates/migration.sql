-- CreateTable
CREATE TABLE `style_templates` (
    `style_id` VARCHAR(191) NOT NULL,
    `name` VARCHAR(191) NOT NULL,
    `style` VARCHAR(191) NOT NULL,
    `category` VARCHAR(191) NOT NULL,
    `event_season` VARCHAR(191) NOT NULL,
    `colors` JSON NOT NULL,
    `typography_notes` TEXT NOT NULL,
    `layout_notes` TEXT NOT NULL,
    `layout_key` VARCHAR(191) NOT NULL,
    `sample_image_url` VARCHAR(191) NULL,
    `is_active` BOOLEAN NOT NULL DEFAULT true,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

    INDEX `style_templates_category_idx`(`category`),
    INDEX `style_templates_event_season_idx`(`event_season`),
    PRIMARY KEY (`style_id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

