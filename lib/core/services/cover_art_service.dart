import 'dart:io';

import 'package:dio/dio.dart';

class CoverArtService {
  static const _maxImageBytes = 10 * 1024 * 1024;
  static const _genericTitles = {
    'downloaded track',
    'untitled track',
    'untitled',
    'unknown',
    'audio',
    'track',
    'watch',
  };
  static const _stopWords = {
    'the',
    'and',
    'for',
    'feat',
    'with',
    'from',
    'official',
    'video',
    'audio',
    'lyrics',
    'lyric',
    'music',
    'song',
    'hd',
    'hq',
    '4k',
  };

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 20),
      followRedirects: true,
      maxRedirects: 5,
      headers: const {'User-Agent': 'Localtify/1.0 (Android)'},
    ),
  );

  Future<String?> downloadImage({
    required String url,
    required String targetPath,
  }) async {
    final trimmed = url.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return null;
    }
    final file = File(targetPath);
    try {
      final response = await _dio.download(
        trimmed,
        targetPath,
        deleteOnError: true,
        options: Options(
          responseType: ResponseType.stream,
          validateStatus: (status) =>
              status != null && status >= 200 && status < 400,
        ),
      );
      final ct = (response.headers.value('content-type') ?? '').toLowerCase();
      if (ct.isNotEmpty &&
          !ct.startsWith('image/') &&
          !ct.contains('octet-stream')) {
        if (await file.exists()) await file.delete();
        return null;
      }
      if (!await file.exists()) return null;
      final len = await file.length();
      if (len <= 0 || len > _maxImageBytes) {
        await file.delete();
        return null;
      }
      final header = await _readHeaderBytes(file, 12);
      if (!_looksLikeImage(header)) {
        await file.delete();
        return null;
      }
      return targetPath;
    } catch (_) {
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      return null;
    }
  }

  Future<String?> searchCoverArtUrl({
    required String title,
    String? artist,
  }) async {
    final cleanedTitle = cleanSearchTitle(title);
    if (cleanedTitle.isEmpty ||
        _genericTitles.contains(cleanedTitle.toLowerCase()) ||
        _looksLikeDomain(cleanedTitle)) {
      return null;
    }

    final cleanedArtist = _cleanArtist(artist);
    final query = cleanedArtist != null
        ? '$cleanedArtist $cleanedTitle'
        : cleanedTitle;

    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': query,
        'media': 'music',
        'entity': 'song',
        'limit': '5',
      });
      final response = await _dio.get<dynamic>(uri.toString());
      final data = response.data;
      if (data is! Map) return null;
      final results = data['results'];
      if (results is! List || results.isEmpty) return null;
      return pickBestItunesArtwork(
        results: results,
        title: cleanedTitle,
        artist: cleanedArtist,
      );
    } catch (_) {
      return null;
    }
  }

  static String cleanSearchTitle(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    // Strip common bracketed video/upload tags like (Official Video) or [Lyrics].
    s = s.replaceAll(
      RegExp(
        r'[\(\[\{]\s*(official\s*(music\s*)?(video|audio|lyric|lyrics|visualizer|mv)?|lyrics?|lyric\s*video|audio|hd|hq|4k|1080p|remastered?|explicit|clean|live\s*performance|full\s*song|topic)\s*[\)\]\}]',
        caseSensitive: false,
      ),
      ' ',
    );
    s = s.replaceAll(RegExp(r'\s+(feat\.?|ft\.?)\s+.*$', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s;
  }

  static String upgradeItunesArtworkUrl(String url) {
    return url.replaceFirst(
      RegExp(r'/\d+x\d+(bb)?\.(jpg|jpeg|png)$', caseSensitive: false),
      '/600x600bb.jpg',
    );
  }

  static String? pickBestItunesArtwork({
    required List<dynamic> results,
    required String title,
    String? artist,
  }) {
    final titleTokens = _tokens(title);
    if (titleTokens.isEmpty) return null;
    final artistTokens = artist != null ? _tokens(artist) : const <String>{};

    String? bestUrl;
    var bestScore = 0;

    for (final raw in results) {
      if (raw is! Map) continue;
      final art = raw['artworkUrl100'] ?? raw['artworkUrl60'];
      if (art is! String || !art.startsWith('http')) continue;
      final trackName = (raw['trackName'] ?? '').toString();
      final artistName = (raw['artistName'] ?? '').toString();
      final collectionName = (raw['collectionName'] ?? '').toString();

      final resultTitleTokens = _tokens('$trackName $collectionName');
      final resultArtistTokens = _tokens(artistName);

      var titleMatches = 0;
      for (final t in titleTokens) {
        if (resultTitleTokens.contains(t)) titleMatches++;
      }
      if (titleMatches == 0) continue;

      var artistMatches = 0;
      for (final a in artistTokens) {
        if (resultArtistTokens.contains(a) || resultTitleTokens.contains(a)) {
          artistMatches++;
        }
      }

      final score = titleMatches * 3 + artistMatches * 2;
      if (score > bestScore) {
        bestScore = score;
        bestUrl = upgradeItunesArtworkUrl(art);
      }
    }

    return bestUrl;
  }

  static String? _cleanArtist(String? raw) {
    if (raw == null) return null;
    var s = raw.trim();
    if (s.isEmpty) return null;
    if (s.toLowerCase() == 'unknown artist' || _looksLikeDomain(s)) return null;
    s = s.replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), '').trim();
    s = s.replaceAll(RegExp(r'vevo$', caseSensitive: false), '').trim();
    return s.isEmpty ? null : s;
  }

  static bool _looksLikeDomain(String s) {
    return RegExp(r'^[a-z0-9-]+(\.[a-z0-9-]+)+$', caseSensitive: false)
        .hasMatch(s.trim());
  }

  static Set<String> _tokens(String s) {
    return s
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .split(' ')
        .where((w) => w.length >= 2 && !_stopWords.contains(w))
        .toSet();
  }

  Future<List<int>> _readHeaderBytes(File file, int count) async {
    final raf = await file.open();
    try {
      return await raf.read(count);
    } finally {
      await raf.close();
    }
  }

  static bool _looksLikeImage(List<int> header) {
    if (header.length >= 3 &&
        header[0] == 0xFF &&
        header[1] == 0xD8 &&
        header[2] == 0xFF) {
      return true; // JPEG
    }
    if (header.length >= 4 &&
        header[0] == 0x89 &&
        header[1] == 0x50 &&
        header[2] == 0x4E &&
        header[3] == 0x47) {
      return true; // PNG
    }
    if (header.length >= 12 &&
        header[0] == 0x52 && // R
        header[1] == 0x49 && // I
        header[2] == 0x46 && // F
        header[3] == 0x46 && // F
        header[8] == 0x57 && // W
        header[9] == 0x45 && // E
        header[10] == 0x42 && // B
        header[11] == 0x50) {
      return true; // WebP
    }
    return false;
  }
}
