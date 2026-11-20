import 'package:flutter/material.dart';

import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';

part 'parts/channel_card.dart';
part 'parts/connect_form.dart';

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
