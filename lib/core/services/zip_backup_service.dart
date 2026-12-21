import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/playlist.dart';
import '../models/track.dart';
import '../utils/formatters.dart';
import 'database_service.dart';
import 'm3u_service.dart';
import 'media_store_service.dart';

enum ZipDuplicateStrategy {
  skip('Skip existing'),
  keepBoth('Keep both'),
  overwrite('Overwrite');

  final String label;
  const ZipDuplicateStrategy(this.label);
}

class ZipInspection {
  final String zipPath;
  final int audioCount;
  final int lyricsCount;
  final int playlistCount;
  final bool hasManifest;
  final int totalUncompressedBytes;
  final int skippedUnsafeEntries;

  const ZipInspection({
    required this.zipPath,
    required this.audioCount,
    required this.lyricsCount,
    required this.playlistCount,
    required this.hasManifest,
    required this.totalUncompressedBytes,
    required this.skippedUnsafeEntries,
  });
}

class ZipExportResult {
  final String savedPath;
  final String tempPath;
  final int audioCount;
  final int lyricsCount;
  final int playlistCount;
  final int zipSizeBytes;

  const ZipExportResult({
    required this.savedPath,
    required this.tempPath,
    required this.audioCount,
    required this.lyricsCount,
    required this.playlistCount,
    required this.zipSizeBytes,
  });
}

class ZipImportResult {
  final int importedAudioCount;
  final int importedLyricsCount;
  final int restoredPlaylistsCount;
  final int restoredLikesCount;
  final int skippedUnsafeCount;
  final List<String> savedPaths;

  const ZipImportResult({
    required this.importedAudioCount,
    required this.importedLyricsCount,
    required this.restoredPlaylistsCount,
    required this.restoredLikesCount,
    required this.skippedUnsafeCount,
    required this.savedPaths,
  });
}

class ZipProgress {
  final double fraction;
  final String status;

  const ZipProgress(this.fraction, this.status);
}

class ZipBackupService {
  static const manifestFileName = 'localtify_backup.json';
  static const _maxEntries = 10000;

  final MediaStoreService _mediaStore;
  final DatabaseService _db;
  final M3uService _m3u;

  ZipBackupService(this._mediaStore, this._db, this._m3u);

