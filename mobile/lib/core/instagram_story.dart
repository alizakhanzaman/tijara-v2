import 'package:flutter/services.dart';

/// Hands a promotional image to Instagram's native "Add to Story" flow via a
/// platform channel — Android's `com.instagram.share.ADD_TO_STORY` intent and
/// iOS's `instagram-stories://share` pasteboard hand-off. This opens Instagram's
/// story composer with the image pre-loaded, instead of the generic OS share
/// sheet.
///
/// [share] returns true only when Instagram accepted the hand-off. It returns
/// false (never throws) when Instagram isn't installed, the native call fails,
/// or the platform has no handler — so callers can cleanly fall back to the
/// generic OS share sheet.
class InstagramStory {
  const InstagramStory._();

  static const MethodChannel _channel = MethodChannel(
    'com.tijara.tijara_mobile/instagram_story',
  );

  /// [imagePath] is a local PNG file path; [appId] is the app's public Facebook
  /// App ID (required by Instagram as `source_application`).
  static Future<bool> share({
    required String imagePath,
    required String appId,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('shareToStory', {
        'imagePath': imagePath,
        'appId': appId,
      });
      return ok ?? false;
    } on PlatformException {
      // not_installed / file_missing / error — fall back to the OS share sheet.
      return false;
    } on MissingPluginException {
      // Platform without a native handler (web/desktop) — fall back.
      return false;
    }
  }
}
