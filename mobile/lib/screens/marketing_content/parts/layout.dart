part of '../marketing_content_screen.dart';

/// Header + content. Images and captions get their own tabs when both exist;
/// otherwise a single list, as before.
extension _ContentLayout on _MarketingContentScreenState {
  PreferredSizeWidget _appBar() => AppBar(
    title: const Text('Marketing content'),
    actions: [
      if (_content != null)
        IconButton(
          tooltip: 'Delete',
          icon: _deleting
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: OnAppBar(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : const Icon(Icons.delete_outline_rounded),
          onPressed: _deleting ? null : _confirmDelete,
        ),
    ],
  );

  List<Widget> _imageTiles() => [
    for (final e in _images.asMap().entries)
      Entrance(index: e.key, child: _imageCard(e.key, e.value)),
  ];

  List<Widget> _captionTiles() => [
    for (final e in _captions.asMap().entries)
      Entrance(index: e.key, child: _captionCard(e.key, e.value)),
  ];

  Widget _layout(BuildContext context) {
    if (_loading || _error != null) {
      return Scaffold(
        appBar: _appBar(),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ErrorStateView(error: _error!, onRetry: _load),
      );
    }

    if (_images.isNotEmpty && _captions.isNotEmpty) {
      return TabbedDetailScaffold(
        appBar: _appBar(),
        header: _header(context),
        tabs: [
          DetailTab(
            label: 'Images (${_images.length})',
            icon: Icons.image_outlined,
            children: _imageTiles(),
          ),
          DetailTab(
            label: 'Captions (${_captions.length})',
            icon: Icons.notes_rounded,
            children: _captionTiles(),
          ),
        ],
      );
    }

    return Scaffold(
      appBar: _appBar(),
      body: ListView(
        padding: AppSpacing.screen,
        children: [
          _header(context),
          if (_images.isNotEmpty) ...[
            _sectionTitle('Promotional image', _images.length),
            ..._imageTiles(),
          ],
          if (_captions.isNotEmpty) ...[
            _sectionTitle('Captions', _captions.length),
            ..._captionTiles(),
          ],
          if (_images.isEmpty && _captions.isEmpty)
            AppCard(
              child: Text(
                'No content in this item.',
                style: AppTypography.bodyMedium.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
        ],
      ),
    );
  }

  /// Product / bundle name, campaign and request status.
  Widget _header(BuildContext context) {
    final c = context.colors;
    final campaign = (_content?['request'] as Map?)?['campaign_type']
        ?.toString();
    final productName = (_content?['product'] as Map?)?['product_name']
        ?.toString();
    final bundleName = (_content?['bundle'] as Map?)?['bundle_name']
        ?.toString();
    final title = productName ?? bundleName;
    final isBundle = productName == null && bundleName != null;
    final status = (_content?['request'] as Map?)?['status'] as String?;
    if (title == null && campaign == null) return const SizedBox.shrink();
    return SummaryHeaderCard(
      eyebrow: isBundle ? 'Bundle promo' : 'Marketing',
      title: title ?? 'Marketing content',
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: c.brandSurface,
          borderRadius: AppRadius.mdAll,
        ),
        child: Icon(
          isBundle ? Icons.widgets_outlined : Icons.auto_awesome_rounded,
          color: c.onBrandSurface,
        ),
      ),
      status: status != null ? StatusPill.forStatus(status, dense: true) : null,
      facts: [
        if (campaign != null) SummaryFact('Campaign', campaign),
        if (_images.isNotEmpty) SummaryFact('Images', '${_images.length}'),
        if (_captions.isNotEmpty)
          SummaryFact('Captions', '${_captions.length}'),
      ],
    );
  }
}
