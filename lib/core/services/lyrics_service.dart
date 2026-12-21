import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/lyrics.dart';
import '../models/track.dart';
import '../utils/formatters.dart';
import 'media_store_service.dart';

class LyricsService {
  final MediaStoreService _mediaStore;

  LyricsService(this._mediaStore);

  Future<LyricsDocument?> loadForTrack(LocalTrack track) async {
    final candidates = <String>[];
    if (track.filePath.isNotEmpty) {
      final dir = p.dirname(track.filePath);
      final stem = p.basenameWithoutExtension(track.filePath);
      candidates.add(p.join(dir, '$stem.lrc'));
      candidates.add(p.join(dir, '$stem.LRC'));
    }

    for (final candidate in candidates) {
      final file = File(candidate);
      if (await file.exists()) {
        try {
          final raw = await file.readAsString();
          if (raw.trim().isNotEmpty) {
            return LyricsDocument.parse(raw, sourcePath: file.path);
          }
        } catch (_) {
          // Try next candidate.
        }
      }
    }

    // Also check app-side fallback lyrics cache (if scoped storage prevented sidecar write).
    try {
      final extDir = await getApplicationDocumentsDirectory();
      final fallback = File(p.join(extDir.path, 'lyrics', '${track.id}.lrc'));
      if (await fallback.exists()) {
        final raw = await fallback.readAsString();
        if (raw.trim().isNotEmpty) {
          return LyricsDocument.parse(raw, sourcePath: fallback.path);
        }
      }
    } catch (_) {}

    return null;
  }

  Future<String> saveForTrack(LocalTrack track, String rawLyrics) async {
    final stem = sanitizeFileName(
      p.basenameWithoutExtension(track.fileName),
      fallback: track.id,
    );
    final fileName = '$stem.lrc';

    final tempDir = await getTemporaryDirectory();
    final tempFile = File(p.join(tempDir.path, fileName));
    await tempFile.writeAsString(rawLyrics);

    // Derive subdir inside Music/Localtify if applicable.
    final normalizedPath = track.filePath.replaceAll('\\', '/');
    const marker = '/Music/Localtify/';
    var subdir = '';
    final idx = normalizedPath.toLowerCase().indexOf(marker.toLowerCase());
    if (idx >= 0) {
      final rel = normalizedPath.substring(idx + marker.length);
      final parent = p.posix.dirname(rel);
      if (parent != '.' && parent.isNotEmpty) subdir = parent;
    }

    try {
      return await _mediaStore.saveSidecarFile(
        sourcePath: tempFile.path,
        fileName: fileName,
        relativeSubdir: subdir,
        mimeType: 'text/plain',
        overwrite: true,
      );
    } catch (_) {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docs.path, 'lyrics'));
      if (!await dir.exists()) await dir.create(recursive: true);
      final fallback = File(p.join(dir.path, '${track.id}.lrc'));
      await fallback.writeAsString(rawLyrics);
      return fallback.path;
    } finally {
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
    }
  }
}
