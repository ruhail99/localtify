import 'package:dio/dio.dart';
import 'package:xml/xml.dart';

import '../models/app_settings.dart';
import '../models/remote_track.dart';
import '../utils/formatters.dart';

class ParsedRssFeed {
  final String title;
  final String? artworkUrl;
  final List<RemoteTrack> episodes;

  const ParsedRssFeed({
    required this.title,
    this.artworkUrl,
    required this.episodes,
  });
}

/// Clean REST JSON + RSS client for the user-configured catalog website.
/// Does not scrape HTML or extract streams from third-party video platforms.
class CatalogService {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 25),
      headers: const {
        'Accept': 'application/json, application/xml, text/xml, */*',
        'User-Agent': 'Localtify/1.0 (Android)',
      },
    ),
  );

  Future<List<RemoteTrack>> searchCatalog({
    required AppSettings settings,
    required String query,
    int limit = 30,
  }) async {
    if (!settings.hasCatalogConfigured) {
      throw const FormatException(
        'No website URL configured yet. Set one in Settings → Catalog Source.',
      );
    }
    final endpoint = settings.resolvedSearchEndpoint;
    if (!isValidHttpUrl(endpoint)) {
      throw const FormatException(
        'Catalog URL must start with http:// or https:// (check Settings → Catalog Source).',
      );
    }

    final uri = Uri.parse(endpoint).replace(
      queryParameters: {
        if (query.trim().isNotEmpty) 'q': query.trim(),
        'limit': limit.toString(),
      },
    );

    final response = await _dio.get<dynamic>(uri.toString());
    final data = response.data;
    final items = _extractList(data);
    final baseUri = Uri.parse(settings.catalogBaseUrl.trim());
    final hostLabel = baseUri.host.isEmpty ? 'catalog' : baseUri.host;

    final tracks = <RemoteTrack>[];
    for (var i = 0; i < items.length; i++) {
      final raw = items[i];
      if (raw is! Map) continue;
      final map = raw.map((k, v) => MapEntry(k.toString(), v));
      final rawAudioUrl = _firstString(
        map,
        const ['audioUrl', 'downloadUrl', 'streamUrl', 'url', 'mp3Url'],
      );
      if (rawAudioUrl == null) continue;
      final resolvedAudioUrl = _resolveUrl(baseUri, rawAudioUrl);
      if (!isValidHttpUrl(resolvedAudioUrl)) continue;

      final rawArt = _firstString(
        map,
        const ['artworkUrl', 'coverUrl', 'thumbnail', 'image', 'cover'],
      );
      final rawLyrics = _firstString(map, const ['lyricsUrl', 'lrcUrl']);

      var durationMs = _readInt(map, const ['durationMs', 'duration_ms']);
      if (durationMs <= 0) {
        final durationSec = _readInt(
          map,
          const ['duration', 'durationSeconds', 'duration_seconds'],
        );
        if (durationSec > 0) durationMs = durationSec * 1000;
      }

      tracks.add(
        RemoteTrack(
          id: _firstString(map, const ['id', 'slug', 'uuid']) ??
              resolvedAudioUrl.hashCode.abs().toString(),
          title: _firstString(map, const ['title', 'name']) ?? 'Untitled Track',
          artist: _firstString(map, const ['artist', 'author', 'channel']) ??
              hostLabel,
          album: _firstString(map, const ['album', 'collection']) ?? hostLabel,
          durationMs: durationMs,
          audioUrl: resolvedAudioUrl,
          artworkUrl: rawArt != null ? _resolveUrl(baseUri, rawArt) : null,
          lyricsUrl: rawLyrics != null ? _resolveUrl(baseUri, rawLyrics) : null,
          format: (_firstString(map, const ['format', 'ext']) ?? 'MP3')
              .toUpperCase(),
          bitrateKbps: _readInt(map, const ['bitrate', 'bitrateKbps']),
          fileSizeBytes: _readInt(map, const ['fileSizeBytes', 'size']),
          sourceLabel: hostLabel,
          description: _firstString(map, const ['description', 'summary']),
        ),
      );
    }

    return tracks;
  }

  Future<ParsedRssFeed> fetchRssFeed(String feedUrl) async {
    final trimmed = feedUrl.trim();
    if (!isValidHttpUrl(trimmed)) {
      throw const FormatException('RSS feed URL must start with http:// or https://');
    }
    final response = await _dio.get<String>(
      trimmed,
      options: Options(responseType: ResponseType.plain),
    );
    final xmlString = response.data ?? '';
    return parseRssXml(xmlString, feedUrl: trimmed);
  }

  static ParsedRssFeed parseRssXml(String xmlString, {required String feedUrl}) {
    final doc = XmlDocument.parse(xmlString);
    final baseUri = Uri.tryParse(feedUrl);
    final channel = doc.findAllElements('channel').firstOrNull;
    final feedTitle = channel?.getElement('title')?.innerText.trim().isNotEmpty == true
        ? channel!.getElement('title')!.innerText.trim()
        : (baseUri?.host ?? 'RSS Feed');

    String? channelArt;
    final itunesImg = channel
        ?.childElements
        .where((e) => e.name.local == 'image')
        .firstOrNull;
    channelArt = itunesImg?.getAttribute('href') ??
        itunesImg?.getElement('url')?.innerText.trim();

    final episodes = <RemoteTrack>[];
    final items = channel?.findElements('item') ?? doc.findAllElements('item');
    for (final item in items) {
      final enclosure = item.getElement('enclosure');
      final enclosureUrl = enclosure?.getAttribute('url')?.trim() ?? '';
      if (!isValidHttpUrl(enclosureUrl)) continue;
      final mime = (enclosure?.getAttribute('type') ?? '').toLowerCase();
      final ext = extensionOfFile(Uri.tryParse(enclosureUrl)?.path ?? '');
      if (mime.isNotEmpty &&
          !mime.startsWith('audio/') &&
          !supportedAudioExtensions.contains(ext)) {
        continue;
      }

      final title = item.getElement('title')?.innerText.trim() ?? 'Episode';
      final author = item.childElements
              .where((e) => e.name.local == 'author' || e.name.local == 'creator')
              .firstOrNull
              ?.innerText
              .trim() ??
          feedTitle;
      final desc = item.getElement('description')?.innerText.trim();
      final sizeBytes = int.tryParse(enclosure?.getAttribute('length') ?? '') ?? 0;
      final durText = item.childElements
              .where((e) => e.name.local == 'duration')
              .firstOrNull
              ?.innerText
              .trim() ??
          '';
      final itemArt = item.childElements
              .where((e) => e.name.local == 'image')
              .firstOrNull
              ?.getAttribute('href') ??
          channelArt;

      episodes.add(
        RemoteTrack(
          id: item.getElement('guid')?.innerText.trim() ??
              enclosureUrl.hashCode.abs().toString(),
          title: title,
          artist: author.isEmpty ? feedTitle : author,
          album: feedTitle,
          durationMs: _parseRssDurationMs(durText),
          audioUrl: enclosureUrl,
          artworkUrl: itemArt,
          format: supportedAudioExtensions.contains(ext)
              ? ext.toUpperCase()
              : 'MP3',
          fileSizeBytes: sizeBytes,
          sourceLabel: baseUri?.host ?? 'RSS',
          description: desc?.replaceAll(RegExp(r'<[^>]*>'), '').trim(),
        ),
      );
    }

    return ParsedRssFeed(
      title: feedTitle,
      artworkUrl: channelArt,
      episodes: episodes,
    );
  }

  List<dynamic> _extractList(dynamic data) {
    if (data is List) return data;
    if (data is Map) {
      for (final key in const ['results', 'tracks', 'items', 'data']) {
        final v = data[key];
        if (v is List) return v;
      }
    }
    throw const FormatException(
      'Unexpected catalog response. Expected a JSON array or { "results": [...] } '
      '(see docs/CATALOG_API.md).',
    );
  }

  String _resolveUrl(Uri baseUri, String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    return baseUri.resolve(trimmed).toString();
  }

  String? _firstString(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final v = map[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }

  int _readInt(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final v = map[k];
      if (v is int) return v;
      if (v is num) return v.toInt();
      if (v is String) {
        final parsed = int.tryParse(v);
        if (parsed != null) return parsed;
      }
    }
    return 0;
  }

  static int _parseRssDurationMs(String raw) {
    if (raw.isEmpty) return 0;
    final asInt = int.tryParse(raw);
    if (asInt != null) return asInt * 1000;
    final parts = raw.split(':').map(int.tryParse).toList();
    if (parts.any((p) => p == null)) return 0;
    if (parts.length == 3) {
      return Duration(
        hours: parts[0]!,
        minutes: parts[1]!,
        seconds: parts[2]!,
      ).inMilliseconds;
    }
    if (parts.length == 2) {
      return Duration(minutes: parts[0]!, seconds: parts[1]!).inMilliseconds;
    }
    return 0;
  }
}
