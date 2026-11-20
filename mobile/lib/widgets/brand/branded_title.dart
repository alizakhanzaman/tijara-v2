import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_typography.dart';
import 'tijara_mark.dart';

/// App-bar title for the main tabs (Catalog · Orders · Chats · More): the
/// Tarazu-T mark beside the screen name, so every tab carries the brand while
/// detail screens keep a plain bone bar.
class BrandedTitle extends StatelessWidget {
  const BrandedTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TijaraMark(
          size: 28,
          color: c.brand,
          accent: c.isDark ? AppColors.accent300 : AppColors.accent600,
        ),
        const SizedBox(width: 10),
        Flexible(child: Text(title, overflow: TextOverflow.ellipsis)),
      ],
    );
  }
}

/// App-bar title for DETAIL screens: a small-caps eyebrow saying what kind of
/// thing this is ("PRODUCT", "ORDER", "CONVERSATION") over its name in the
/// display face. One widget so every detail screen reads the same way.
class ContextTitle extends StatelessWidget {
  const ContextTitle({super.key, required this.eyebrow, required this.title});
  final String eyebrow;
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.eyebrow(color: c.brand, size: 10),
        ),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.headlineMedium.copyWith(
            color: c.textPrimary,
            fontSize: 19,
          ),
        ),
      ],
    );
  }
}
