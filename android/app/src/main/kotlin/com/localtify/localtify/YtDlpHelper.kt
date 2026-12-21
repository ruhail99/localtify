package com.localtify.localtify

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

class YtDlpHelper(private val context: Context) {
    private val executor = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val initLock = Any()
    private val cancelledTasks = ConcurrentHashMap.newKeySet<String>()

    @Volatile
    private var initialized = false

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    private val audioExtensions = setOf(
        "mp3", "m4a", "aac", "flac", "ogg", "opus", "wav", "webm", "wma"
    )
    private val allowedAudioFormats = setOf("mp3", "m4a", "opus", "flac", "wav", "best")

    fun attachEventSink(sink: EventChannel.EventSink?) {
        eventSink = sink
    }

    private fun ensureInitialized() {
        if (initialized) return
        synchronized(initLock) {
            if (initialized) return
            YoutubeDL.getInstance().init(context)
            FFmpeg.getInstance().init(context)
            initialized = true
        }
    }

    fun initAsync(result: MethodChannel.Result) {
        executor.execute {
            try {
                ensureInitialized()
                val version = YoutubeDL.getInstance().version(context)
                mainHandler.post { result.success(version) }
            } catch (e: Throwable) {
                mainHandler.post {
                    result.error(
                        "INIT_ERROR",
                        formatThrowable(e, "Failed to initialize yt-dlp"),
                        null,
                    )
                }
            }
        }
    }

    fun getVersionAsync(result: MethodChannel.Result) {
        executor.execute {
            try {
                ensureInitialized()
                val version = YoutubeDL.getInstance().version(context)
                mainHandler.post { result.success(version) }
            } catch (e: Throwable) {
                mainHandler.post {
                    result.error(
                        "VERSION_ERROR",
                        formatThrowable(e, "Failed to read yt-dlp version"),
                        null,
                    )
                }
            }
        }
    }

    fun updateYtDlpAsync(channelName: String, result: MethodChannel.Result) {
        executor.execute {
            try {
                ensureInitialized()
                val channel = when (channelName.lowercase(Locale.ROOT)) {
                    "nightly" -> YoutubeDL.UpdateChannel.NIGHTLY
                    "master" -> YoutubeDL.UpdateChannel.MASTER
                    else -> YoutubeDL.UpdateChannel.STABLE
                }
                val status = YoutubeDL.getInstance().updateYoutubeDL(context, channel)
                val version = YoutubeDL.getInstance().version(context)
                mainHandler.post {
                    result.success(
                        mapOf(
                            "status" to (status?.name ?: "UNKNOWN"),
                            "version" to (version ?: ""),
                        )
                    )
                }
            } catch (e: Throwable) {
                mainHandler.post {
                    result.error(
                        "UPDATE_ERROR",
                        formatThrowable(e, "Failed to update yt-dlp"),
                        null,
                    )
                }
            }
        }
    }

