import 'package:flutter/material.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

/// Module 5 (self-service channels) — a retailer connects their own WhatsApp /
/// Instagram so the AI agent can handle their DMs.
class ConnectChannelsScreen extends StatefulWidget {
  const ConnectChannelsScreen({super.key});

  @override
  State<ConnectChannelsScreen> createState() => _ConnectChannelsScreenState();
}

class _ConnectChannelsScreenState extends State<ConnectChannelsScreen> {
  List<Map<String, dynamic>> _channels = [];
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
      final c = await channelService.list();
      if (!mounted) return;
      setState(() {
        _channels = c;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Map<String, dynamic>? _connectorFor(String platform) {
    for (final c in _channels) {
      if ((c['platform']?.toString() ?? '') == platform) return c;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Connect channels')),
      body: _loading
          ? const _ChannelsSkeleton()
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : AppRefresh(
              onRefresh: _load,
              child: ListView(
                padding: AppSpacing.screen,
                children: [
                  const InfoBanner(
                    tone: PillTone.info,
                    message:
                        'Connect your business WhatsApp and/or Instagram so the '
                        'AI agent replies to customers automatically. Values below '
                        'come from your Meta for Developers app dashboard.',
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _ChannelCard(
                    platform: 'WHATSAPP',
                    title: 'WhatsApp Business',
                    icon: Icons.chat_rounded,
                    connector: _connectorFor('WHATSAPP'),
                    onChanged: _load,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _ChannelCard(
                    platform: 'INSTAGRAM',
                    title: 'Instagram',
                    icon: Icons.camera_alt_rounded,
                    connector: _connectorFor('INSTAGRAM'),
                    onChanged: _load,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
              ),
            ),
    );
  }
}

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

/// The platform-specific connect form. Each field carries "where to find this"
/// guidance so a non-developer retailer can fill it from the Meta dashboard.
class _ConnectForm extends StatefulWidget {
  const _ConnectForm({
    required this.platform,
    required this.title,
    required this.onConnected,
  });
  final String platform;
  final String title;
  final Future<void> Function() onConnected;

  @override
  State<_ConnectForm> createState() => _ConnectFormState();
}

class _ConnectFormState extends State<_ConnectForm> {
  final _idCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();
  final _verifyCtrl = TextEditingController();
  final _appSecretCtrl = TextEditingController();
  final _extraCtrl = TextEditingController(); // business_account_id / page_id
  bool _submitting = false;
  String? _inlineError;

  bool get _isWhatsapp => widget.platform == 'WHATSAPP';

  @override
  void dispose() {
    for (final c in [
      _idCtrl,
      _tokenCtrl,
      _verifyCtrl,
      _appSecretCtrl,
      _extraCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _inlineError = null;
    });
    try {
      final body = <String, dynamic>{
        'platform': widget.platform,
        'access_token': _tokenCtrl.text.trim(),
        'verify_token': _verifyCtrl.text.trim(),
        if (_appSecretCtrl.text.trim().isNotEmpty)
          'app_secret': _appSecretCtrl.text.trim(),
      };
      if (_isWhatsapp) {
        body['phone_number_id'] = _idCtrl.text.trim();
        if (_extraCtrl.text.trim().isNotEmpty) {
          body['business_account_id'] = _extraCtrl.text.trim();
        }
      } else {
        body['instagram_business_account_id'] = _idCtrl.text.trim();
        if (_extraCtrl.text.trim().isNotEmpty) {
          body['page_id'] = _extraCtrl.text.trim();
        }
      }
      await channelService.connect(body);
      await widget.onConnected();
      if (mounted) showSuccessSnack(context, '${widget.title} connected');
    } catch (e) {
      // Show Meta's specific rejection inline (e.g. "Invalid access token").
      if (mounted) setState(() => _inlineError = errorText(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _field(
          _idCtrl,
          _isWhatsapp ? 'Phone number ID' : 'Instagram business account ID',
          _isWhatsapp
              ? 'Meta for Developers → your app → WhatsApp → API Setup, the '
                    '"Phone number ID" (a long number like 1193871713817135).'
              : 'The 17-digit IG business account ID (starts 17841…), from your '
                    'app\'s Instagram/Messenger setup.',
        ),
        _field(
          _tokenCtrl,
          'Access token',
          _isWhatsapp
              ? 'WhatsApp → API Setup (temporary token), or a permanent System '
                    'User token from Business Settings → Users → System Users.'
              : 'A permanent Page access token for the Facebook Page linked to '
                    'your Instagram professional account.',
          obscure: true,
        ),
        _field(
          _verifyCtrl,
          'Verify token',
          'Any secret phrase you choose. Enter the SAME value in your app\'s '
              'Webhook "Verify token" field when subscribing.',
        ),
        _field(
          _appSecretCtrl,
          'App secret (optional)',
          'Meta app → Settings → Basic → "App secret". Lets us confirm incoming '
              'messages really came from Meta. Recommended.',
          obscure: true,
        ),
        _field(
          _extraCtrl,
          _isWhatsapp
              ? 'WhatsApp Business Account ID (optional)'
              : 'Facebook Page ID (optional)',
          _isWhatsapp
              ? 'WhatsApp → API Setup, the "WhatsApp Business Account ID".'
              : 'The Facebook Page ID linked to your IG account — needed so the '
                    'agent can send replies.',
        ),
        if (_inlineError != null) ...[
          const SizedBox(height: AppSpacing.xs),
          InfoBanner(tone: PillTone.danger, message: _inlineError!),
          const SizedBox(height: AppSpacing.sm),
        ],
        const SizedBox(height: AppSpacing.sm),
        AppButton(
          label: _submitting ? 'Validating with Meta…' : 'Connect',
          icon: Icons.link_rounded,
          loading: _submitting,
          onPressed: _submitting ? null : _submit,
        ),
      ],
    );
  }

  Widget _field(
    TextEditingController c,
    String label,
    String help, {
    bool obscure = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: TextField(
        controller: c,
        obscureText: obscure,
        decoration: InputDecoration(
          labelText: label,
          helperText: help,
          helperMaxLines: 4,
        ),
      ),
    );
  }
}

class _ChannelsSkeleton extends StatelessWidget {
  const _ChannelsSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: const [
        Skeleton(height: 60, radius: 12),
        SizedBox(height: AppSpacing.lg),
        Skeleton(height: 220, radius: 16),
        SizedBox(height: AppSpacing.md),
        Skeleton(height: 220, radius: 16),
      ],
    );
  }
}
