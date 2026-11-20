part of '../connect_channels_screen.dart';

/// One channel card (status, connect / disconnect).
class _ChannelCard extends StatelessWidget {
  const _ChannelCard({
    required this.platform,
    required this.title,
    required this.icon,
    required this.connector,
    required this.onChanged,
  });

  final String platform;
  final String title;
  final IconData icon;
  final Map<String, dynamic>? connector;
  final Future<void> Function() onChanged;

  bool get _connected => connector?['is_connected'] == true;

  Future<void> _disconnect(BuildContext context) async {
    final c = context.colors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        icon: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: c.dangerSurface,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.link_off_rounded, color: c.danger, size: 26),
        ),
        title: Text('Disconnect $title?'),
        content: const Text(
          'The AI agent will stop receiving and replying to messages on this '
          'channel until you reconnect.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          AppButton(
            label: 'Disconnect',
            kind: AppButtonKind.destructive,
            expand: false,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await channelService.disconnect(connector!['connector_id'].toString());
      await onChanged();
      if (context.mounted) showSuccessSnack(context, '$title disconnected');
    } catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: c.brandSurface,
                  borderRadius: AppRadius.mdAll,
                ),
                child: Icon(icon, color: c.brand, size: 20),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  title,
                  style: AppTypography.titleMedium.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ),
              StatusPill(
                _connected ? 'Connected' : 'Not connected',
                tone: _connected ? PillTone.success : PillTone.neutral,
                dense: true,
              ),
            ],
          ),
          if (_connected) ...[
            const SizedBox(height: AppSpacing.md),
            _infoRow(
              context,
              Icons.tag_rounded,
              'ID',
              connector?['external_id']?.toString() ?? '—',
            ),
            _infoRow(
              context,
              Icons.schedule_rounded,
              'Connected',
              shortDateTime(connector?['last_connected_at']),
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton(
              label: 'Disconnect',
              icon: Icons.link_off_rounded,
              kind: AppButtonKind.destructive,
              onPressed: () => _disconnect(context),
            ),
          ] else ...[
            const SizedBox(height: AppSpacing.md),
            _ConnectForm(
              platform: platform,
              title: title,
              onConnected: onChanged,
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoRow(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Row(
        children: [
          Icon(icon, size: 15, color: c.textTertiary),
          const SizedBox(width: 6),
          Text(
            '$label  ',
            style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
          ),
          Expanded(
            child: Text(
              value,
              style: AppTypography.bodySmall.copyWith(color: c.textPrimary),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
