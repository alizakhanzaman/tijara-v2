part of '../onboarding_wizard_screen.dart';

/// Circular accent swatch; the null colour renders an "Auto/Default" chip.
class _WizardSwatch extends StatelessWidget {
  const _WizardSwatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final Color? color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: color ?? c.surfaceMuted,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? c.brand : c.border,
            width: selected ? 3 : 1,
          ),
        ),
        alignment: Alignment.center,
        child: color == null
            ? Text(
                'Auto',
                style: AppTypography.labelSmall.copyWith(
                  color: c.textSecondary,
                  fontSize: 10,
                ),
              )
            : selected
            ? Icon(
                Icons.check_rounded,
                color: AppColorsX.onColor(color!),
                size: 22,
              )
            : null,
      ),
    );
  }
}
