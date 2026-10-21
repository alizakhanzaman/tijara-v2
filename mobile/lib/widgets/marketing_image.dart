import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/config.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_typography.dart';

/// Renders a Module 7 marketing image. Generated promotional images are now
/// **PNG** (composited from the real product photo, served from Cloudinary), so
/// the default path is `Image.network`. Legacy rows may still hold an **SVG**
/// URL, which `Image.network` can't display — those are fetched and handed to
/// `flutter_svg`. Either way a failed load shows a visible broken-image fallback
/// (with the URL when verifying), never a silent blank.
class MarketingImage extends StatefulWidget {
  const MarketingImage({
    super.key,
    required this.url,
    this.fit = BoxFit.contain,
    this.showUrlOnError = false,
  });

  /// Root-relative (`/uploads/...`) or absolute (Cloudinary) image URL.
  final String url;
  final BoxFit fit;
  final bool showUrlOnError;

  @override
  State<MarketingImage> createState() => _MarketingImageState();
}

class _MarketingImageState extends State<MarketingImage> {
  static final Dio _dio = Dio();

  String get _resolved => AppConfig.absoluteUrl(widget.url);
  bool get _isSvg => _resolved.toLowerCase().contains('.svg');

  Future<String>? _svg;

  @override
  void initState() {
    super.initState();
    if (_isSvg) _svg = _fetchSvg();
  }

  @override
  void didUpdateWidget(MarketingImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _svg = _isSvg ? _fetchSvg() : null;
  }

  Future<String> _fetchSvg() async {
    final res = await _dio.get<String>(
      _resolved,
      options: Options(responseType: ResponseType.plain),
    );
    return res.data ?? '';
  }

  @override
  Widget build(BuildContext context) {
    if (!_isSvg) {
      // PNG/JPEG (Cloudinary or local) — standard network image.
      return Image.network(
        _resolved,
        fit: widget.fit,
        loadingBuilder: (context, child, progress) =>
            progress == null ? child : _loading(),
        errorBuilder: (context, _, _) => _error(context),
      );
    }

    return FutureBuilder<String>(
      future: _svg,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return _loading();
        final data = snap.data;
        if (snap.hasError || data == null || data.isEmpty) {
          return _error(context);
        }
        try {
          return SvgPicture.string(data, fit: widget.fit);
        } catch (_) {
          return _error(context);
        }
      },
    );
  }

  Widget _loading() => const Center(
    child: SizedBox(
      height: 28,
      width: 28,
      child: CircularProgressIndicator(strokeWidth: 2),
    ),
  );

  Widget _error(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_outlined, color: c.textTertiary, size: 40),
          const SizedBox(height: 6),
          Text(
            'Image unavailable',
            style: AppTypography.labelSmall.copyWith(color: c.textSecondary),
          ),
          if (widget.showUrlOnError)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text(
                _resolved,
                textAlign: TextAlign.center,
                style: AppTypography.labelSmall.copyWith(
                  color: c.textTertiary,
                  fontSize: 10,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