    fun downloadAudioAsync(
        url: String,
        taskId: String,
        outputDirPath: String,
        audioFormat: String,
        embedMetadata: Boolean,
        embedThumbnail: Boolean,
        result: MethodChannel.Result,
    ) {
        executor.execute {
            try {
                val trimmedUrl = url.trim()
                val lowerUrl = trimmedUrl.lowercase(Locale.ROOT)
                if (!lowerUrl.startsWith("http://") && !lowerUrl.startsWith("https://")) {
                    mainHandler.post {
                        result.error(
                            "INVALID_URL",
                            "Only http:// and https:// URLs are supported.",
                            null,
                        )
                    }
                    return@execute
                }

                if (cancelledTasks.contains(taskId)) {
                    mainHandler.post {
                        result.error("CANCELLED", "Download cancelled", null)
                    }
                    return@execute
                }

                ensureInitialized()

                if (cancelledTasks.contains(taskId)) {
                    mainHandler.post {
                        result.error("CANCELLED", "Download cancelled", null)
                    }
                    return@execute
                }

                val outputDir = File(outputDirPath)
                if (!outputDir.exists()) {
                    outputDir.mkdirs()
                }

                val normalizedFormat = audioFormat.lowercase(Locale.ROOT).let {
                    if (it in allowedAudioFormats) it else "mp3"
                }

                val request = YoutubeDLRequest(trimmedUrl).apply {
                    addOption("--no-playlist")
                    addOption("--format", "bestaudio/best")
                    addOption("--extract-audio")
                    addOption("--audio-format", normalizedFormat)
                    addOption("--audio-quality", "0")
                    if (embedMetadata) {
                        addOption("--embed-metadata")
                    }
                    if (embedThumbnail) {
                        addOption("--convert-thumbnails", "jpg")
                        addOption("--write-thumbnail")
                        addOption("--embed-thumbnail")
                    }
                    if (normalizedFormat == "mp3") {
                        addOption("--ppa", "ExtractAudio+ffmpeg_o:-id3v2_version 3")
                    }
                    addOption("--no-mtime")
                    addOption("--write-info-json")
                    addOption("-o", File(outputDir, "track.%(ext)s").absolutePath)
                }

                val response = YoutubeDL.getInstance().execute(request, taskId) { progress, etaInSeconds, line ->
                    emitProgress(taskId, progress, etaInSeconds, line ?: "")
                }

                if (cancelledTasks.contains(taskId)) {
                    mainHandler.post {
                        result.error("CANCELLED", "Download cancelled", null)
                    }
                    return@execute
                }

                val audioFile = findDownloadedAudioFile(outputDir)
                if (audioFile == null || !audioFile.exists() || audioFile.length() == 0L) {
                    val hint = extractErrorHint(response.err.ifBlank { response.out })
                    mainHandler.post {
                        result.error(
                            "NO_OUTPUT",
                            hint ?: "yt-dlp finished without producing an audio file.",
                            null,
                        )
                    }
                    return@execute
                }

                val thumbnailFile = findThumbnailFile(outputDir)
                var hasEmbeddedArtwork = Mp3ArtworkHelper.hasEmbeddedArtwork(audioFile)
                if (!hasEmbeddedArtwork &&
                    embedThumbnail &&
                    thumbnailFile != null &&
                    extensionOf(audioFile.name) == "mp3"
                ) {
                    val jpegBytes = Mp3ArtworkHelper.convertImageToJpeg(thumbnailFile)
                    if (jpegBytes != null && jpegBytes.isNotEmpty()) {
                        val tempMp3 = File(outputDir, "track_with_art.mp3")
                        try {
                            if (Mp3ArtworkHelper.embedJpegIntoMp3ToFile(audioFile, jpegBytes, tempMp3)) {
                                if (tempMp3.renameTo(audioFile)) {
                                    hasEmbeddedArtwork = true
                                } else {
                                    tempMp3.copyTo(audioFile, overwrite = true)
                                    tempMp3.delete()
                                    hasEmbeddedArtwork = Mp3ArtworkHelper.hasEmbeddedArtwork(audioFile)
                                }
                            }
                        } finally {
                            if (tempMp3.exists()) tempMp3.delete()
                        }
                    }
                }

                val info = parseInfoJson(outputDir)
                val payload = mapOf(
                    "filePath" to audioFile.absolutePath,
                    "fileSizeBytes" to audioFile.length(),
                    "ext" to extensionOf(audioFile.name),
                    "title" to info["title"],
                    "artist" to info["artist"],
                    "album" to info["album"],
                    "durationMs" to info["durationMs"],
                    "artworkUrl" to info["artworkUrl"],
                    "hasEmbeddedArtwork" to hasEmbeddedArtwork,
                    "thumbnailPath" to thumbnailFile?.absolutePath,
                )
                mainHandler.post { result.success(payload) }
            } catch (_: YoutubeDL.CanceledException) {
                mainHandler.post {
                    result.error("CANCELLED", "Download cancelled", null)
                }
            } catch (e: Throwable) {
                if (cancelledTasks.contains(taskId)) {
                    mainHandler.post {
                        result.error("CANCELLED", "Download cancelled", null)
                    }
                } else {
                    val message = extractErrorHint(e.message)
                        ?: formatThrowable(e, "yt-dlp download failed.")
                    mainHandler.post {
                        result.error("YTDLP_ERROR", message, null)
                    }
                }
            } finally {
                cancelledTasks.remove(taskId)
            }
        }
    }

