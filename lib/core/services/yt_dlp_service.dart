import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

class YtDlpProgressEvent {
  final String taskId;
  final double progress;
  final int etaSeconds;
  final String line;

  const YtDlpProgressEvent({
    required this.taskId,
    required this.progress,
    required this.etaSeconds,
    required this.line,
  });

  factory YtDlpProgressEvent.fromMap(Map<Object?, Object?> map) {
    final rawProgress = (map['progress'] as num?)?.toDouble() ?? 0.0;
    return YtDlpProgressEvent(
      taskId: (map['taskId'] as String?) ?? '',
      progress: rawProgress.isNaN || rawProgress.isInfinite
          ? 0.0
          : rawProgress.clamp(0.0, 100.0),
      etaSeconds: (map['etaSeconds'] as num?)?.toInt() ?? -1,
      line: (map['line'] as String?) ?? '',
    );
  }
}

class YtDlpDownloadResult {
  final String filePath;
  final int fileSizeBytes;
  final String ext;
  final String? title;
  final String? artist;
  final String? album;
  final int durationMs;
  final String? artworkUrl;
  final bool hasEmbeddedArtwork;
  final String? thumbnailPath;

  const YtDlpDownloadResult({
    required this.filePath,
    required this.fileSizeBytes,
    required this.ext,
    this.title,
    this.artist,
    this.album,
    this.durationMs = 0,
    this.artworkUrl,
    this.hasEmbeddedArtwork = false,
    this.thumbnailPath,
  });

  factory YtDlpDownloadResult.fromMap(Map<Object?, Object?> map) {
    return YtDlpDownloadResult(
      filePath: (map['filePath'] as String?) ?? '',
      fileSizeBytes: (map['fileSizeBytes'] as num?)?.toInt() ?? 0,
      ext: ((map['ext'] as String?) ?? 'mp3').toLowerCase(),
      title: _cleanOptional(map['title']),
      artist: _cleanOptional(map['artist']),
      album: _cleanOptional(map['album']),
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      artworkUrl: _cleanOptional(map['artworkUrl']),
      hasEmbeddedArtwork: map['hasEmbeddedArtwork'] == true,
      thumbnailPath: _cleanOptional(map['thumbnailPath']),
    );
  }

  static String? _cleanOptional(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

class YtDlpUpdateResult {
  final String status;
  final String version;

  const YtDlpUpdateResult({
    required this.status,
    required this.version,
  });

  bool get isUpdated => status.toUpperCase() == 'DONE';
  bool get isAlreadyUpToDate => status.toUpperCase() == 'ALREADY_UP_TO_DATE';
}

class YtDlpPlaylistEntry {
  final String url;
  final String title;
  final String artist;
  final int durationMs;
  final String? thumbnailUrl;

  const YtDlpPlaylistEntry({
    required this.url,
    required this.title,
    required this.artist,
    this.durationMs = 0,
    this.thumbnailUrl,
  });

  factory YtDlpPlaylistEntry.fromMap(Map<Object?, Object?> map) {
    return YtDlpPlaylistEntry(
      url: (map['url'] as String?)?.trim() ?? '',
      title: (map['title'] as String?)?.trim() ?? 'Track',
      artist: (map['artist'] as String?)?.trim() ?? '',
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      thumbnailUrl: YtDlpDownloadResult._cleanOptional(map['thumbnailUrl']),
    );
  }
}

class YtDlpPlaylistResult {
  final String title;
  final List<YtDlpPlaylistEntry> entries;
  final bool truncated;

  const YtDlpPlaylistResult({
    required this.title,
    required this.entries,
    this.truncated = false,
  });

  factory YtDlpPlaylistResult.fromMap(Map<Object?, Object?> map) {
    final rawEntries = map['entries'];
    final parsed = <YtDlpPlaylistEntry>[];
    if (rawEntries is List) {
      for (final item in rawEntries) {
        if (item is Map) {
          final entry =
              YtDlpPlaylistEntry.fromMap(item.cast<Object?, Object?>());
          if (entry.url.isNotEmpty) {
            parsed.add(entry);
          }
        }
      }
    }
    return YtDlpPlaylistResult(
      title: (map['title'] as String?)?.trim().isNotEmpty == true
          ? (map['title'] as String).trim()
          : 'Playlist',
      entries: parsed,
      truncated: map['truncated'] == true,
    );
  }
}

class YtDlpCancelledException implements Exception {
  final String message;
  const YtDlpCancelledException([this.message = 'Cancelled']);

  @override
  String toString() => message;
}

class YtDlpService {
  static const _methodChannel = MethodChannel('com.localtify/yt_dlp');
  static const _progressChannel = EventChannel('com.localtify/yt_dlp_progress');

  Stream<YtDlpProgressEvent>? _progressStream;

  bool get isSupported => Platform.isAndroid;

  Stream<YtDlpProgressEvent> get progressStream {
    if (!isSupported) return const Stream.empty();
    return _progressStream ??= _progressChannel
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map((event) => YtDlpProgressEvent.fromMap(event as Map<Object?, Object?>));
  }

  Future<String?> init() async {
    _ensureSupported();
    return _methodChannel.invokeMethod<String>('init');
  }

  Future<String?> getVersion() async {
    if (!isSupported) return null;
    return _methodChannel.invokeMethod<String>('getVersion');
  }

  Future<YtDlpUpdateResult> updateYtDlp({String channel = 'stable'}) async {
    _ensureSupported();
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'updateYtDlp',
        {'channel': channel},
      );
      return YtDlpUpdateResult(
        status: (raw?['status'] as String?) ?? 'UNKNOWN',
        version: (raw?['version'] as String?) ?? '',
      );
    } on PlatformException catch (e) {
      throw FormatException(e.message ?? 'Failed to update yt-dlp.');
    }
  }

