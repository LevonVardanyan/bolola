package com.armenia.politicsstatements

import android.content.Intent
import android.media.MediaScannerConnection
import androidx.annotation.NonNull
import androidx.core.content.FileProvider
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val SHARE_CHANNEL = "statements/share"
    private val SCAN_FILE_CHANNEL = "statements/scan_file"
    private val TRIM_CHANNEL = "bolola/trim"

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL).setMethodCallHandler { call, result ->
            //            val argsMap = call.arguments as HashMap<String, String>
            if (call.method == "share-file") {
                val path = call.argument("filePath") as String?
                val mimeType = call.argument("mimeType") as String?
                val shareWithLink = call.argument("shareWithLink") as Boolean?
                val shareWithText = call.argument("shareWithText") as Boolean?
                if (!path.isNullOrEmpty()) {
                    shareFile(path, mimeType, shareWithLink ?: false, shareWithText ?: false)
                } else {
                    result.error("1", "no file path", "")
                }
            }

        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
                SCAN_FILE_CHANNEL).setMethodCallHandler { call, result ->
            //            val argsMap = call.arguments as HashMap<String, String>
            if (call.method == "scan-file") {
                val path = call.argument("filePath") as String?
                val mimeType = call.argument("mimeType") as String?
                if (!path.isNullOrEmpty()) {
                    MediaScannerConnection.scanFile(context, arrayOf(path), arrayOf(mimeType)) { path, uri -> result.success(""); }
                } else {
                    result.error("1", "no file path", "")
                }
            }

        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TRIM_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "trim") {
                val input = call.argument<String>("input")
                val output = call.argument<String>("output")
                val startMs = call.argument<Number>("startMs")?.toLong()
                val endMs = call.argument<Number>("endMs")?.toLong()
                if (input.isNullOrEmpty() || output.isNullOrEmpty() || startMs == null || endMs == null || endMs <= startMs) {
                    result.error("bad_args", "input, output, startMs < endMs required", null)
                } else {
                    trimVideo(input, output, startMs, endMs, result)
                }
            } else {
                result.notImplemented()
            }
        }
    }

    // Runs on the main thread (a Looper thread), as Transformer requires; listener callbacks arrive there too.
    @androidx.annotation.OptIn(UnstableApi::class)
    private fun trimVideo(input: String, output: String, startMs: Long, endMs: Long, result: MethodChannel.Result) {
        try {
            File(output).delete()
            val mediaItem = MediaItem.Builder()
                .setUri(android.net.Uri.fromFile(File(input)))
                .setClippingConfiguration(
                    MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionMs(startMs)
                        .setEndPositionMs(endMs)
                        .build()
                )
                .build()
            val transformer = Transformer.Builder(this)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        result.success(output)
                    }

                    override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                        File(output).delete()
                        result.error("trim_failed", exportException.message ?: exportException.errorCodeName, exportException.errorCode)
                    }
                })
                .build()
            transformer.start(mediaItem, output)
        } catch (e: Exception) {
            result.error("trim_failed", e.message ?: e.toString(), null)
        }
    }

    fun shareFile(filePath: String?, mimeType: String?, shareWithLink: Boolean, shareWithText: Boolean) {
        val share = Intent(Intent.ACTION_SEND)
        share.type = mimeType
        share.putExtra(Intent.EXTRA_STREAM, FileProvider.getUriForFile(this,
                "com.armenia.famousstatements.fileprovider", //(use your app signature + ".provider" )
                File(filePath)))
        if (shareWithLink) {
            share.putExtra(Intent.EXTRA_TEXT,
                    "https://play.google.com/store/apps/details?id=com.armenia.famousstatements");
        } else if (shareWithText) {
            share.putExtra(Intent.EXTRA_TEXT, "Shared from app Bolola");
        }

        startActivity(Intent.createChooser(share, "Share your audio"))
    }
}