  Future<ZipExportResult> exportLibraryToZip({
    required List<LocalTrack> tracks,
    required List<UserPlaylist> playlists,
    required Set<String> likedPaths,
    required Map<String, TrackPlayStat> stats,
    required String musicFolderPath,
    bool includeMetadata = true,
    void Function(ZipProgress progress)? onProgress,
  }) async {
    final timestamp = DateFormat('yyyy-MM-dd_HHmm').format(DateTime.now());
    final zipFileName = 'Localtify_Backup_$timestamp.zip';
    final tempDir = await getTemporaryDirectory();
    final stagingDir = Directory(p.join(tempDir.path, 'zip_staging_$timestamp'));
    if (await stagingDir.exists()) {
      await stagingDir.delete(recursive: true);
    }
    await stagingDir.create(recursive: true);

    final outZipPath = p.join(tempDir.path, zipFileName);
    final encoder = ZipFileEncoder();
    encoder.create(outZipPath, level: ZipFileEncoder.gzip);

    var audioCount = 0;
    var lyricsCount = 0;
    var playlistCount = 0;

    final pathToZipKey = <String, String>{};
    final usedZipNames = <String>{};
    final normalizedMusicRoot = musicFolderPath.replaceAll('\\', '/').toLowerCase();

    try {
      final total = tracks.length + (includeMetadata ? playlists.length + 1 : 0);
      var completed = 0;

      for (final track in tracks) {
        final audioFile = File(track.filePath);
        if (!await audioFile.exists()) {
          completed++;
          continue;
        }

        final rel = _relativeArchivePathForTrack(
          track,
          normalizedMusicRoot,
          usedZipNames,
        );
        usedZipNames.add(rel.toLowerCase());
        pathToZipKey[track.filePath] = rel;

        onProgress?.call(
          ZipProgress(
            total == 0 ? 0.5 : completed / total,
            'Packing ${track.fileName} (${completed + 1}/${tracks.length})',
          ),
        );

        // Store audio uncompressed — MP3/M4A/FLAC are already compressed, so this is much faster.
        await encoder.addFile(audioFile, 'audio/$rel', ZipFileEncoder.store);
        audioCount++;

        // Pack matching .lrc lyrics sidecar if present.
        final lrcPath = p.join(
          p.dirname(track.filePath),
          '${p.basenameWithoutExtension(track.filePath)}.lrc',
        );
        final lrcFile = File(lrcPath);
        if (await lrcFile.exists()) {
          final lrcRel =
              '${p.posix.dirname(rel) == '.' ? '' : '${p.posix.dirname(rel)}/'}${p.posix.basenameWithoutExtension(rel)}.lrc';
          await encoder.addFile(lrcFile, 'lyrics/$lrcRel', ZipFileEncoder.gzip);
          lyricsCount++;
        }

        completed++;
      }

      if (includeMetadata) {
        final tracksByPath = {for (final t in tracks) t.filePath: t};
        final playlistsDir = Directory(p.join(stagingDir.path, 'playlists'));
        await playlistsDir.create(recursive: true);

        for (final playlist in playlists) {
          final m3uContent = _m3u.buildM3u8Content(playlist, tracksByPath);
          final safeName = '${sanitizeFileName(playlist.name, fallback: 'playlist')}.m3u8';
          final m3uFile = File(p.join(playlistsDir.path, safeName));
          await m3uFile.writeAsString(m3uContent);
          await encoder.addFile(m3uFile, 'playlists/$safeName', ZipFileEncoder.gzip);
          playlistCount++;
          completed++;
        }

        final feeds = await _db.loadRssFeeds();
        final manifest = <String, Object?>{
          'version': 1,
          'app': 'Localtify',
          'exportedAt': DateTime.now().toIso8601String(),
          'audioCount': audioCount,
          'lyricsCount': lyricsCount,
          'likedKeys': likedPaths
              .map((fp) => pathToZipKey[fp] ?? p.basename(fp))
              .toList(),
          'playlists': playlists
              .map(
                (pl) => {
                  'name': pl.name,
                  'description': pl.description,
                  'createdAtMs': pl.createdAtMs,
                  'updatedAtMs': pl.updatedAtMs,
                  'trackKeys': pl.trackPaths
                      .map((fp) => pathToZipKey[fp] ?? p.basename(fp))
                      .toList(),
                },
              )
              .toList(),
          'playStats': stats.values
              .map(
                (st) => {
                  'key': pathToZipKey[st.filePath] ?? p.basename(st.filePath),
                  'playCount': st.playCount,
                  'lastPlayedMs': st.lastPlayedMs,
                  'totalListenMs': st.totalListenMs,
                },
              )
              .toList(),
          'rssFeeds': feeds
              .map(
                (f) => {
                  'title': f.title,
                  'url': f.url,
                  'artworkUrl': f.artworkUrl,
                },
              )
              .toList(),
        };

        final manifestFile = File(p.join(stagingDir.path, manifestFileName));
        await manifestFile.writeAsString(
          const JsonEncoder.withIndent('  ').convert(manifest),
        );
        await encoder.addFile(
          manifestFile,
          manifestFileName,
          ZipFileEncoder.gzip,
        );
      }

      onProgress?.call(const ZipProgress(0.95, 'Finalizing ZIP archive...'));
      await encoder.close();

      final savedPath = await _mediaStore.saveZipToDownloads(
        sourcePath: outZipPath,
        fileName: zipFileName,
      );
      final zipSize = await File(outZipPath).length();

      onProgress?.call(const ZipProgress(1.0, 'Backup saved!'));
      return ZipExportResult(
        savedPath: savedPath,
        tempPath: outZipPath,
        audioCount: audioCount,
        lyricsCount: lyricsCount,
        playlistCount: playlistCount,
        zipSizeBytes: zipSize,
      );
    } catch (_) {
      try {
        await encoder.close();
      } catch (_) {}
      rethrow;
    } finally {
      if (await stagingDir.exists()) {
        await stagingDir.delete(recursive: true);
      }
    }
  }

  Future<ZipInspection> inspectZip(String zipPath) async {
    final input = InputFileStream(zipPath);
    try {
      final archive = ZipDecoder().decodeStream(input);
      var audioCount = 0;
      var lyricsCount = 0;
      var playlistCount = 0;
      var hasManifest = false;
      var totalBytes = 0;
      var unsafeCount = 0;

      for (final file in archive.files.take(_maxEntries)) {
        if (!file.isFile) continue;
        final safeRel = safeZipEntryPath(file.name);
        if (safeRel == null) {
          unsafeCount++;
          continue;
        }
        totalBytes += file.size;
        final lower = safeRel.toLowerCase();
        if (lower == manifestFileName) {
          hasManifest = true;
        } else if (lower.endsWith('.lrc')) {
          lyricsCount++;
        } else if (lower.endsWith('.m3u') || lower.endsWith('.m3u8')) {
          playlistCount++;
        } else if (supportedAudioExtensions.contains(extensionOfFile(lower))) {
          audioCount++;
        }
      }

      return ZipInspection(
        zipPath: zipPath,
        audioCount: audioCount,
        lyricsCount: lyricsCount,
        playlistCount: playlistCount,
        hasManifest: hasManifest,
        totalUncompressedBytes: totalBytes,
        skippedUnsafeEntries: unsafeCount,
      );
    } finally {
      await input.close();
    }
  }

