import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/lyrics.dart';
import '../models/track.dart';
import '../utils/formatters.dart';
import 'cover_art_service.dart';
import 'media_store_service.dart';

class LyricsFetchResult {
  final bool found;
  final bool synced;
  final String? savedPath;
  final LyricsDocument? document;
  final String? message;

  const LyricsFetchResult({
    required this.found,
    this.synced = false,
    this.savedPath,
    this.document,
    this.message,
  });
}

class LyricsService {
  final MediaStoreService _mediaStore;
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      headers: const {'User-Agent': 'Localtify/1.0 (https://localtify.app)'},
    ),
  );

  LyricsService(this._mediaStore);

  Future<bool> hasLocalLyrics(LocalTrack track) async {
    if (track.filePath.isNotEmpty) {
      final dir = p.dirname(track.filePath);
      final stem = p.basenameWithoutExtension(track.filePath);
      for (final ext in const ['.lrc', '.LRC']) {
        final file = File(p.join(dir, '$stem$ext'));
        if (await file.exists()) {
          try {
            if (await file.length() > 0) return true;
          } catch (_) {}
        }
      }
    }
    try {
      final extDir = await getApplicationDocumentsDirectory();
      final fallback = File(p.join(extDir.path, 'lyrics', '${track.id}.lrc'));
      if (await fallback.exists() && await fallback.length() > 0) {
        return true;
      }
    } catch (_) {}
    return false;
  }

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

  Future<({String text, bool synced})?> searchLrcLib({
    required String title,
    String? artist,
    String? album,
    int durationMs = 0,
  }) async {
    final cleanTitle = CoverArtService.cleanSearchTitle(title);
    if (cleanTitle.isEmpty) return null;
    final cleanArtist = _cleanArtistForSearch(artist);

    // 1. Exact lookup when we have artist + title
    if (cleanArtist != null) {
      try {
        final params = <String, String>{
          'track_name': cleanTitle,
          'artist_name': cleanArtist,
          if (album != null &&
              album.trim().isNotEmpty &&
              album.trim().toLowerCase() != 'localtify' &&
              album.trim().toLowerCase() != 'yt-dlp downloads')
            'album_name': album.trim(),
          if (durationMs > 0) 'duration': (durationMs / 1000).round().toString(),
        };
        final uri = Uri.https('lrclib.net', '/api/get', params);
        final res = await _dio.get<dynamic>(
          uri.toString(),
          options: Options(
            validateStatus: (s) => s != null && s >= 200 && s < 500,
          ),
        );
        if (res.statusCode == 200 && res.data is Map) {
          final picked = extractLyricsFromEntry(res.data as Map);
          if (picked != null) return picked;
        }
      } catch (_) {
        // Fall through to fuzzy search endpoint.
      }
    }

    // 2. Fuzzy search fallback
    try {
      final query = cleanArtist != null ? '$cleanArtist $cleanTitle' : cleanTitle;
      final uri = Uri.https('lrclib.net', '/api/search', {'q': query});
      final res = await _dio.get<dynamic>(
        uri.toString(),
        options: Options(
          validateStatus: (s) => s != null && s >= 200 && s < 500,
        ),
      );
      if (res.statusCode == 200 && res.data is List) {
        return pickBestLrcLibMatch(
          results: res.data as List,
          title: cleanTitle,
          artist: cleanArtist,
          durationMs: durationMs,
        );
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<LyricsFetchResult> fetchAndSaveForTrack(LocalTrack track) async {
    final match = await searchLrcLib(
      title: track.title,
      artist: track.artist,
      album: track.album,
      durationMs: track.durationMs,
    );
    if (match == null) {
      return const LyricsFetchResult(
        found: false,
        message: 'No matching lyrics found on LRCLIB.',
      );
    }
    final savedPath = await saveForTrack(track, match.text);
    final doc = LyricsDocument.parse(match.text, sourcePath: savedPath);
    return LyricsFetchResult(
      found: true,
      synced: match.synced,
      savedPath: savedPath,
      document: doc,
      message: match.synced ? 'Synced lyrics saved.' : 'Plain lyrics saved.',
    );
  }

  static ({String text, bool synced})? extractLyricsFromEntry(Map<dynamic, dynamic> entry) {
    if (entry['instrumental'] == true) return null;
    final synced = (entry['syncedLyrics'] as String?)?.trim() ?? '';
    if (synced.isNotEmpty) {
      return (text: synced, synced: true);
    }
    final plain = (entry['plainLyrics'] as String?)?.trim() ?? '';
    if (plain.isNotEmpty) {
      return (text: plain, synced: false);
    }
    return null;
  }

  static ({String text, bool synced})? pickBestLrcLibMatch({
    required List<dynamic> results,
    required String title,
    String? artist,
    int durationMs = 0,
  }) {
    final titleTokens = _tokens(title);
    if (titleTokens.isEmpty) return null;
    final artistTokens = artist != null ? _tokens(artist) : const <String>{};
    final targetSec = durationMs > 0 ? durationMs / 1000.0 : 0.0;

    ({String text, bool synced})? best;
    var bestScore = -1;

    for (final raw in results) {
      if (raw is! Map) continue;
      final lyrics = extractLyricsFromEntry(raw);
      if (lyrics == null) continue;

      final tName = (raw['trackName'] ?? raw['name'] ?? '').toString();
      final aName = (raw['artistName'] ?? '').toString();
      final resultTitleTokens = _tokens(tName);
      final resultArtistTokens = _tokens(aName);

      var titleHits = 0;
      for (final t in titleTokens) {
        if (resultTitleTokens.contains(t)) titleHits++;
      }
      if (titleHits == 0) continue;

      var artistHits = 0;
      for (final a in artistTokens) {
        if (resultArtistTokens.contains(a)) artistHits++;
      }

      var durationBonus = 0;
      if (targetSec > 0 && raw['duration'] is num) {
        final diff = ((raw['duration'] as num).toDouble() - targetSec).abs();
        if (diff <= 3) {
          durationBonus = 4;
        } else if (diff <= 10) {
          durationBonus = 2;
        } else if (diff > 25) {
          continue; // Likely a remix/wrong version.
        }
      }

      final score =
          titleHits * 4 + artistHits * 3 + durationBonus + (lyrics.synced ? 3 : 0);
      if (score > bestScore) {
        bestScore = score;
        best = lyrics;
      }
    }
    return best;
  }

  static String? _cleanArtistForSearch(String? raw) {
    if (raw == null) return null;
    final first = splitArtistNames(raw).firstOrNull?.trim() ?? '';
    if (first.isEmpty ||
        first.toLowerCase() == 'unknown artist' ||
        RegExp(r'^[a-z0-9-]+(\.[a-z0-9-]+)+$', caseSensitive: false)
            .hasMatch(first)) {
      return null;
    }
    return first;
  }

  static Set<String> _tokens(String s) {
    return s
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .split(' ')
        .where((w) => w.length >= 2)
        .toSet();
  }
}
