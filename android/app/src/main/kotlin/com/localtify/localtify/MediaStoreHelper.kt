package com.localtify.localtify

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class MediaStoreHelper(private val context: Context) {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private val supportedExtensions = setOf(
        "mp3", "m4a", "aac", "flac", "ogg", "opus", "wav", "webm", "wma"
    )

    private val baseRelativeMusicPath = "Music/Localtify"
    private val baseRelativeDownloadPath = "Download/Localtify"

    private val publicMusicRoot: File
        get() = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC),
            "Localtify"
        )

    private val artworkCacheDir: File
        get() = File(context.cacheDir, "artwork").apply { if (!exists()) mkdirs() }

    fun ensureMusicFolder(): Map<String, String> {
        val dir = publicMusicRoot
        val playlistsDir = File(dir, "Playlists")
        try {
            if (!dir.exists()) dir.mkdirs()
            if (!playlistsDir.exists()) playlistsDir.mkdirs()
        } catch (_: Exception) {
            // Scoped storage may defer creation until the first MediaStore insert.
        }
        return mapOf(
            "musicFolderPath" to dir.absolutePath,
            "relativePath" to "$baseRelativeMusicPath/",
            "playlistsPath" to playlistsDir.absolutePath,
            "downloadsFolderPath" to File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                "Localtify"
            ).absolutePath,
        )
    }

    fun scanTracksAsync(
        extraFolders: List<String>,
        includeAllMusic: Boolean,
        result: MethodChannel.Result,
    ) {
        executor.execute {
            try {
                val tracks = scanTracksInternal(extraFolders, includeAllMusic)
                mainHandler.post { result.success(tracks) }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("SCAN_ERROR", e.message ?: "Failed to scan local audio", null)
                }
            }
        }
    }

    private fun scanTracksInternal(
        extraFolders: List<String>,
        includeAllMusic: Boolean,
    ): List<Map<String, Any?>> {
        val defaultFolder = normalizeDirPath(publicMusicRoot.absolutePath)
        val allowedRoots = mutableListOf(defaultFolder)
        for (folder in extraFolders) {
            val normalized = normalizeDirPath(folder)
            if (normalized.isNotBlank() && !allowedRoots.contains(normalized)) {
                allowedRoots.add(normalized)
            }
        }

        val tracksByPath = LinkedHashMap<String, MutableMap<String, Any?>>()

        // 1. Query MediaStore (fast, respects scoped storage across Android 10-16+)
        val projection = mutableListOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.DISPLAY_NAME,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.ALBUM_ID,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.SIZE,
            MediaStore.Audio.Media.DATE_ADDED,
            MediaStore.Audio.Media.DATE_MODIFIED,
            MediaStore.Audio.Media.MIME_TYPE,
            MediaStore.Audio.Media.TRACK,
            MediaStore.Audio.Media.YEAR,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            projection.add(MediaStore.Audio.Media.RELATIVE_PATH)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            projection.add(MediaStore.Audio.Media.BITRATE)
            projection.add(MediaStore.Audio.Media.GENRE)
        }

        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0 OR ${MediaStore.Audio.Media.MIME_TYPE} LIKE 'audio/%'"
        val sortOrder = "${MediaStore.Audio.Media.DATE_ADDED} DESC"

        try {
            context.contentResolver.query(
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                projection.toTypedArray(),
                selection,
                null,
                sortOrder,
            )?.use { cursor ->
                val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                val dataCol = cursor.getColumnIndex(MediaStore.Audio.Media.DATA)
                val displayNameCol = cursor.getColumnIndex(MediaStore.Audio.Media.DISPLAY_NAME)
                val titleCol = cursor.getColumnIndex(MediaStore.Audio.Media.TITLE)
                val artistCol = cursor.getColumnIndex(MediaStore.Audio.Media.ARTIST)
                val albumCol = cursor.getColumnIndex(MediaStore.Audio.Media.ALBUM)
                val durationCol = cursor.getColumnIndex(MediaStore.Audio.Media.DURATION)
                val sizeCol = cursor.getColumnIndex(MediaStore.Audio.Media.SIZE)
                val dateAddedCol = cursor.getColumnIndex(MediaStore.Audio.Media.DATE_ADDED)
                val dateModifiedCol = cursor.getColumnIndex(MediaStore.Audio.Media.DATE_MODIFIED)
                val mimeCol = cursor.getColumnIndex(MediaStore.Audio.Media.MIME_TYPE)
                val trackCol = cursor.getColumnIndex(MediaStore.Audio.Media.TRACK)
                val yearCol = cursor.getColumnIndex(MediaStore.Audio.Media.YEAR)
                val relPathCol = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    cursor.getColumnIndex(MediaStore.Audio.Media.RELATIVE_PATH)
                } else -1
                val bitrateCol = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    cursor.getColumnIndex(MediaStore.Audio.Media.BITRATE)
                } else -1
                val genreCol = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    cursor.getColumnIndex(MediaStore.Audio.Media.GENRE)
                } else -1

                while (cursor.moveToNext()) {
                    val mediaId = cursor.getLong(idCol)
                    val path = if (dataCol >= 0) cursor.getString(dataCol) ?: "" else ""
                    val relPath = if (relPathCol >= 0) cursor.getString(relPathCol) ?: "" else ""
                    val displayName = if (displayNameCol >= 0) cursor.getString(displayNameCol) ?: "" else ""

                    val normalizedPath = normalizeFilePath(path)
                    val inAllowedFolder = includeAllMusic ||
                        matchesAnyRoot(normalizedPath, allowedRoots) ||
                        relPath.replace('\\', '/').lowercase(Locale.ROOT).startsWith("music/localtify")
                    if (!inAllowedFolder) continue

                    val ext = extensionOf(displayName.ifBlank { path })
                    if (ext.isNotBlank() && ext !in supportedExtensions) continue

                    val file = if (path.isNotBlank()) File(path) else null
                    if (file != null && !file.exists()) continue

                    val contentUri = ContentUris.withAppendedId(
                        MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                        mediaId,
                    ).toString()

                    val cacheKey = sha1(path.ifBlank { contentUri })
                    val artPath = if (file != null) {
                        resolveOrCacheArtwork(file, contentUri, cacheKey)
                    } else {
                        resolveOrCacheArtwork(null, contentUri, cacheKey)
                    }

                    val fallbackTitle = displayName.substringBeforeLast('.').ifBlank {
                        File(path).nameWithoutExtension
                    }
                    val rawTitle = if (titleCol >= 0) cursor.getString(titleCol) else null
                    val rawArtist = if (artistCol >= 0) cursor.getString(artistCol) else null
                    val rawAlbum = if (albumCol >= 0) cursor.getString(albumCol) else null
                    val folderName = file?.parentFile?.name ?: relPath.trimEnd('/').substringAfterLast('/')
                    val bitrate = if (bitrateCol >= 0 && !cursor.isNull(bitrateCol)) {
                        cursor.getInt(bitrateCol)
                    } else 0
                    val dateAddedSec = if (dateAddedCol >= 0 && !cursor.isNull(dateAddedCol)) {
                        cursor.getLong(dateAddedCol)
                    } else 0L
                    val dateModSec = if (dateModifiedCol >= 0 && !cursor.isNull(dateModifiedCol)) {
                        cursor.getLong(dateModifiedCol)
                    } else 0L

                    val key = normalizedPath.ifBlank { contentUri }
                    tracksByPath[key] = mutableMapOf(
                        "id" to cacheKey,
                        "mediaStoreId" to mediaId,
                        "title" to cleanTag(rawTitle, fallbackTitle),
                        "artist" to cleanTag(rawArtist, "Unknown Artist"),
                        "album" to cleanTag(rawAlbum, folderName.ifBlank { "Localtify" }),
                        "genre" to (if (genreCol >= 0 && !cursor.isNull(genreCol)) {
                            cursor.getString(genreCol)?.trim()?.takeIf { it.isNotEmpty() && !it.equals("<unknown>", true) }
                        } else null),
                        "durationMs" to (if (durationCol >= 0) cursor.getLong(durationCol) else 0L),
                        "filePath" to path,
                        "contentUri" to contentUri,
                        "fileName" to displayName.ifBlank { file?.name ?: "track.$ext" },
                        "folderPath" to (file?.parent ?: ""),
                        "folderName" to folderName.ifBlank { "Localtify" },
                        "fileSizeBytes" to (if (sizeCol >= 0) cursor.getLong(sizeCol) else (file?.length() ?: 0L)),
                        "dateAddedMs" to (if (dateAddedSec > 0) dateAddedSec * 1000L else (file?.lastModified() ?: 0L)),
                        "dateModifiedMs" to (if (dateModSec > 0) dateModSec * 1000L else (file?.lastModified() ?: 0L)),
                        "mimeType" to (if (mimeCol >= 0) cursor.getString(mimeCol) else null),
                        "bitrate" to bitrate,
                        "sampleRate" to 0,
                        "trackNumber" to (if (trackCol >= 0 && !cursor.isNull(trackCol)) cursor.getInt(trackCol) % 1000 else 0),
                        "year" to (if (yearCol >= 0 && !cursor.isNull(yearCol)) cursor.getInt(yearCol) else 0),
                        "artworkPath" to artPath,
                    )
                }
            }
        } catch (_: Exception) {
            // Fall through to direct directory scan so files remain accessible.
        }

        // 2. Direct walk of allowed folders to catch brand-new files not yet indexed by MediaStore.
        val pathsToIndex = mutableListOf<String>()
        for (rootPath in allowedRoots) {
            val rootDir = File(rootPath)
            if (!rootDir.exists() || !rootDir.isDirectory) continue
            try {
                rootDir.walkTopDown().maxDepth(6).forEach { file ->
                    if (!file.isFile) return@forEach
                    val ext = extensionOf(file.name)
                    if (ext !in supportedExtensions) return@forEach
                    val key = normalizeFilePath(file.absolutePath)
                    if (tracksByPath.containsKey(key)) return@forEach

                    pathsToIndex.add(file.absolutePath)
                    val meta = readMetadata(file)
                    tracksByPath[key] = meta
                }
            } catch (_: Exception) {
                // Skip unreadable folders cleanly.
            }
        }

        if (pathsToIndex.isNotEmpty()) {
            scanPaths(pathsToIndex)
        }

        return tracksByPath.values.toList()
    }

    private fun readMetadata(file: File): MutableMap<String, Any?> {
        val cacheKey = sha1(file.absolutePath)
        val cachedArt = File(artworkCacheDir, "$cacheKey.jpg")
        val noneMarker = File(artworkCacheDir, "$cacheKey.none")
        var title = file.nameWithoutExtension
        var artist = "Unknown Artist"
        var album = file.parentFile?.name ?: "Localtify"
        var genre: String? = null
        var durationMs = 0L
        var bitrate = 0
        var sampleRate = 0
        var trackNumber = 0
        var year = 0
        var mimeType: String? = MimeTypeMap.getSingleton()
            .getMimeTypeFromExtension(extensionOf(file.name))

        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(file.absolutePath)
            title = cleanTag(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE), title)
            artist = cleanTag(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST), artist)
            album = cleanTag(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM), album)
            genre = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_GENRE)?.takeIf { it.isNotBlank() }
            durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            bitrate = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toIntOrNull() ?: 0
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                sampleRate = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_SAMPLERATE)?.toIntOrNull() ?: 0
            }
            val rawTrack = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_CD_TRACK_NUMBER)
            trackNumber = rawTrack?.substringBefore('/')?.trim()?.toIntOrNull() ?: 0
            val rawYear = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_YEAR)
            year = rawYear?.take(4)?.toIntOrNull() ?: 0
            mimeType = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_MIMETYPE) ?: mimeType

            if (!cachedArt.exists() || cachedArt.lastModified() < file.lastModified()) {
                val picture = retriever.embeddedPicture
                if (picture != null && picture.isNotEmpty() && writeScaledArtwork(picture, cachedArt)) {
                    if (noneMarker.exists()) noneMarker.delete()
                } else {
                    val sidecar = findSidecarArtwork(file)
                    if (sidecar != null && writeScaledArtworkFromFile(sidecar, cachedArt)) {
                        if (noneMarker.exists()) noneMarker.delete()
                    }
                }
            }
        } catch (_: Exception) {
            // Keep filename-based fallback metadata.
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }

        return mutableMapOf(
            "id" to cacheKey,
            "mediaStoreId" to null,
            "title" to title,
            "artist" to artist,
            "album" to album,
            "genre" to genre,
            "durationMs" to durationMs,
            "filePath" to file.absolutePath,
            "contentUri" to Uri.fromFile(file).toString(),
            "fileName" to file.name,
            "folderPath" to (file.parent ?: ""),
            "folderName" to (file.parentFile?.name ?: "Localtify"),
            "fileSizeBytes" to file.length(),
            "dateAddedMs" to file.lastModified(),
            "dateModifiedMs" to file.lastModified(),
            "mimeType" to mimeType,
            "bitrate" to bitrate,
            "sampleRate" to sampleRate,
            "trackNumber" to trackNumber,
            "year" to year,
            "artworkPath" to if (cachedArt.exists() && cachedArt.length() > 0) cachedArt.absolutePath else null,
        )
    }

    fun extractArtworkAsync(path: String, cacheKey: String, result: MethodChannel.Result) {
        executor.execute {
            val safeKey = cacheKey.replace(Regex("[^a-zA-Z0-9_-]"), "")
            if (safeKey.isEmpty()) {
                mainHandler.post { result.success(null) }
                return@execute
            }
            val file = if (path.startsWith("content://")) null else File(path)
            val artPath = resolveOrCacheArtwork(
                file = file,
                fallbackUri = path,
                cacheKey = safeKey,
                forceRefresh = false,
            )
            mainHandler.post { result.success(artPath) }
        }
    }

    fun embedArtworkAsync(
        audioPath: String,
        imagePath: String,
        saveSidecarOnFallback: Boolean,
        result: MethodChannel.Result,
    ) {
        executor.execute {
            try {
                val audioFile = File(audioPath)
                val imageFile = File(imagePath)
                if (!audioFile.exists() || !imageFile.exists()) {
                    mainHandler.post {
                        result.error("MISSING_FILE", "Audio or image file not found", null)
                    }
                    return@execute
                }

                val jpegBytes = Mp3ArtworkHelper.convertImageToJpeg(imageFile)
                if (jpegBytes == null || jpegBytes.isEmpty()) {
                    mainHandler.post {
                        result.error("INVALID_IMAGE", "Could not decode cover image", null)
                    }
                    return@execute
                }

                var embedded = false
                if (extensionOf(audioFile.name) == "mp3") {
                    val tempOut = File(context.cacheDir, "art_embed_${System.currentTimeMillis()}.mp3")
                    try {
                        if (Mp3ArtworkHelper.embedJpegIntoMp3ToFile(audioFile, jpegBytes, tempOut)) {
                            embedded = overwriteAudioFile(audioFile, tempOut)
                        }
                    } finally {
                        if (tempOut.exists()) tempOut.delete()
                    }
                }

                val isPublicTrack = !audioFile.absolutePath.startsWith(context.cacheDir.absolutePath)
                var cachedArtPath: String? = null
                if (isPublicTrack) {
                    val cacheKey = sha1(audioFile.absolutePath)
                    val cachedArt = File(artworkCacheDir, "$cacheKey.jpg")
                    val noneMarker = File(artworkCacheDir, "$cacheKey.none")
                    if (writeScaledArtwork(jpegBytes, cachedArt)) {
                        if (noneMarker.exists()) noneMarker.delete()
                        cachedArtPath = cachedArt.absolutePath
                    }
                    if (!embedded && saveSidecarOnFallback) {
                        val sidecarTemp = File(context.cacheDir, "art_sidecar_${System.currentTimeMillis()}.jpg")
                        try {
                            sidecarTemp.writeBytes(jpegBytes)
                            val relSubdir = relativeSubdirForPublicAudio(audioFile)
                            val sidecarName = "${audioFile.nameWithoutExtension}.jpg"
                            try {
                                saveDirectFile(sidecarTemp, publicMusicRoot, sidecarName, relSubdir, true)
                            } catch (_: Exception) {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                    saveSidecarViaMediaStore(sidecarTemp, sidecarName, relSubdir, "image/jpeg", true)
                                }
                            }
                        } finally {
                            if (sidecarTemp.exists()) sidecarTemp.delete()
                        }
                    }
                    if (embedded) {
                        scanPaths(listOf(audioFile.absolutePath))
                    }
                }

                mainHandler.post {
                    result.success(
                        mapOf(
                            "embedded" to embedded,
                            "artworkPath" to cachedArtPath,
                        )
                    )
                }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("ARTWORK_ERROR", e.message ?: "Failed to embed cover art", null)
                }
            }
        }
    }

    fun updateTrackTagsAsync(
        audioPath: String,
        title: String,
        artist: String,
        album: String,
        genre: String?,
        result: MethodChannel.Result,
    ) {
        executor.execute {
            try {
                val audioFile = File(audioPath)
                if (!audioFile.exists()) {
                    mainHandler.post {
                        result.error("MISSING_FILE", "Audio file not found", null)
                    }
                    return@execute
                }

                var embedded = false
                if (extensionOf(audioFile.name) == "mp3") {
                    val tempOut = File(context.cacheDir, "tag_edit_${System.currentTimeMillis()}.mp3")
                    try {
                        if (Mp3TagHelper.writeTagsToFile(audioFile, tempOut, title, artist, album, genre)) {
                            embedded = overwriteAudioFile(audioFile, tempOut)
                        }
                    } finally {
                        if (tempOut.exists()) tempOut.delete()
                    }
                }

                var mediaStoreUpdated = false
                try {
                    val uri = context.contentResolver.query(
                        MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                        arrayOf(MediaStore.Audio.Media._ID),
                        "${MediaStore.Audio.Media.DATA} = ?",
                        arrayOf(audioFile.absolutePath),
                        null,
                    )?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            ContentUris.withAppendedId(
                                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                                cursor.getLong(0),
                            )
                        } else null
                    }
                    if (uri != null) {
                        val values = ContentValues().apply {
                            put(MediaStore.Audio.Media.TITLE, title.trim())
                            put(MediaStore.Audio.Media.ARTIST, artist.trim())
                            put(MediaStore.Audio.Media.ALBUM, album.trim())
                        }
                        mediaStoreUpdated = context.contentResolver.update(uri, values, null, null) > 0
                    }
                } catch (_: Exception) {
                    // Android 10+ scoped storage may reject direct ContentValues updates for foreign files.
                }

                if (embedded) {
                    val latch = CountDownLatch(1)
                    try {
                        MediaScannerConnection.scanFile(
                            context,
                            arrayOf(audioFile.absolutePath),
                            null,
                        ) { _, _ -> latch.countDown() }
                        latch.await(2, TimeUnit.SECONDS)
                    } catch (_: Exception) {
                    }
                }

                mainHandler.post {
                    result.success(
                        mapOf(
                            "embedded" to embedded,
                            "mediaStoreUpdated" to mediaStoreUpdated,
                        )
                    )
                }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("TAG_ERROR", e.message ?: "Failed to update track tags", null)
                }
            }
        }
    }

    private fun overwriteAudioFile(target: File, source: File): Boolean {
        try {
            FileInputStream(source).use { input ->
                FileOutputStream(target).use { out ->
                    input.copyTo(out, bufferSize = 64 * 1024)
                }
            }
            return true
        } catch (_: Exception) {
            // Fall through to MediaStore ContentResolver write for scoped storage.
        }
        return try {
            val uri = context.contentResolver.query(
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                arrayOf(MediaStore.Audio.Media._ID),
                "${MediaStore.Audio.Media.DATA} = ?",
                arrayOf(target.absolutePath),
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    ContentUris.withAppendedId(
                        MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                        cursor.getLong(0),
                    )
                } else null
            } ?: return false
            context.contentResolver.openOutputStream(uri, "rwt")?.use { out ->
                FileInputStream(source).use { input ->
                    input.copyTo(out, bufferSize = 64 * 1024)
                }
            } ?: return false
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun relativeSubdirForPublicAudio(audioFile: File): String {
        val rootNorm = normalizeDirPath(publicMusicRoot.absolutePath)
        val parentNorm = normalizeDirPath(audioFile.parent ?: "")
        return if (parentNorm.startsWith("$rootNorm/")) {
            val rawParent = (audioFile.parent ?: "").replace('\\', '/')
            val rawRoot = publicMusicRoot.absolutePath.replace('\\', '/').trimEnd('/')
            rawParent.substring(rawRoot.length).trim('/')
        } else {
            ""
        }
    }

    private fun resolveOrCacheArtwork(
        file: File?,
        fallbackUri: String,
        cacheKey: String,
        forceRefresh: Boolean = false,
    ): String? {
        val cachedArt = File(artworkCacheDir, "$cacheKey.jpg")
        val noneMarker = File(artworkCacheDir, "$cacheKey.none")
        val fileMod = file?.lastModified() ?: 0L

        if (!forceRefresh && cachedArt.exists() && cachedArt.length() > 0 && cachedArt.lastModified() >= fileMod) {
            return cachedArt.absolutePath
        }
        if (!forceRefresh && noneMarker.exists() && noneMarker.lastModified() >= fileMod) {
            return null
        }

        val retriever = MediaMetadataRetriever()
        try {
            if (file != null && file.exists()) {
                retriever.setDataSource(file.absolutePath)
            } else if (fallbackUri.startsWith("content://")) {
                retriever.setDataSource(context, Uri.parse(fallbackUri))
            } else {
                return null
            }
            val bytes = retriever.embeddedPicture
            if (bytes != null && bytes.isNotEmpty() && writeScaledArtwork(bytes, cachedArt)) {
                if (noneMarker.exists()) noneMarker.delete()
                return cachedArt.absolutePath
            }
        } catch (_: Exception) {
            // Fall through to sidecar image check.
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }

        if (file != null) {
            val sidecar = findSidecarArtwork(file)
            if (sidecar != null && writeScaledArtworkFromFile(sidecar, cachedArt)) {
                if (noneMarker.exists()) noneMarker.delete()
                return cachedArt.absolutePath
            }
        }

        try {
            noneMarker.writeBytes(ByteArray(0))
        } catch (_: Exception) {
        }
        return null
    }

    private fun findSidecarArtwork(audioFile: File): File? {
        val parent = audioFile.parentFile ?: return null
        val stem = audioFile.nameWithoutExtension
        val exts = listOf("jpg", "jpeg", "png", "webp")
        for (ext in exts) {
            val candidate = File(parent, "$stem.$ext")
            if (candidate.exists() && candidate.isFile && candidate.length() > 0L) {
                return candidate
            }
        }
        // Only check folder-level cover images inside dedicated album subfolders, not the shared root.
        val isSharedRoot = normalizeDirPath(parent.absolutePath) ==
            normalizeDirPath(publicMusicRoot.absolutePath)
        if (!isSharedRoot) {
            for (name in listOf("cover", "folder", "album", "front")) {
                for (ext in exts) {
                    val candidate = File(parent, "$name.$ext")
                    if (candidate.exists() && candidate.isFile && candidate.length() > 0L) {
                        return candidate
                    }
                }
            }
        }
        return null
    }

    private fun writeScaledArtworkFromFile(imageFile: File, outFile: File): Boolean {
        val jpegBytes = Mp3ArtworkHelper.convertImageToJpeg(imageFile, maxDim = 600) ?: return false
        return try {
            FileOutputStream(outFile).use { fos -> fos.write(jpegBytes) }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun writeScaledArtwork(bytes: ByteArray, outFile: File): Boolean {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            var sampleSize = 1
            val maxDim = 600
            while (bounds.outWidth / sampleSize > maxDim * 2 || bounds.outHeight / sampleSize > maxDim * 2) {
                sampleSize *= 2
            }
            val opts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
            val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: return false
            try {
                FileOutputStream(outFile).use { fos ->
                    bitmap.compress(Bitmap.CompressFormat.JPEG, 86, fos)
                }
            } finally {
                bitmap.recycle()
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    fun saveAudioFileAsync(
        sourcePath: String,
        rawFileName: String,
        rawSubdir: String,
        providedMime: String?,
        overwrite: Boolean,
        result: MethodChannel.Result,
    ) {
        executor.execute {
            try {
                val src = File(sourcePath)
                if (!src.exists()) {
                    mainHandler.post { result.error("MISSING_SRC", "Source file not found", null) }
                    return@execute
                }
                val safeName = sanitizeFileName(rawFileName)
                val safeSubdir = sanitizeRelativeSubdir(rawSubdir)
                val ext = extensionOf(safeName)
                val mime = providedMime?.takeIf { it.startsWith("audio/") }
                    ?: MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                    ?: "audio/mpeg"

                val savedPath = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    saveAudioViaMediaStore(src, safeName, safeSubdir, mime, overwrite)
                } else {
                    saveDirectFile(src, publicMusicRoot, safeName, safeSubdir, overwrite)
                }
                mainHandler.post { result.success(savedPath) }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("SAVE_ERROR", e.message ?: "Failed to save audio file", null)
                }
            }
        }
    }

    private fun saveAudioViaMediaStore(
        src: File,
        safeName: String,
        safeSubdir: String,
        mime: String,
        overwrite: Boolean,
    ): String {
        val relPath = if (safeSubdir.isEmpty()) {
            "$baseRelativeMusicPath/"
        } else {
            "$baseRelativeMusicPath/$safeSubdir/"
        }
        val targetDir = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC),
            if (safeSubdir.isEmpty()) "Localtify" else "Localtify/$safeSubdir"
        )
        val finalName = if (overwrite) {
            deleteExistingMediaEntry(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, relPath, safeName)
            safeName
        } else {
            uniqueFileName(targetDir, safeName)
        }

        val values = ContentValues().apply {
            put(MediaStore.Audio.Media.DISPLAY_NAME, finalName)
            put(MediaStore.Audio.Media.MIME_TYPE, mime)
            put(MediaStore.Audio.Media.RELATIVE_PATH, relPath)
            put(MediaStore.Audio.Media.IS_MUSIC, 1)
            put(MediaStore.Audio.Media.IS_PENDING, 1)
        }

        val resolver = context.contentResolver
        val uri = resolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
            ?: return saveDirectFile(src, publicMusicRoot, finalName, safeSubdir, overwrite)

        try {
            resolver.openOutputStream(uri)?.use { out ->
                FileInputStream(src).use { input ->
                    input.copyTo(out, bufferSize = 64 * 1024)
                }
            } ?: throw IllegalStateException("Unable to open output stream for $finalName")

            values.clear()
            values.put(MediaStore.Audio.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }

        val resolvedPath = resolveDataPath(uri) ?: File(targetDir, finalName).absolutePath
        resolveOrCacheArtwork(File(resolvedPath), uri.toString(), sha1(resolvedPath), forceRefresh = true)
        scanPaths(listOf(resolvedPath))
        return resolvedPath
    }

    fun saveSidecarFileAsync(
        sourcePath: String,
        rawFileName: String,
        rawSubdir: String,
        mimeType: String,
        overwrite: Boolean,
        result: MethodChannel.Result,
    ) {
        executor.execute {
            try {
                val src = File(sourcePath)
                if (!src.exists()) {
                    mainHandler.post { result.error("MISSING_SRC", "Source file not found", null) }
                    return@execute
                }
                val safeName = sanitizeFileName(rawFileName)
                val safeSubdir = sanitizeRelativeSubdir(rawSubdir)

                val savedPath = try {
                    saveDirectFile(src, publicMusicRoot, safeName, safeSubdir, overwrite)
                } catch (_: Exception) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        saveSidecarViaMediaStore(src, safeName, safeSubdir, mimeType, overwrite)
                    } else {
                        throw IllegalStateException("Unable to write $safeName")
                    }
                }
                if (extensionOf(safeName) in setOf("jpg", "jpeg", "png", "webp")) {
                    invalidateNoneMarkersForSidecar(safeName, safeSubdir)
                }
                mainHandler.post { result.success(savedPath) }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("SAVE_SIDECAR_ERROR", e.message ?: "Failed to save sidecar file", null)
                }
            }
        }
    }

    private fun saveSidecarViaMediaStore(
        src: File,
        safeName: String,
        safeSubdir: String,
        mimeType: String,
        overwrite: Boolean,
    ): String {
        val relPath = if (safeSubdir.isEmpty()) {
            "$baseRelativeMusicPath/"
        } else {
            "$baseRelativeMusicPath/$safeSubdir/"
        }
        val collection = MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        if (overwrite) {
            deleteExistingMediaEntry(collection, relPath, safeName)
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, safeName)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
            put(MediaStore.MediaColumns.RELATIVE_PATH, relPath)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val resolver = context.contentResolver
        val uri = resolver.insert(collection, values)
        if (uri != null) {
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    FileInputStream(src).use { input -> input.copyTo(out, 64 * 1024) }
                }
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                return resolveDataPath(uri) ?: "/storage/emulated/0/$relPath$safeName"
            } catch (_: Exception) {
                resolver.delete(uri, null, null)
            }
        }
        // Final fallback to Download/Localtify which accepts arbitrary file types on all Android versions.
        return saveZipToDownloadsInternal(src, safeName)
    }

    fun saveZipToDownloadsAsync(
        sourcePath: String,
        rawFileName: String,
        result: MethodChannel.Result,
    ) {
        executor.execute {
            try {
                val src = File(sourcePath)
                if (!src.exists()) {
                    mainHandler.post { result.error("MISSING_SRC", "Backup archive not found", null) }
                    return@execute
                }
                val safeName = sanitizeFileName(rawFileName)
                val saved = saveZipToDownloadsInternal(src, safeName)
                mainHandler.post { result.success(saved) }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("ZIP_SAVE_ERROR", e.message ?: "Failed to save ZIP backup", null)
                }
            }
        }
    }

    private fun saveZipToDownloadsInternal(src: File, safeName: String): String {
        val downloadsRoot = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            "Localtify"
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val relPath = "$baseRelativeDownloadPath/"
            val finalName = uniqueFileName(downloadsRoot, safeName)
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, finalName)
                put(
                    MediaStore.Downloads.MIME_TYPE,
                    if (finalName.lowercase(Locale.ROOT).endsWith(".zip")) "application/zip"
                    else "application/octet-stream"
                )
                put(MediaStore.Downloads.RELATIVE_PATH, relPath)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: return saveDirectFile(src, downloadsRoot, finalName, "", false)
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    FileInputStream(src).use { input -> input.copyTo(out, 64 * 1024) }
                } ?: throw IllegalStateException("Unable to open Download stream")
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            return resolveDataPath(uri) ?: File(downloadsRoot, finalName).absolutePath
        }
        return saveDirectFile(src, downloadsRoot, safeName, "", false)
    }

    private fun saveDirectFile(
        src: File,
        root: File,
        safeName: String,
        safeSubdir: String,
        overwrite: Boolean,
    ): String {
        val targetDir = if (safeSubdir.isEmpty()) root else File(root, safeSubdir)
        if (!targetDir.exists()) targetDir.mkdirs()
        val finalName = if (overwrite) safeName else uniqueFileName(targetDir, safeName)
        val dest = File(targetDir, finalName)
        FileInputStream(src).use { input ->
            FileOutputStream(dest).use { output ->
                input.copyTo(output, bufferSize = 64 * 1024)
            }
        }
        if (extensionOf(dest.name) in supportedExtensions) {
            resolveOrCacheArtwork(dest, Uri.fromFile(dest).toString(), sha1(dest.absolutePath), forceRefresh = true)
        }
        scanPaths(listOf(dest.absolutePath))
        return dest.absolutePath
    }

    fun deleteAudioFileAsync(path: String, result: MethodChannel.Result) {
        executor.execute {
            var deleted = false
            try {
                val file = File(path)
                if (file.exists()) {
                    deleted = file.delete()
                }
                val rows = context.contentResolver.delete(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    "${MediaStore.Audio.Media.DATA} = ?",
                    arrayOf(path),
                )
                if (rows > 0) deleted = true
                if (deleted) {
                    val cacheKey = sha1(path)
                    File(artworkCacheDir, "$cacheKey.jpg").delete()
                    File(artworkCacheDir, "$cacheKey.none").delete()
                }
            } catch (_: Exception) {
            }
            mainHandler.post { result.success(deleted) }
        }
    }

    fun scanPaths(paths: List<String>) {
        val valid = paths.filter { it.isNotBlank() }.toTypedArray()
        if (valid.isNotEmpty()) {
            MediaScannerConnection.scanFile(context, valid, null, null)
        }
    }

    fun getStorageStats(): Map<String, Long> {
        return try {
            val stat = StatFs(Environment.getExternalStorageDirectory().path)
            mapOf(
                "freeBytes" to stat.availableBytes,
                "totalBytes" to stat.totalBytes,
            )
        } catch (_: Exception) {
            mapOf("freeBytes" to 0L, "totalBytes" to 0L)
        }
    }

    fun shutdown() {
        executor.shutdown()
    }

    private fun deleteExistingMediaEntry(collection: Uri, relPath: String, fileName: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        try {
            context.contentResolver.delete(
                collection,
                "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND ${MediaStore.MediaColumns.DISPLAY_NAME} = ?",
                arrayOf(relPath, fileName),
            )
        } catch (_: Exception) {
        }
    }

    private fun resolveDataPath(uri: Uri): String? {
        return try {
            context.contentResolver.query(
                uri,
                arrayOf(MediaStore.MediaColumns.DATA),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun uniqueFileName(dir: File, name: String): String {
        val candidate = File(dir, name)
        if (!candidate.exists()) return name
        val dot = name.lastIndexOf('.')
        val stem = if (dot > 0) name.substring(0, dot) else name
        val ext = if (dot > 0) name.substring(dot) else ""
        var counter = 1
        while (counter < 1000) {
            val next = "$stem ($counter)$ext"
            if (!File(dir, next).exists()) return next
            counter++
        }
        return "${stem}_${System.currentTimeMillis()}$ext"
    }

    private fun sanitizeFileName(raw: String): String {
        val base = raw.substringAfterLast('/').substringAfterLast('\\')
            .replace(Regex("[\\x00-\\x1F<>:\"/\\\\|?*]"), "_")
            .trim()
            .trim('.')
        return base.ifEmpty { "audio_${System.currentTimeMillis()}.mp3" }.take(180)
    }

    private fun sanitizeRelativeSubdir(raw: String): String {
        val parts = raw.replace('\\', '/').split('/')
            .map { it.trim() }
            .filter { it.isNotEmpty() && it != "." && it != ".." }
            .map { it.replace(Regex("[\\x00-\\x1F<>:\"/\\\\|?*]"), "_") }
        return parts.joinToString("/")
    }

    private fun extensionOf(name: String): String {
        val dot = name.lastIndexOf('.')
        return if (dot >= 0 && dot < name.length - 1) {
            name.substring(dot + 1).lowercase(Locale.ROOT)
        } else ""
    }

    private fun normalizeDirPath(raw: String): String {
        return raw.replace('\\', '/').trimEnd('/').lowercase(Locale.ROOT)
    }

    private fun normalizeFilePath(raw: String): String {
        return raw.replace('\\', '/').lowercase(Locale.ROOT)
    }

    private fun matchesAnyRoot(filePath: String, roots: List<String>): Boolean {
        if (filePath.isBlank()) return false
        return roots.any { root ->
            filePath == root || filePath.startsWith("$root/")
        }
    }

    private fun cleanTag(value: String?, fallback: String): String {
        val trimmed = value?.trim()
        return if (trimmed.isNullOrEmpty() || trimmed.equals("<unknown>", ignoreCase = true)) {
            fallback
        } else {
            trimmed
        }
    }

    private fun sha1(input: String): String {
        val md = MessageDigest.getInstance("SHA-1")
        return md.digest(input.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
            .take(24)
    }

    private fun invalidateNoneMarkersForSidecar(sidecarName: String, safeSubdir: String) {
        val dir = if (safeSubdir.isEmpty()) publicMusicRoot else File(publicMusicRoot, safeSubdir)
        val stem = sidecarName.substringBeforeLast('.')
        val isFolderCover = stem.lowercase(Locale.ROOT) in setOf("cover", "folder", "album", "front")
        dir.listFiles()?.forEach { file ->
            if (!file.isFile || extensionOf(file.name) !in supportedExtensions) return@forEach
            if (isFolderCover || file.nameWithoutExtension == stem) {
                val noneMarker = File(artworkCacheDir, "${sha1(file.absolutePath)}.none")
                if (noneMarker.exists()) noneMarker.delete()
            }
        }
    }
}
