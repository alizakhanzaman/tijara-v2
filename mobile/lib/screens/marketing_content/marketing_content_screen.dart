import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/instagram_story.dart';
import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/marketing_image.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';

/// Module 7 — view one generated piece of marketing content: the caption
/// variations (selectable + copyable) and the promotional image variants, with
/// soft-delete.
part 'parts/cards.dart';
part 'parts/layout.dart';
part 'parts/share_action.dart';

/// Module 7 — one generated marketing item: images (download, Instagram Story,
/// WhatsApp Status) and captions (edit, copy, share). When both kinds exist
/// they sit in **Images · Captions** tabs under a summary header.
class MarketingContentScreen extends StatefulWidget {
  const MarketingContentScreen({super.key, required this.contentId});
  final String contentId;

  @override
  State<MarketingContentScreen> createState() => _MarketingContentScreenState();
}

class _MarketingContentScreenState extends State<MarketingContentScreen> {
  Map<String, dynamic>? _content;
  bool _loading = true;
  bool _deleting = false;
  bool _savingCaption = false;
  int? _downloadingVariant; // index of the image currently being downloaded
  // Key of the share action currently preparing ('<variant>:<target>' or
  // 'caption:<index>'), so only the tapped button shows a spinner.
  String? _busyShareKey;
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
      final c = await marketingService.getContent(widget.contentId);
      setState(() {
        _content = c;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  List<String> get _captions {
    final v = _content?['variations'];
    final caps = (v is Map ? v['captions'] : null) as List?;
    if (caps != null) return caps.map((e) => e.toString()).toList();
    final single = _content?['caption_text']?.toString();
    return single != null && single.isNotEmpty ? [single] : const [];
  }

  List<String> get _images {
    final v = _content?['variations'];
    final imgs = (v is Map ? v['images'] : null) as List?;
    if (imgs != null) return imgs.map((e) => e.toString()).toList();
    final single = _content?['image_url']?.toString();
    return single != null && single.isNotEmpty ? [single] : const [];
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showSuccessSnack(context, 'Caption copied');
  }

  /// Module 7 FE-3 — edit a caption variation's text before saving/using it.
  Future<void> _editCaption(int index, String current) async {
    final controller = TextEditingController(text: current);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit caption ${index + 1}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          maxLength: 2000,
          decoration: const InputDecoration(hintText: 'Caption text'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty || result == current) return;

    setState(() => _savingCaption = true);
    try {
      final updated = await marketingService.updateCaption(
        id: widget.contentId,
        variationIndex: index,
        captionText: result,
      );
      if (!mounted) return;
      setState(() {
        _content = updated;
        _savingCaption = false;
      });
      showSuccessCheck(context, message: 'Caption saved');
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingCaption = false);
      showErrorSnack(context, e);
    }
  }

  /// Module 7 FE-4 — download an image variant and save it to the device gallery.
  Future<void> _downloadImage(int variant) async {
    setState(() => _downloadingVariant = variant);
    try {
      final bytes = await marketingService.downloadImageBytes(
        id: widget.contentId,
        variant: variant,
      );
      await Gal.putImageBytes(
        Uint8List.fromList(bytes),
        name: 'tijara-promo-${widget.contentId.substring(0, 8)}-${variant + 1}',
      );
      if (!mounted) return;
      showSuccessSnack(context, 'Image saved to gallery');
    } on GalException catch (e) {
      if (mounted) {
        showErrorSnack(context, 'Could not save image: ${e.type.message}');
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _downloadingVariant = null);
    }
  }

  /// The primary caption, attached as the message when sharing (e.g. the
  /// WhatsApp Status text). Null when this content is image-only.
  String? get _primaryCaption {
    final caps = _captions;
    return caps.isNotEmpty ? caps.first : null;
  }

  /// iPad requires an anchor rect for the share popover; harmless elsewhere.
  Rect? get _shareOrigin {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Share an image variant. Downloads the same bytes as the Download action and
  /// writes a temp PNG, then:
  ///   • Instagram Story → hands off to Instagram's native ADD_TO_STORY composer
  ///     (via [InstagramStory]), falling back to the generic OS share sheet when
  ///     Instagram isn't installed / the native call fails / the App ID is
  ///     unconfigured.
  ///   • WhatsApp Status → the generic OS share sheet with the caption attached
  ///     (Status has no public intent — this is the reliable path).
  Future<void> _shareImage(int variant, _ShareTarget target) async {
    if (_busyShareKey != null) return;
    final key = '$variant:${target.name}';
    setState(() => _busyShareKey = key);
    try {
      final bytes = await marketingService.downloadImageBytes(
        id: widget.contentId,
        variant: variant,
      );
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/tijara-promo-${widget.contentId.substring(0, 8)}-${variant + 1}.png',
      );
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;

      // Instagram Stories: try the native ADD_TO_STORY hand-off first (opens the
      // story composer directly with the image). Fall through to the OS share
      // sheet if Instagram isn't installed, the native call fails, or the App ID
      // isn't configured.
      if (target == _ShareTarget.instagramStory) {
        final appId = await configService.facebookAppId();
        if (appId != null &&
            await InstagramStory.share(imagePath: file.path, appId: appId)) {
          return; // handed off to Instagram's story composer
        }
      }

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          // WhatsApp Status shows the text as the photo caption; Instagram
          // Stories ignore it, so we only attach it there.
          text: target == _ShareTarget.whatsappStatus ? _primaryCaption : null,
          subject: 'Tijara promo',
          sharePositionOrigin: _shareOrigin,
        ),
      );
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busyShareKey = null);
    }
  }

  /// Share a caption's text through the native share sheet (e.g. post as a
  /// WhatsApp text Status). Preserves the separate copy-to-clipboard action.
  Future<void> _shareCaption(int index, String caption) async {
    if (_busyShareKey != null) return;
    setState(() => _busyShareKey = 'caption:$index');
    try {
      await SharePlus.instance.share(
        ShareParams(text: caption, sharePositionOrigin: _shareOrigin),
      );
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busyShareKey = null);
    }
  }

  Future<void> _confirmDelete() async {
    final c = context.colors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: c.dangerSurface,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.delete_outline_rounded, color: c.danger, size: 26),
        ),
        title: const Text('Delete content?'),
        content: const Text(
          'This removes the generated captions and image from your library. '
          'This can’t be undone.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          AppButton(
            label: 'Delete',
            kind: AppButtonKind.destructive,
            expand: false,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _deleting = true);
    try {
      await marketingService.deleteContent(widget.contentId);
      if (mounted) {
        showSuccessSnack(context, 'Content deleted');
        context.pop(true); // signal the caller to refresh
      }
    } catch (e) {
      if (mounted) {
        setState(() => _deleting = false);
        showErrorSnack(context, e);
      }
    }
  }


  @override
  Widget build(BuildContext context) => _layout(context);
}
