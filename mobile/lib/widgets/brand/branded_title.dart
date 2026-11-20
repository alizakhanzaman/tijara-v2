import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_colors_x.dart';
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
