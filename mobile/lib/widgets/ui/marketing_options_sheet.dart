import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../helpers.dart';
import 'app_button.dart';
import 'select_pill.dart';

/// What the retailer picked in a [MarketingOptionsSheet].
class MarketingOptions {
  const MarketingOptions(
    this.campaignType,
    this.contentType,
    this.instructions,
  );

  /// Free-form campaign type sent to the backend (e.g. `sale`, `festive`).
  final String campaignType;

  /// `CAPTION` | `IMAGE` | `BOTH`.
  final String contentType;
  final String? instructions;
}

/// Bottom sheet: pick a campaign type + what to generate (caption / image /
/// both) + optional creative direction. Pops a [MarketingOptions].
///
/// Shared by the bundle promo ("Generate bundle promo") and the live-promotion
/// promo ("Generate promo content") flows, which used to carry two copies of
/// this sheet differing only in title, presets and hint. The "Generate" button
/// is pinned under the scrolling form so it is never below the fold.
class MarketingOptionsSheet extends StatefulWidget {
  const MarketingOptionsSheet({
    super.key,
    required this.title,
    required this.campaigns,
    this.instructionsHint,
  });

  final String title;

  /// (label, value) presets; a preset with an empty value means "Custom…".
  final List<(String, String)> campaigns;
  final String? instructionsHint;

  /// Presets for a saved bundle.
  static const bundleCampaigns = [
    ('Sale / Discount', 'sale'),
    ('Combo deal', 'bundle offer'),
    ('Festive / Eid', 'festive'),
    ('General', 'general'),
    ('Custom…', ''),
  ];

  /// Presets for a live (applied) promotion.
  static const promotionCampaigns = [
    ('Sale / Discount', 'sale'),
    ('Clearance', 'clearance'),
    ('Festive / Eid', 'festive'),
    ('General', 'general'),
    ('Custom…', ''),
  ];

  @override
  State<MarketingOptionsSheet> createState() => _MarketingOptionsSheetState();
}

class _MarketingOptionsSheetState extends State<MarketingOptionsSheet> {
  int _campaignIndex = 0;
  String _contentType = 'BOTH';
  final _custom = TextEditingController();
  final _instructions = TextEditingController();

  bool get _isCustom => widget.campaigns[_campaignIndex].$2.isEmpty;

  @override
  void dispose() {
    _custom.dispose();
    _instructions.dispose();
    super.dispose();
  }

  void _submit() {
    final campaign = _isCustom
        ? _custom.text.trim()
        : widget.campaigns[_campaignIndex].$2;
    if (campaign.isEmpty) {
      showErrorSnack(context, 'Enter a campaign type');
      return;
    }
    Navigator.pop(
      context,
      MarketingOptions(campaign, _contentType, _instructions.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.md,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    widget.title,
                    style: AppTypography.titleLarge.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Campaign type',
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      for (var i = 0; i < widget.campaigns.length; i++)
                        SelectPill(
                          label: widget.campaigns[i].$1,
                          selected: _campaignIndex == i,
                          onTap: () => setState(() => _campaignIndex = i),
                        ),
                    ],
                  ),
                  if (_isCustom)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.md),
                      child: TextField(
                        controller: _custom,
                        decoration: const InputDecoration(
                          labelText: 'Custom campaign type',
                        ),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Generate',
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'CAPTION', label: Text('Caption')),
                      ButtonSegment(value: 'IMAGE', label: Text('Image')),
                      ButtonSegment(value: 'BOTH', label: Text('Both')),
                    ],
                    selected: {_contentType},
                    onSelectionChanged: (s) =>
                        setState(() => _contentType = s.first),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  TextField(
                    controller: _instructions,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Creative direction (optional)',
                      hintText: widget.instructionsHint,
                      alignLabelWithHint: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: AppButton(
              label: 'Generate',
              icon: Icons.auto_awesome_rounded,
              onPressed: _submit,
            ),
          ),
        ],
      ),
    );
  }
}