    fun cancelDownload(taskId: String): Boolean {
        if (taskId.isBlank()) return false
        cancelledTasks.add(taskId)
        return try {
            YoutubeDL.getInstance().destroyProcessById(taskId)
        } catch (_: Exception) {
            false
        }
    }

    fun shutdown() {
        eventSink = null
        executor.shutdown()
    }

    private fun emitProgress(taskId: String, progress: Float, etaSeconds: Long, line: String) {
        if (eventSink == null) return
        val safeProgress = if (progress.isNaN() || progress.isInfinite()) 0.0 else progress.toDouble()
        mainHandler.post {
            eventSink?.success(
                mapOf(
                    "taskId" to taskId,
                    "progress" to safeProgress,
                    "etaSeconds" to etaSeconds,
                    "line" to line,
                )
            )
        }
    }

    private fun findDownloadedAudioFile(outputDir: File): File? {
        val files = outputDir.listFiles()?.filter { it.isFile } ?: return null
        val candidates = files.filter { file ->
            val lower = file.name.lowercase(Locale.ROOT)
            if (lower.endsWith(".part") ||
                lower.endsWith(".ytdl") ||
                lower.endsWith(".temp") ||
                lower.endsWith(".info.json") ||
                lower.endsWith(".json") ||
                lower.endsWith(".jpg") ||
                lower.endsWith(".jpeg") ||
                lower.endsWith(".png") ||
                lower.endsWith(".webp")
            ) {
                return@filter false
            }
            extensionOf(lower) in audioExtensions
        }
        return candidates.maxByOrNull { it.length() }
    }

    private fun findThumbnailFile(outputDir: File): File? {
        val imageExts = setOf("jpg", "jpeg", "png", "webp")
        return outputDir.listFiles()
            ?.filter { it.isFile && it.length() > 0L && extensionOf(it.name) in imageExts }
            ?.maxByOrNull { it.length() }
    }

    private fun parseInfoJson(outputDir: File): Map<String, Any?> {
        val infoFile = outputDir.listFiles()
            ?.firstOrNull { it.isFile && it.name.lowercase(Locale.ROOT).endsWith(".info.json") }
            ?: return emptyMap()
        return try {
            val json = JSONObject(infoFile.readText(Charsets.UTF_8))
            val durationSec = if (json.has("duration") && !json.isNull("duration")) {
                json.optDouble("duration", 0.0)
            } else {
                0.0
            }
            val durationMs = if (durationSec > 0 && !durationSec.isNaN()) {
                (durationSec * 1000.0).toLong()
            } else {
                0L
            }
            mapOf(
                "title" to json.nonBlankString("track", "title"),
                "artist" to json.nonBlankString("artist", "creator", "uploader", "channel"),
                "album" to json.nonBlankString("album", "playlist_title"),
                "durationMs" to durationMs,
                "artworkUrl" to json.nonBlankString("thumbnail"),
            )
        } catch (_: Exception) {
            emptyMap()
        }
    }

    private fun JSONObject.nonBlankString(vararg keys: String): String? {
        for (k in keys) {
            if (has(k) && !isNull(k)) {
                val v = optString(k).trim()
                if (v.isNotEmpty()) return v
            }
        }
        return null
    }

    private fun formatThrowable(t: Throwable, fallback: String): String {
        val detail = t.message?.trim()
        val type = t.javaClass.simpleName
        return if (!detail.isNullOrEmpty()) "$type: $detail".take(300) else "$type: $fallback"
    }

    private fun extractErrorHint(raw: String?): String? {
        if (raw.isNullOrBlank()) return null
        val lines = raw.lineSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .toList()
        if (lines.isEmpty()) return null
        val errorLine = lines.lastOrNull { it.startsWith("ERROR:", ignoreCase = true) }
        return (errorLine ?: lines.last()).take(300)
    }

    private fun extensionOf(name: String): String {
        val dot = name.lastIndexOf('.')
        return if (dot >= 0 && dot < name.length - 1) {
            name.substring(dot + 1).lowercase(Locale.ROOT)
        } else {
            ""
        }
    }
}
