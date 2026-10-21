import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/marketing_image.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

/// Module 7 — history of the retailer's marketing requests, newest first. Each
/// row shows a thumbnail (when an image was generated), the product + campaign,
/// and the request status. Tapping a completed request opens its content.
class MarketingHistoryScreen extends StatefulWidget {
  const MarketingHistoryScreen({super.key});

  @override
  State<MarketingHistoryScreen> createState() => _MarketingHistoryScreenState();
}

class _MarketingHistoryScreenState extends State<MarketingHistoryScreen> {
  List<Map<String, dynamic>> _requests = [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final requests = await marketingService.listRequests();
      setState(() {
        _requests = requests;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  /// The first (non-deleted) content row for a request, or null if none.
  Map<String, dynamic>? _firstContent(Map<String, dynamic> req) {
    final content = (req['content'] as List?) ?? const [];
    if (content.isEmpty) return null;
    return Map<String, dynamic>.from(content.first as Map);
  }

  Future<void> _openNew() async {
    final generated = await context.push('/marketing/new');
    if (generated != null) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI Marketing')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNew,
        icon: const Icon(Icons.auto_awesome_rounded),
        label: const Text('Generate'),
      ),
      body: _loading
          ? const SkeletonList(itemCount: 6)
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : AppRefresh(
              onRefresh: _load,
              child: _requests.isEmpty
                  ? EmptyState(
                      icon: Icons.auto_awesome_outlined,
                      title: 'No marketing content yet',
                      message:
                          'Generate AI captions and a promotional image for '
                          'one of your products.',
                      actionLabel: 'Generate content',
                      onAction: _openNew,
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        96,
                      ),
                      itemCount: _requests.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (_, i) =>
                          Entrance(index: i, child: _row(_requests[i])),
                    ),
            ),
    );
  }

  Widget _row(Map<String, dynamic> req) {
    final c = context.colors;
    final content = _firstContent(req);
    // A request targets either a product (Module 7) or a bundle (Module 8).
    final productName = (req['product'] as Map?)?['product_name']?.toString();
    final bundleName = (req['bundle'] as Map?)?['bundle_name']?.toString();
    final title = productName ?? bundleName ?? '—';
    final isBundle = productName == null && bundleName != null;
    final campaign = req['campaign_type']?.toString() ?? '';
    final contentType = content?['content_type']?.toString();
    final imageUrl = content?['image_url']?.toString();
    final captionPreview = content?['caption_text']?.toString();

    final metaParts = <String>[
      if (campaign.isNotEmpty) campaign,
      ?contentType,
      timeAgo(req['requested_at']),
    ];

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: content == null
          ? () => showErrorSnack(
              context,
              'This request produced no content (it failed).',
            )
          : () async {
              final deleted = await context.push(
                '/marketing/content/${content['content_id']}',
              );
              if (deleted != null) _load(); // refresh after a delete
            },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _thumb(context, imageUrl, contentType, isBundle),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (isBundle)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(
                          Icons.widgets_outlined,
                          size: 15,
                          color: c.accent,
                        ),
                      ),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.titleSmall.copyWith(
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    StatusPill.forStatus(req['status'] as String?, dense: true),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  metaParts.join(' · '),
                  style: AppTypography.labelSmall.copyWith(
                    color: c.textTertiary,
                  ),
                ),
                if (captionPreview != null && captionPreview.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    captionPreview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumb(
    BuildContext context,
    String? imageUrl,
    String? contentType,
    bool isBundle,
  ) {
    final c = context.colors;
    if (imageUrl != null && imageUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: AppRadius.mdAll,
        child: SizedBox(
          width: 52,
          height: 52,
          child: MarketingImage(url: imageUrl, fit: BoxFit.cover),
        ),
      );
    }
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: c.brandSurface,
        borderRadius: AppRadius.mdAll,
      ),
      child: Icon(
        contentType == 'CAPTION'
            ? Icons.text_fields_rounded
            : Icons.campaign_outlined,
        color: c.brand,
      ),
    );
  }
}
