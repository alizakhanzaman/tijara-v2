import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let instagramChannelName = "com.tijara.tijara_mobile/instagram_story"
  private var instagramChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "InstagramStory") {
      let channel = FlutterMethodChannel(
        name: instagramChannelName,
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        self?.handleInstagram(call, result)
      }
      instagramChannel = channel
    }
  }

  /// Hand the promo image to Instagram's native Stories composer via the
  /// documented pasteboard API: place the image on the general pasteboard under
  /// `com.instagram.sharedSticker.backgroundImage`, then open
  /// `instagram-stories://share?source_application=<appId>`. Reports success only
  /// when Instagram is installed to open the URL — the Dart side falls back to
  /// the generic OS share sheet otherwise.
  private func handleInstagram(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard call.method == "shareToStory" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: Any],
          let imagePath = args["imagePath"] as? String,
          let appId = args["appId"] as? String, !appId.isEmpty else {
      result(FlutterError(code: "bad_args", message: "imagePath and appId are required", details: nil))
      return
    }
    guard let storiesURL = URL(string: "instagram-stories://share?source_application=\(appId)"),
          UIApplication.shared.canOpenURL(storiesURL) else {
      result(FlutterError(code: "not_installed", message: "Instagram is not installed", details: nil))
      return
    }
    guard let imageData = try? Data(contentsOf: URL(fileURLWithPath: imagePath)) else {
      result(FlutterError(code: "file_missing", message: "Image file not found", details: nil))
      return
    }

    let pasteboardItems: [[String: Any]] = [
      ["com.instagram.sharedSticker.backgroundImage": imageData]
    ]
    let options: [UIPasteboard.OptionsKey: Any] = [
      .expirationDate: Date().addingTimeInterval(60 * 5)
    ]
    UIPasteboard.general.setItems(pasteboardItems, options: options)
    UIApplication.shared.open(storiesURL, options: [:]) { success in
      result(success)
    }
  }
}
