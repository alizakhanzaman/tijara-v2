import 'package:flutter/material.dart';

import '../core/api_exception.dart';
import '../theme/app_colors.dart';
import '../theme/app_colors_x.dart';

/// Turns any thrown error into a readable string (ApiException already is).
String errorText(Object error) =>
    error is ApiException ? error.message : 'Unexpected error: $error';

void _snack(BuildContext context, String message, Color bg, IconData icon) {
  final fg = AppColorsX.onColor(bg);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(icon, color: fg, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message, style: TextStyle(color: fg)),
            ),
          ],
        ),
        backgroundColor: bg,
      ),
    );
}

void showErrorSnack(BuildContext context, Object error) => _snack(
  context,
  errorText(error),
  context.colors.danger,
  Icons.error_outline_rounded,
);

void showSuccessSnack(BuildContext context, String message) => _snack(
  context,
  message,
  context.colors.success,
  Icons.check_circle_outline_rounded,
);

/// Colour for an order/draft/session status badge (Modules 5/6).
Color statusColor(String? status) {
  switch (status?.toUpperCase()) {
    case 'CONFIRMED':
    case 'COMPLETED':
    case 'ACTIVE':
      return AppColors.success;
    case 'PENDING':
    case 'PROCESSING':
      return AppColors.warning;
    case 'CANCELLED':
    case 'REJECTED':
    case 'FAILED':
      return AppColors.error;
    case 'EXPIRED':
    case 'ABANDONED':
      return AppColors.textTertiary;
    default:
      return AppColors.info;
  }
}

/// A compact coloured status pill.
Widget statusBadge(String? status) {
  final s = (status ?? '—').toUpperCase();
  final c = statusColor(status);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: c.withValues(alpha: 0.5)),
    ),
    child: Text(
      s,
      style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w600),
    ),
  );
}

/// "Rs 1,234.50" from a string/num money value, with thousands grouping.
String money(dynamic raw) {
  final n = num.tryParse('${raw ?? ''}');
  if (n == null) return 'Rs 0';
  return 'Rs ${_group(n.toStringAsFixed(2))}';
}

/// Compact money for tight KPI tiles: "Rs 128.4k", "Rs 1.2M".
String moneyCompact(dynamic raw) {
  final n = num.tryParse('${raw ?? ''}');
  if (n == null) return 'Rs 0';
  final a = n.abs();
  if (a >= 1000000) return 'Rs ${(n / 1000000).toStringAsFixed(1)}M';
  if (a >= 1000) return 'Rs ${(n / 1000).toStringAsFixed(1)}k';
  return 'Rs ${n.toStringAsFixed(0)}';
}

/// Groups the integer part of a decimal string with commas (1234.50 → 1,234.50).
String _group(String value) {
  final parts = value.split('.');
  final intPart = parts[0];
  final neg = intPart.startsWith('-');
  final digits = neg ? intPart.substring(1) : intPart;
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  final grouped = '${neg ? '-' : ''}$buf';
  return parts.length > 1 ? '$grouped.${parts[1]}' : grouped;
}

/// Short local date-time, e.g. "2026-07-28 14:05". Falls back to the raw string.
String shortDateTime(dynamic raw) {
  final dt = DateTime.tryParse('${raw ?? ''}');
  if (dt == null) return '${raw ?? '—'}';
  final l = dt.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
}

/// Icon for a messaging platform / order origin.
IconData platformIcon(String? platform) {
  switch (platform?.toUpperCase()) {
    case 'INSTAGRAM':
      return Icons.camera_alt;
    case 'DIRECT': // manually logged walk-in / phone sale (Module 4 FE-6)
      return Icons.storefront;
    default:
      return Icons.chat;
  }
}

/// Coarse relative time, e.g. "just now", "5 min ago", "3 day(s) ago". Used for
/// "Last updated: X" labels (Module 9 forecast freshness).
String timeAgo(dynamic raw) {
  final dt = DateTime.tryParse('${raw ?? ''}');
  if (dt == null) return '—';
  final diff = DateTime.now().difference(dt.toLocal());
  if (diff.isNegative || diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} hour(s) ago';
  if (diff.inDays < 30) return '${diff.inDays} day(s) ago';
  if (diff.inDays < 365) return '${(diff.inDays / 30).floor()} month(s) ago';
  return '${(diff.inDays / 365).floor()} year(s) ago';
}
