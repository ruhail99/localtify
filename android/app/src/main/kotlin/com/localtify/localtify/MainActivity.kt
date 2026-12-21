package com.localtify.localtify

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private val channelName = "com.localtify/media_store"
    private val ytDlpChannelName = "com.localtify/yt_dlp"
    private val ytDlpProgressChannelName = "com.localtify/yt_dlp_progress"
    private lateinit var mediaStoreHelper: MediaStoreHelper
    private lateinit var ytDlpHelper: YtDlpHelper

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        mediaStoreHelper = MediaStoreHelper(applicationContext)
        ytDlpHelper = YtDlpHelper(applicationContext)

        val messenger = flutterEngine.dartExecutor.binaryMessenger

        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.localtify/browser_view",
            NativeBrowserViewFactory(messenger),
        )

        EventChannel(messenger, ytDlpProgressChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    ytDlpHelper.attachEventSink(events)
                }

                override fun onCancel(arguments: Any?) {
                    ytDlpHelper.attachEventSink(null)
                }
            })

        MethodChannel(messenger, ytDlpChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "init" -> ytDlpHelper.initAsync(result)

                    "getVersion" -> ytDlpHelper.getVersionAsync(result)

                    "updateYtDlp" -> {
                        val channel = call.argument<String>("channel") ?: "stable"
                        ytDlpHelper.updateYtDlpAsync(channel, result)
                    }

                    "downloadAudio" -> {
                        val url = call.argument<String>("url")
                        val taskId = call.argument<String>("taskId")
                        val outputDir = call.argument<String>("outputDir")
                        val audioFormat = call.argument<String>("audioFormat") ?: "mp3"
                        val embedMetadata = call.argument<Boolean>("embedMetadata") ?: true
                        val embedThumbnail = call.argument<Boolean>("embedThumbnail") ?: true
                        if (url.isNullOrBlank() || taskId.isNullOrBlank() || outputDir.isNullOrBlank()) {
                            result.error(
                                "INVALID_ARGS",
                                "url, taskId, and outputDir are required",
                                null,
                            )
                        } else {
                            ytDlpHelper.downloadAudioAsync(
                                url,
                                taskId,
                                outputDir,
                                audioFormat,
                                embedMetadata,
                                embedThumbnail,
                                result,
                            )
                        }
                    }

                    "cancelDownload" -> {
                        val taskId = call.argument<String>("taskId") ?: ""
                        result.success(ytDlpHelper.cancelDownload(taskId))
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(messenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "ensureMusicFolder" -> {
                        result.success(mediaStoreHelper.ensureMusicFolder())
                    }

                    "scanTracks" -> {
                        val folders = call.argument<List<String>>("folders") ?: emptyList()
                        val includeAllMusic = call.argument<Boolean>("includeAllMusic") ?: false
                        mediaStoreHelper.scanTracksAsync(folders, includeAllMusic, result)
                    }

                    "getArtwork" -> {
                        val path = call.argument<String>("path")
                        val cacheKey = call.argument<String>("cacheKey")
                        if (path.isNullOrBlank() || cacheKey.isNullOrBlank()) {
                            result.success(null)
                        } else {
                            mediaStoreHelper.extractArtworkAsync(path, cacheKey, result)
                        }
                    }

                    "embedArtwork" -> {
                        val audioPath = call.argument<String>("audioPath")
                        val imagePath = call.argument<String>("imagePath")
                        val saveSidecarOnFallback =
                            call.argument<Boolean>("saveSidecarOnFallback") ?: true
                        if (audioPath.isNullOrBlank() || imagePath.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "audioPath and imagePath are required", null)
                        } else {
                            mediaStoreHelper.embedArtworkAsync(
                                audioPath,
                                imagePath,
                                saveSidecarOnFallback,
                                result,
                            )
                        }
                    }

                    "saveAudioFile" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val fileName = call.argument<String>("fileName")
                        val relativeSubdir = call.argument<String>("relativeSubdir") ?: ""
                        val mimeType = call.argument<String>("mimeType")
                        val overwrite = call.argument<Boolean>("overwrite") ?: false
                        if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "sourcePath and fileName are required", null)
                        } else {
                            mediaStoreHelper.saveAudioFileAsync(
                                sourcePath,
                                fileName,
                                relativeSubdir,
                                mimeType,
                                overwrite,
                                result,
                            )
                        }
                    }

                    "saveSidecarFile" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val fileName = call.argument<String>("fileName")
                        val relativeSubdir = call.argument<String>("relativeSubdir") ?: ""
                        val mimeType = call.argument<String>("mimeType") ?: "text/plain"
                        val overwrite = call.argument<Boolean>("overwrite") ?: true
                        if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "sourcePath and fileName are required", null)
                        } else {
                            mediaStoreHelper.saveSidecarFileAsync(
                                sourcePath,
                                fileName,
                                relativeSubdir,
                                mimeType,
                                overwrite,
                                result,
                            )
                        }
                    }

                    "saveZipToDownloads" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val fileName = call.argument<String>("fileName")
                        if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "sourcePath and fileName are required", null)
                        } else {
                            mediaStoreHelper.saveZipToDownloadsAsync(sourcePath, fileName, result)
                        }
                    }

                    "deleteAudioFile" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.success(false)
                        } else {
                            mediaStoreHelper.deleteAudioFileAsync(path, result)
                        }
                    }

                    "scanPaths" -> {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        mediaStoreHelper.scanPaths(paths)
                        result.success(true)
                    }

                    "getStorageStats" -> {
                        result.success(mediaStoreHelper.getStorageStats())
                    }

                    "openAppSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.fromParts("package", packageName, null)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        if (::mediaStoreHelper.isInitialized) {
            mediaStoreHelper.shutdown()
        }
        if (::ytDlpHelper.isInitialized) {
            ytDlpHelper.shutdown()
        }
        super.onDestroy()
    }
}
