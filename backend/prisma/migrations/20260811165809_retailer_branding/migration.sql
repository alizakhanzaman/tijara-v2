-- Retailer branding (Module 7): auto-applied to generated marketing images. Both
-- nullable so retailers without branding fall back to the default StyleTemplate
-- behaviour exactly as before.
ALTER TABLE `retailers` ADD COLUMN `brand_accent_color` VARCHAR(191) NULL;
ALTER TABLE `retailers` ADD COLUMN `brand_logo_url` VARCHAR(191) NULL;
