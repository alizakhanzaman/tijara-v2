part of '../connect_channels_screen.dart';

/// Platform-specific connect form + skeleton.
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
