part of '../shop_screen.dart';

/// Logo picker + storefront header.
extension _ShopSections on _ShopScreenState {
  Widget _logoSection(BuildContext context) {
    final c = context.colors;
    Widget broken() => Center(
      child: Icon(Icons.broken_image_outlined, color: c.textTertiary, size: 34),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pick or take a photo of your shop logo.',
          style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: AppSpacing.md),
        ClipRRect(
          borderRadius: AppRadius.mdAll,
          child: Container(
            height: _hasLogo ? 150 : 110,
            width: double.infinity,
            color: c.surfaceMuted,
            child: _pickedLogoPath != null
                ? Image.file(
                    File(_pickedLogoPath!),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => broken(),
                  )
                : (_logoUrl ?? '').trim().isNotEmpty
                ? Image.network(
                    AppConfig.absoluteUrl(_logoUrl!),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => broken(),
                  )
                : Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.image_outlined,
                          color: c.textTertiary,
                          size: 28,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'No logo yet',
                          style: AppTypography.bodySmall.copyWith(
                            color: c.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (_hasLogo)
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: _uploadingLogo ? 'Uploading…' : 'Replace logo',
                  icon: Icons.photo_camera_outlined,
                  kind: AppButtonKind.secondary,
                  loading: _uploadingLogo,
                  onPressed: (_uploadingLogo || _removingLogo)
                      ? null
                      : _pickLogo,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _removingLogo
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: AppSpacing.md),
                      child: SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : TextButton.icon(
                      onPressed: _uploadingLogo ? null : _removeLogo,
                      style: TextButton.styleFrom(foregroundColor: c.danger),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Remove'),
                    ),
            ],
          )
        else
          AppButton(
            label: 'Upload logo',
            icon: Icons.photo_camera_outlined,
            kind: AppButtonKind.secondary,
            loading: _uploadingLogo,
            onPressed: _uploadingLogo ? null : _pickLogo,
          ),
      ],
    );
  }

  Widget _shopHeader(BuildContext context) {
    final c = context.colors;
    final name = _shopName.text.trim();
    return AppCard(
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: c.brandSurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: _pickedLogoPath != null
                ? Image.file(
                    File(_pickedLogoPath!),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        Icon(Icons.storefront_rounded, color: c.brand),
                  )
                : (_logoUrl ?? '').trim().isNotEmpty
                ? Image.network(
                    AppConfig.absoluteUrl(_logoUrl!),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        Icon(Icons.storefront_rounded, color: c.brand),
                  )
                : Icon(Icons.storefront_rounded, color: c.brand, size: 28),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Your shop' : name,
                  style: AppTypography.titleMedium.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _exists
                      ? 'This is how customers see your storefront'
                      : 'Not published yet',
                  style: AppTypography.bodySmall.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
