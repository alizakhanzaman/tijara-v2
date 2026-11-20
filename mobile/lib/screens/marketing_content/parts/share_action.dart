part of '../marketing_content_screen.dart';

/// Which target a one-tap image share is framed for. Instagram Story uses the
/// native ADD_TO_STORY intent (with an OS-share-sheet fallback); WhatsApp Status
/// uses the OS share sheet with the caption attached (it has no public intent).
enum _ShareTarget { instagramStory, whatsappStatus }

/// A compact outlined action button (icon + label) with a built-in loading
/// state, used for the image download + share actions.
class _ShareAction extends StatelessWidget {
  const _ShareAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.loading = false,
    this.accent = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool loading;

  /// Brand-tinted (used for the share targets, to set them apart from Download).
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final disabled = onTap == null;
    final fg = disabled
        ? c.textTertiary
        : accent
        ? c.brand
        : c.textSecondary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillAll,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.pillAll,
            border: Border.all(
              color: accent && !disabled
                  ? c.brand.withValues(alpha: 0.4)
                  : c.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              loading
                  ? SizedBox(
                      height: 15,
                      width: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: fg,
                      ),
                    )
                  : Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(label, style: AppTypography.labelMedium.copyWith(color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}