  Future<ZipImportResult> importLibraryFromZip({
    required String zipPath,
    required ZipDuplicateStrategy duplicateStrategy,
    bool restoreMetadata = true,
    void Function(ZipProgress progress)? onProgress,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final extractTmp = Directory(
      p.join(tempDir.path, 'zip_import_${DateTime.now().millisecondsSinceEpoch}'),
    );
    await extractTmp.create(recursive: true);

    final input = InputFileStream(zipPath);
    final savedPaths = <String>[];
    final keyToSavedPath = <String, String>{};
    final nameToSavedPath = <String, String>{};
    var importedAudio = 0;
    var importedLyrics = 0;
    var restoredPlaylists = 0;
    var restoredLikes = 0;
    var skippedUnsafe = 0;

    try {
      onProgress?.call(const ZipProgress(0.05, 'Reading ZIP contents...'));
      final archive = ZipDecoder().decodeStream(input);
      final files = archive.files.where((f) => f.isFile).take(_maxEntries).toList();
      final total = files.isEmpty ? 1 : files.length;

      Map<String, dynamic>? manifest;

      for (var i = 0; i < files.length; i++) {
        final entry = files[i];
        final safeRel = safeZipEntryPath(entry.name);
        if (safeRel == null) {
          skippedUnsafe++;
          continue;
        }
        final lower = safeRel.toLowerCase();

        if (lower == manifestFileName) {
          try {
            final bytes = entry.content as List<int>;
            manifest = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
          } catch (_) {}
          continue;
        }

        final ext = extensionOfFile(safeRel);
        if (supportedAudioExtensions.contains(ext)) {
          final stripped = safeRel.toLowerCase().startsWith('audio/')
              ? safeRel.substring(6)
              : safeRel;
          final parts = stripped.split('/');
          final fileName = sanitizeFileName(parts.last);
          final subdir = parts.length > 1
              ? sanitizeRelativeSubpath(parts.sublist(0, parts.length - 1).join('/'))
              : '';

          onProgress?.call(
            ZipProgress(
              0.1 + 0.78 * (i / total),
              'Importing $fileName (${i + 1}/$total)',
            ),
          );

          final tempFile = File(p.join(extractTmp.path, 'entry_$i.$ext'));
          final outStream = OutputFileStream(tempFile.path);
          try {
            entry.writeContent(outStream, freeMemory: true);
          } finally {
            await outStream.close();
          }

          final folderInfo = await _mediaStore.ensureMusicFolder();
          final prospectivePath = subdir.isEmpty
              ? p.join(folderInfo.musicFolderPath, fileName)
              : p.join(folderInfo.musicFolderPath, subdir, fileName);

          String finalPath;
          if (duplicateStrategy == ZipDuplicateStrategy.skip &&
              await File(prospectivePath).exists()) {
            finalPath = prospectivePath;
          } else {
            finalPath = await _mediaStore.saveAudioFile(
              sourcePath: tempFile.path,
              fileName: fileName,
              relativeSubdir: subdir,
              overwrite: duplicateStrategy == ZipDuplicateStrategy.overwrite,
            );
            importedAudio++;
            savedPaths.add(finalPath);
          }

          keyToSavedPath[stripped.toLowerCase()] = finalPath;
          keyToSavedPath[safeRel.toLowerCase()] = finalPath;
          nameToSavedPath[fileName.toLowerCase()] = finalPath;

          if (await tempFile.exists()) {
            await tempFile.delete();
          }
        } else if (ext == 'lrc') {
          final stripped = safeRel.toLowerCase().startsWith('lyrics/')
              ? safeRel.substring(7)
              : safeRel;
          final parts = stripped.split('/');
          final fileName = sanitizeFileName(parts.last);
          final subdir = parts.length > 1
              ? sanitizeRelativeSubpath(parts.sublist(0, parts.length - 1).join('/'))
              : '';

          final tempFile = File(p.join(extractTmp.path, 'lrc_$i.lrc'));
          final outStream = OutputFileStream(tempFile.path);
          try {
            entry.writeContent(outStream, freeMemory: true);
          } finally {
            await outStream.close();
          }

          await _mediaStore.saveSidecarFile(
            sourcePath: tempFile.path,
            fileName: fileName,
            relativeSubdir: subdir,
            mimeType: 'text/plain',
            overwrite: duplicateStrategy != ZipDuplicateStrategy.skip,
          );
          importedLyrics++;
          if (await tempFile.exists()) {
            await tempFile.delete();
          }
        }
      }

      if (savedPaths.isNotEmpty) {
        await _mediaStore.scanPaths(savedPaths);
      }

      if (restoreMetadata && manifest != null) {
        onProgress?.call(const ZipProgress(0.92, 'Restoring playlists & likes...'));
        String? resolveKey(String rawKey) {
          final norm = rawKey.replaceAll('\\', '/').toLowerCase();
          return keyToSavedPath[norm] ??
              nameToSavedPath[norm.split('/').last];
        }

        final likes = (manifest['likedKeys'] as List<dynamic>? ?? const [])
            .whereType<String>();
        for (final key in likes) {
          final resolved = resolveKey(key);
          if (resolved != null) {
            await _db.setLiked(resolved, true);
            restoredLikes++;
          }
        }

        final existingPlaylists = {
          for (final pl in await _db.loadPlaylists()) pl.name.toLowerCase(): pl,
        };
        final playlistsJson =
            (manifest['playlists'] as List<dynamic>? ?? const [])
                .whereType<Map<String, dynamic>>();
        for (final plMap in playlistsJson) {
          final name = (plMap['name'] as String?)?.trim() ?? '';
          if (name.isEmpty) continue;
          final desc = (plMap['description'] as String?) ?? '';
          final resolvedTracks =
              (plMap['trackKeys'] as List<dynamic>? ?? const [])
                  .whereType<String>()
                  .map(resolveKey)
                  .whereType<String>()
                  .toList();
          if (resolvedTracks.isEmpty) continue;
          final existing = existingPlaylists[name.toLowerCase()];
          final pid = existing?.id ?? await _db.createPlaylist(name, description: desc);
          await _db.replacePlaylistTracks(pid, resolvedTracks);
          restoredPlaylists++;
        }

        final statsJson = (manifest['playStats'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>();
        for (final st in statsJson) {
          final rawKey = st['key'] as String?;
          if (rawKey == null) continue;
          final resolved = resolveKey(rawKey);
          if (resolved == null) continue;
          await _db.mergePlayStat(
            TrackPlayStat(
              filePath: resolved,
              playCount: (st['playCount'] as num?)?.toInt() ?? 0,
              lastPlayedMs: (st['lastPlayedMs'] as num?)?.toInt() ?? 0,
              totalListenMs: (st['totalListenMs'] as num?)?.toInt() ?? 0,
            ),
          );
        }

        final feedsJson = (manifest['rssFeeds'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>();
        for (final feed in feedsJson) {
          final url = (feed['url'] as String?) ?? '';
          if (!isValidHttpUrl(url)) continue;
          await _db.upsertRssFeed(
            title: (feed['title'] as String?) ?? url,
            url: url,
            artworkUrl: feed['artworkUrl'] as String?,
          );
        }
      }

      onProgress?.call(const ZipProgress(1.0, 'Import complete!'));
      return ZipImportResult(
        importedAudioCount: importedAudio,
        importedLyricsCount: importedLyrics,
        restoredPlaylistsCount: restoredPlaylists,
        restoredLikesCount: restoredLikes,
        skippedUnsafeCount: skippedUnsafe,
        savedPaths: savedPaths,
      );
    } finally {
      await input.close();
      if (await extractTmp.exists()) {
        await extractTmp.delete(recursive: true);
      }
    }
  }

  /// Validates an archive entry path against Zip-Slip traversal attacks.
  static String? safeZipEntryPath(String rawName) {
    final normalized = rawName.replaceAll('\\', '/').trim();
    if (normalized.isEmpty) return null;
    if (normalized.startsWith('/')) return null;
    if (RegExp(r'^[a-zA-Z]:').hasMatch(normalized)) return null;
    if (normalized.contains('\x00')) return null;
    final segments = normalized.split('/');
    final clean = <String>[];
    for (final seg in segments) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') return null;
      clean.add(seg);
    }
    if (clean.isEmpty) return null;
    return clean.join('/');
  }

  String _relativeArchivePathForTrack(
    LocalTrack track,
    String normalizedMusicRoot,
    Set<String> used,
  ) {
    final normPath = track.filePath.replaceAll('\\', '/');
    String rel;
    if (normPath.toLowerCase().startsWith('$normalizedMusicRoot/')) {
      rel = normPath.substring(normalizedMusicRoot.length + 1);
    } else {
      rel = sanitizeFileName(track.fileName);
    }
    final sanitized = sanitizeRelativeSubpath(rel);
    final candidate = sanitized.isEmpty ? sanitizeFileName(track.fileName) : sanitized;
    if (!used.contains(candidate.toLowerCase())) return candidate;

    final dot = candidate.lastIndexOf('.');
    final stem = dot > 0 ? candidate.substring(0, dot) : candidate;
    final ext = dot > 0 ? candidate.substring(dot) : '';
    var i = 1;
    while (used.contains('$stem ($i)$ext'.toLowerCase())) {
      i++;
    }
    return '$stem ($i)$ext';
  }
}