  Future<YtDlpPlaylistResult> extractPlaylist({
    required String url,
    int maxEntries = 100,
  }) async {
    _ensureSupported();
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'extractPlaylist',
        {
          'url': url,
          'maxEntries': maxEntries,
        },
      );
      if (raw == null) {
        throw const FormatException('Could not read playlist info.');
      }
      return YtDlpPlaylistResult.fromMap(raw);
    } on PlatformException catch (e) {
      throw FormatException(e.message ?? 'Failed to read playlist.');
    }
  }

  Future<YtDlpDownloadResult> downloadAudio({
    required String url,
    required String taskId,
    required String outputDir,
    String audioFormat = 'mp3',
    bool embedMetadata = true,
    bool embedThumbnail = true,
    String displayTitle = '',
  }) async {
    _ensureSupported();
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'downloadAudio',
        {
          'url': url,
          'taskId': taskId,
          'outputDir': outputDir,
          'audioFormat': audioFormat,
          'embedMetadata': embedMetadata,
          'embedThumbnail': embedThumbnail,
          'displayTitle': displayTitle,
        },
      );
      if (raw == null) {
        throw const FormatException('yt-dlp returned no download result.');
      }
      final result = YtDlpDownloadResult.fromMap(raw);
      if (result.filePath.isEmpty) {
        throw const FormatException('yt-dlp finished without an output file.');
      }
      return result;
    } on PlatformException catch (e) {
      if (e.code == 'CANCELLED') {
        throw YtDlpCancelledException(e.message ?? 'Cancelled');
      }
      throw FormatException(e.message ?? 'yt-dlp download failed.');
    }
  }

  Future<bool> cancelDownload(String taskId) async {
    if (!isSupported) return false;
    try {
      final result = await _methodChannel.invokeMethod<bool>(
        'cancelDownload',
        {'taskId': taskId},
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> showDownloadFinishedNotification({
    required String title,
    required String message,
    bool isError = false,
  }) async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<bool>(
        'showDownloadFinishedNotification',
        {
          'title': title,
          'message': message,
          'isError': isError,
        },
      );
    } catch (_) {}
  }

  Future<void> clearDownloadProgressNotification() async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<bool>(
        'clearDownloadProgressNotification',
      );
    } catch (_) {}
  }

  void _ensureSupported() {
    if (!isSupported) {
      throw UnsupportedError('yt-dlp downloads are currently supported on Android only.');
    }
  }
}
