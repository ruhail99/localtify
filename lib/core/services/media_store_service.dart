import 'dart:io';

import 'package:flutter/services.dart';

import '../models/track.dart';

class MusicFolderInfo {
  final String musicFolderPath;
  final String relativePath;
  final String playlistsPath;
  final String downloadsFolderPath;

  const MusicFolderInfo({
    required this.musicFolderPath,
    required this.relativePath,
    required this.playlistsPath,
    required this.downloadsFolderPath,
  });

  static const fallback = MusicFolderInfo(
    musicFolderPath: '/storage/emulated/0/Music/Localtify',
    relativePath: 'Music/Localtify/',
    playlistsPath: '/storage/emulated/0/Music/Localtify/Playlists',
    downloadsFolderPath: '/storage/emulated/0/Download/Localtify',
  );
}

class StorageStats {
  final int freeBytes;
  final int totalBytes;

  const StorageStats({required this.freeBytes, required this.totalBytes});
}

class EmbedArtworkResult {
  final bool embedded;
  final String? artworkPath;

  const EmbedArtworkResult({
    required this.embedded,
    this.artworkPath,
  });
}

class UpdateTrackTagsResult {
  final bool embedded;
  final bool mediaStoreUpdated;

  const UpdateTrackTagsResult({
    required this.embedded,
    required this.mediaStoreUpdated,
  });
}

class MediaStoreService {
  static const _channel = MethodChannel('com.localtify/media_store');

  bool get _isAndroid => Platform.isAndroid;

  Future<MusicFolderInfo> ensureMusicFolder() async {
    if (!_isAndroid) return MusicFolderInfo.fallback;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('ensureMusicFolder');
      if (raw == null) return MusicFolderInfo.fallback;
      return MusicFolderInfo(
        musicFolderPath: (raw['musicFolderPath'] as String?) ??
            MusicFolderInfo.fallback.musicFolderPath,
        relativePath: (raw['relativePath'] as String?) ??
            MusicFolderInfo.fallback.relativePath,
        playlistsPath: (raw['playlistsPath'] as String?) ??
            MusicFolderInfo.fallback.playlistsPath,
        downloadsFolderPath: (raw['downloadsFolderPath'] as String?) ??
            MusicFolderInfo.fallback.downloadsFolderPath,
      );
    } catch (_) {
      return MusicFolderInfo.fallback;
    }
  }

  Future<List<LocalTrack>> scanTracks({
    List<String> extraFolders = const [],
    bool includeAllMusic = false,
  }) async {
    if (!_isAndroid) return const [];
    final raw = await _channel.invokeListMethod<dynamic>('scanTracks', {
      'folders': extraFolders,
      'includeAllMusic': includeAllMusic,
    });
    if (raw == null) return const [];
    return raw
        .whereType<Map<Object?, Object?>>()
        .map(LocalTrack.fromMap)
        .toList();
  }

  Future<String?> getArtwork(String path, String cacheKey) async {
    if (!_isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('getArtwork', {
        'path': path,
        'cacheKey': cacheKey,
      });
    } catch (_) {
      return null;
    }
  }

  Future<EmbedArtworkResult> embedArtwork({
    required String audioPath,
    required String imagePath,
    bool saveSidecarOnFallback = true,
  }) async {
    if (!_isAndroid) return const EmbedArtworkResult(embedded: false);
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'embedArtwork',
        {
          'audioPath': audioPath,
          'imagePath': imagePath,
          'saveSidecarOnFallback': saveSidecarOnFallback,
        },
      );
      return EmbedArtworkResult(
        embedded: raw?['embedded'] == true,
        artworkPath: raw?['artworkPath'] as String?,
      );
    } catch (_) {
      return const EmbedArtworkResult(embedded: false);
    }
  }

  Future<UpdateTrackTagsResult> updateTrackTags({
    required String audioPath,
    required String title,
    required String artist,
    required String album,
    String? genre,
  }) async {
    if (!_isAndroid) {
      return const UpdateTrackTagsResult(
        embedded: false,
        mediaStoreUpdated: false,
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'updateTrackTags',
        {
          'audioPath': audioPath,
          'title': title,
          'artist': artist,
          'album': album,
          'genre': genre,
        },
      );
      return UpdateTrackTagsResult(
        embedded: raw?['embedded'] == true,
        mediaStoreUpdated: raw?['mediaStoreUpdated'] == true,
      );
    } catch (_) {
      return const UpdateTrackTagsResult(
        embedded: false,
        mediaStoreUpdated: false,
      );
    }
  }

  Future<String> saveAudioFile({
    required String sourcePath,
    required String fileName,
    String relativeSubdir = '',
    String? mimeType,
    bool overwrite = false,
  }) async {
    if (!_isAndroid) return sourcePath;
    final saved = await _channel.invokeMethod<String>('saveAudioFile', {
      'sourcePath': sourcePath,
      'fileName': fileName,
      'relativeSubdir': relativeSubdir,
      'mimeType': mimeType,
      'overwrite': overwrite,
    });
    if (saved == null || saved.isEmpty) {
      throw StateError('Failed to save $fileName to Music/Localtify/');
    }
    return saved;
  }

  Future<String> saveSidecarFile({
    required String sourcePath,
    required String fileName,
    String relativeSubdir = '',
    String mimeType = 'text/plain',
    bool overwrite = true,
  }) async {
    if (!_isAndroid) return sourcePath;
    final saved = await _channel.invokeMethod<String>('saveSidecarFile', {
      'sourcePath': sourcePath,
      'fileName': fileName,
      'relativeSubdir': relativeSubdir,
      'mimeType': mimeType,
      'overwrite': overwrite,
    });
    return saved ?? sourcePath;
  }

  Future<String> saveZipToDownloads({
    required String sourcePath,
    required String fileName,
  }) async {
    if (!_isAndroid) return sourcePath;
    final saved = await _channel.invokeMethod<String>('saveZipToDownloads', {
      'sourcePath': sourcePath,
      'fileName': fileName,
    });
    if (saved == null || saved.isEmpty) {
      throw StateError('Failed to save $fileName to Download/Localtify/');
    }
    return saved;
  }

  Future<bool> deleteAudioFile(String path) async {
    if (!_isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>('deleteAudioFile', {
        'path': path,
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> scanPaths(List<String> paths) async {
    if (!_isAndroid || paths.isEmpty) return;
    try {
      await _channel.invokeMethod<bool>('scanPaths', {'paths': paths});
    } catch (_) {
      // Ignore scanner errors gracefully.
    }
  }

  Future<StorageStats> getStorageStats() async {
    if (!_isAndroid) return const StorageStats(freeBytes: 0, totalBytes: 0);
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getStorageStats');
      return StorageStats(
        freeBytes: (raw?['freeBytes'] as num?)?.toInt() ?? 0,
        totalBytes: (raw?['totalBytes'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return const StorageStats(freeBytes: 0, totalBytes: 0);
    }
  }

  Future<bool> openAppSettings() async {
    if (!_isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openAppSettings');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}
