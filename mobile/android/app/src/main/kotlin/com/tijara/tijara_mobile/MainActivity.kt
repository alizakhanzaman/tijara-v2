package com.tijara.tijara_mobile

import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val instagramChannel = "com.tijara.tijara_mobile/instagram_story"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, instagramChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "shareToStory" -> {
                        val imagePath = call.argument<String>("imagePath")
                        val appId = call.argument<String>("appId")
                        if (imagePath.isNullOrEmpty() || appId.isNullOrEmpty()) {
                            result.error("bad_args", "imagePath and appId are required", null)
                        } else {
                            shareToInstagramStory(imagePath, appId, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Hand the promo image to Instagram's native "Add to Story" composer via the
     * documented com.instagram.share.ADD_TO_STORY intent. The image is exposed to
     * Instagram through a FileProvider content:// URI (temporary read grant). We
     * only report success when Instagram is actually installed to handle it — the
     * Dart side falls back to the generic OS share sheet otherwise.
     */
    private fun shareToInstagramStory(
        imagePath: String,
        appId: String,
        result: MethodChannel.Result,
    ) {
        try {
            val file = File(imagePath)
            if (!file.exists()) {
                result.error("file_missing", "Image file not found", null)
                return
            }
            val uri: Uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file,
            )
            val intent = Intent("com.instagram.share.ADD_TO_STORY").apply {
                setDataAndType(uri, "image/png")
                putExtra("source_application", appId)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                setPackage("com.instagram.android")
            }
            // Explicitly grant Instagram read access to the content URI.
            grantUriPermission(
                "com.instagram.android",
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION,
            )

            if (intent.resolveActivity(packageManager) != null) {
                startActivity(intent)
                result.success(true)
            } else {
                result.error("not_installed", "Instagram is not installed", null)
            }
        } catch (e: Exception) {
            result.error("error", e.message, null)
        }
    }
}
