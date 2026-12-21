import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/remote_track.dart';
import '../models/track.dart';
import '../utils/formatters.dart';
import 'cover_art_service.dart';
import 'lyrics_service.dart';
import 'media_store_service.dart';
import 'yt_dlp_service.dart';

class DownloadResult {
  final String savedPath;
  final RemoteTrack resolvedTrack;

  const DownloadResult({
    required this.savedPath,
    required this.resolvedTrack,
  });
}

class DownloadService {
  final MediaStoreService _mediaStore;
  final YtDlpService _ytDlp;
  final CoverArtService _coverArt;
  final LyricsService? _lyricsService;
  final Dio _lyricsDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 60),
      followRedirects: true,
      maxRedirects: 5,
      headers: const {'User-Agent': 'Localtify/1.0 (Android)'},
    ),
  );
  final Set<String> _cancelledTaskIds = {};

  DownloadService(
    this._mediaStore,
    this._ytDlp,
    this._coverArt, {
    LyricsService? lyricsService,
  }) : _lyricsService = lyricsService;

  Future<bool> cancel(String taskId) {
    _cancelledTaskIds.add(taskId);
    return _ytDlp.cancelDownload(taskId);
  }

  Future<DownloadResult> downloadTrack({
    required String taskId,
    required RemoteTrack track,
    required bool autoDownloadLyrics,
    required void Function(double progress, int etaSeconds, String line)
        onProgress,
    required void Function() onSaving,
    String? notificationTitle,
  }) async {
    if (!isValidHttpUrl(track.audioUrl)) {
      throw const FormatException('Only http:// and https:// URLs are supported.');
    }
    if (_cancelledTaskIds.contains(taskId)) {
      _cancelledTaskIds.remove(taskId);
      throw const YtDlpCancelledException();
    }

    final tempDir = await getTemporaryDirectory();
    final safeId = taskId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final taskDir = Directory(
      p.join(tempDir.path, 'ytdlp_${DateTime.now().millisecondsSinceEpoch}_$safeId'),
    );
    await taskDir.create(recursive: true);

    StreamSubscription<YtDlpProgressEvent>? progressSub;
    try {
      progressSub = _ytDlp.progressStream
          .where((event) => event.taskId == taskId)
          .listen((event) {
        onProgress(
          (event.progress / 100.0).clamp(0.0, 1.0),
          event.etaSeconds,
          event.line,
        );
      });

      final dlResult = await _ytDlp.downloadAudio(
        url: track.audioUrl,
        taskId: taskId,
        outputDir: taskDir.path,
        audioFormat: 'mp3',
        embedMetadata: true,
        embedThumbnail: true,
        displayTitle: notificationTitle ?? track.title,
      );

      if (_cancelledTaskIds.contains(taskId)) {
        throw const YtDlpCancelledException();
      }

      var resolvedTrack = _mergeMetadata(track, dlResult);
      final fileName = sanitizeFileName(
        resolvedTrack.suggestedFileNameWithExtension(dlResult.ext),
      );

      String? fallbackSidecarImagePath;
      if (!dlResult.hasEmbeddedArtwork) {
        final coverInfo = await _ensureCoverImage(
          taskDir: taskDir,
          dlResult: dlResult,
          original: track,
          resolved: resolvedTrack,
        );
        if (coverInfo.artworkUrl != null && resolvedTrack.artworkUrl == null) {
          resolvedTrack = resolvedTrack.copyWith(artworkUrl: coverInfo.artworkUrl);
        }
        if (coverInfo.localPath != null) {
          final embedResult = await _mediaStore.embedArtwork(
            audioPath: dlResult.filePath,
            imagePath: coverInfo.localPath!,
            saveSidecarOnFallback: false,
          );
          if (!embedResult.embedded) {
            fallbackSidecarImagePath = coverInfo.localPath;
          }
        }
      }

      onSaving();
      final savedPath = await _mediaStore.saveAudioFile(
        sourcePath: dlResult.filePath,
        fileName: fileName,
        mimeType: _mimeTypeForExtension(dlResult.ext),
        overwrite: false,
      );

      if (fallbackSidecarImagePath != null) {
        try {
          final ext = extensionOfFile(fallbackSidecarImagePath);
          final sidecarExt =
              const {'jpg', 'jpeg', 'png', 'webp'}.contains(ext) ? ext : 'jpg';
          final artName = '${p.basenameWithoutExtension(savedPath)}.$sidecarExt';
          await _mediaStore.saveSidecarFile(
            sourcePath: fallbackSidecarImagePath,
            fileName: artName,
            mimeType: sidecarExt == 'png'
                ? 'image/png'
                : sidecarExt == 'webp'
                    ? 'image/webp'
                    : 'image/jpeg',
            overwrite: true,
          );
        } catch (_) {
          // Sidecar artwork is optional; never fail the audio download.
        }
      }

      if (autoDownloadLyrics) {
        if (track.lyricsUrl != null && isValidHttpUrl(track.lyricsUrl!)) {
          try {
            final lrcName = '${p.basenameWithoutExtension(savedPath)}.lrc';
            final lrcTemp = p.join(
              taskDir.path,
              'dl_lrc_${DateTime.now().millisecondsSinceEpoch}.lrc',
            );
            await _lyricsDio.download(track.lyricsUrl!, lrcTemp);
            await _mediaStore.saveSidecarFile(
              sourcePath: lrcTemp,
              fileName: lrcName,
              mimeType: 'text/plain',
              overwrite: true,
            );
          } catch (_) {
            // Lyrics are optional; never fail the audio download.
          }
        } else if (_lyricsService != null) {
          try {
            final tempTrack = LocalTrack(
              id: resolvedTrack.id,
              title: resolvedTrack.title,
              artist: resolvedTrack.artist,
              album: resolvedTrack.album,
              durationMs: resolvedTrack.durationMs,
              filePath: savedPath,
              contentUri: '',
              fileName: p.basename(savedPath),
              folderPath: p.dirname(savedPath),
              folderName: 'Localtify',
              fileSizeBytes: resolvedTrack.fileSizeBytes,
              dateAddedMs: 0,
              dateModifiedMs: 0,
            );
            await _lyricsService.fetchAndSaveForTrack(tempTrack);
          } catch (_) {
            // Auto-lyrics lookup is best-effort.
          }
        }
      }

      return DownloadResult(
        savedPath: savedPath,
        resolvedTrack: resolvedTrack,
      );
    } finally {
      _cancelledTaskIds.remove(taskId);
      await progressSub?.cancel();
      if (await taskDir.exists()) {
        try {
          await taskDir.delete(recursive: true);
        } catch (_) {
          // Best-effort temp cleanup.
        }
      }
    }
  }

  Future<({String? localPath, String? artworkUrl})> _ensureCoverImage({
    required Directory taskDir,
    required YtDlpDownloadResult dlResult,
    required RemoteTrack original,
    required RemoteTrack resolved,
  }) async {
    if (dlResult.thumbnailPath != null &&
        await File(dlResult.thumbnailPath!).exists()) {
      return (localPath: dlResult.thumbnailPath, artworkUrl: resolved.artworkUrl);
    }

    final candidateUrls = <String>[
      if (original.artworkUrl != null && isValidHttpUrl(original.artworkUrl!))
        original.artworkUrl!,
      if (dlResult.artworkUrl != null &&
          dlResult.artworkUrl != original.artworkUrl &&
          isValidHttpUrl(dlResult.artworkUrl!))
        dlResult.artworkUrl!,
    ];

    for (final url in candidateUrls) {
      final path = p.join(taskDir.path, 'cover_candidate_${url.hashCode.abs()}.img');
      final downloaded = await _coverArt.downloadImage(url: url, targetPath: path);
      if (downloaded != null) {
        return (localPath: downloaded, artworkUrl: url);
      }
    }

    final searchedUrl = await _coverArt.searchCoverArtUrl(
      title: resolved.title,
      artist: resolved.artist,
    );
    if (searchedUrl != null) {
      final path = p.join(taskDir.path, 'cover_itunes.jpg');
      final downloaded =
          await _coverArt.downloadImage(url: searchedUrl, targetPath: path);
      if (downloaded != null) {
        return (localPath: downloaded, artworkUrl: searchedUrl);
      }
    }

    return (localPath: null, artworkUrl: resolved.artworkUrl);
  }

  RemoteTrack _mergeMetadata(RemoteTrack original, YtDlpDownloadResult result) {
    final preferExtracted = original.preferExtractedMetadata;
    final title = (preferExtracted && result.title != null)
        ? result.title!
        : (original.title.trim().isEmpty && result.title != null
            ? result.title!
            : original.title);
    final artist = (preferExtracted && result.artist != null)
        ? result.artist!
        : (original.artist.trim().isEmpty && result.artist != null
            ? result.artist!
            : original.artist);
    final album = (preferExtracted && result.album != null)
        ? result.album!
        : original.album;
    return original.copyWith(
      title: title,
      artist: artist,
      album: album,
      durationMs: original.durationMs > 0 ? original.durationMs : result.durationMs,
      artworkUrl: original.artworkUrl ?? result.artworkUrl,
      format: result.ext.toUpperCase(),
      fileSizeBytes: result.fileSizeBytes > 0
          ? result.fileSizeBytes
          : original.fileSizeBytes,
      preferExtractedMetadata: false,
    );
  }

  String? _mimeTypeForExtension(String ext) {
    return switch (ext.toLowerCase()) {
      'mp3' => 'audio/mpeg',
      'm4a' => 'audio/mp4',
      'aac' => 'audio/aac',
      'flac' => 'audio/flac',
      'ogg' => 'audio/ogg',
      'opus' => 'audio/opus',
      'wav' => 'audio/wav',
      'webm' => 'audio/webm',
      _ => null,
    };
  }
}
