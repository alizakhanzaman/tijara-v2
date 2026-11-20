part of '../marketing_content_screen.dart';

/// Image and caption cards (download / share / edit / copy actions).
extension _ContentCards on _MarketingContentScreenState {
  Widget _sectionTitle(String title, int count) =>
      SectionHeader('$title · $count');

  Widget _imageCard(int variant, String url) {
    final c = context.colors;
    final downloading = _downloadingVariant == variant;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: AppRadius.rLg),
              child: AspectRatio(
                aspectRatio: 1, // promo images are square (1080x1080)
                child: Container(
                  color: c.surfaceMuted,
                  child: MarketingImage(url: url, showUrlOnError: true),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Design ${variant + 1}',
                    style: AppTypography.labelMedium.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      // FE-4 — save to device gallery (distinct from share).
                      _ShareAction(
                        icon: Icons.download_rounded,
                        label: downloading ? 'Saving…' : 'Download',
                        loading: downloading,
                        onTap:
                            (_downloadingVariant != null ||
                                _busyShareKey != null)
                            ? null
                            : () => _downloadImage(variant),
                      ),
                      // One-tap native share → Instagram Story (image only).
                      _ShareAction(
                        icon: Icons.camera_alt_rounded,
                        label: 'Instagram Story',
                        accent: true,
                        loading: _busyShareKey == '$variant:instagramStory',
                        onTap:
                            (_busyShareKey != null ||
                                _downloadingVariant != null)
                            ? null
                            : () => _shareImage(
                                variant,
                                _ShareTarget.instagramStory,
                              ),
                      ),
                      // One-tap native share → WhatsApp Status (image + caption).
                      _ShareAction(
                        icon: Icons.chat_rounded,
                        label: 'WhatsApp Status',
                        accent: true,
                        loading: _busyShareKey == '$variant:whatsappStatus',
                        onTap:
                            (_busyShareKey != null ||
                                _downloadingVariant != null)
                            ? null
                            : () => _shareImage(
                                variant,
                                _ShareTarget.whatsappStatus,
                              ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _captionCard(int index, String caption) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              caption,
              style: AppTypography.bodyMedium.copyWith(
                color: c.textPrimary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Variation ${index + 1}',
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
            ),
            Wrap(
              spacing: AppSpacing.xs,
              children: [
                Wrap(
                  spacing: AppSpacing.xs,
                  children: [
                    TextButton.icon(
                      // FE-3 — edit the caption text before saving/using it.
                      onPressed: _savingCaption
                          ? null
                          : () => _editCaption(index, caption),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Edit'),
                    ),
                    TextButton.icon(
                      onPressed: () => _copy(caption),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copy'),
                    ),
                    // Native share of the caption text (e.g. WhatsApp text
                    // Status) — separate from copy-to-clipboard.
                    TextButton.icon(
                      onPressed: _busyShareKey != null
                          ? null
                          : () => _shareCaption(index, caption),
                      icon: _busyShareKey == 'caption:$index'
                          ? const SizedBox(
                              height: 16,
                              width: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.ios_share_rounded, size: 16),
                      label: const Text('Share'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
