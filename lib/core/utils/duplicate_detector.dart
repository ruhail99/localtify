import '../models/track.dart';
import '../services/cover_art_service.dart';
import 'formatters.dart';

class DuplicateGroup {
  final String reason;
  final List<LocalTrack> tracks;
  final String recommendedKeepPath;

  const DuplicateGroup({
    required this.reason,
    required this.tracks,
    required this.recommendedKeepPath,
  });

  List<LocalTrack> get extras =>
      tracks.where((t) => t.filePath != recommendedKeepPath).toList();
}

final _noisyTagRegex = RegExp(
  r'[\(\[\{]\s*(official\s*(music\s*)?(video|audio|lyric|lyrics|visualizer|mv)?|lyrics?|lyric\s*video|audio|hd|hq|4k|1080p|full\s*song|topic)\s*[\)\]\}]',
  caseSensitive: false,
);

bool hasNoisyVideoTags(String title) => _noisyTagRegex.hasMatch(title);

bool isMissingArtist(LocalTrack track) {
  final a = track.artist.trim().toLowerCase();
  return a.isEmpty ||
      a == 'unknown artist' ||
      a == '<unknown>' ||
      RegExp(r'^[a-z0-9-]+(\.[a-z0-9-]+)+$').hasMatch(a);
}

List<LocalTrack> findMissingMetadataTracks(List<LocalTrack> tracks) {
  return tracks
      .where(
        (t) =>
            (t.artworkPath == null || t.artworkPath!.isEmpty) ||
            isMissingArtist(t) ||
            hasNoisyVideoTags(t.title),
      )
      .toList();
}

List<DuplicateGroup> findDuplicateGroups(
  List<LocalTrack> tracks, {
  Map<String, TrackPlayStat> stats = const {},
}) {
  if (tracks.length < 2) return const [];

  final parent = List<int>.generate(tracks.length, (i) => i);
  final reasons = <int, String>{};

  int find(int x) {
    var r = x;
    while (parent[r] != r) {
      r = parent[r];
    }
    var cur = x;
    while (parent[cur] != r) {
      final next = parent[cur];
      parent[cur] = r;
      cur = next;
    }
    return r;
  }

  void union(int a, int b, String reason) {
    final ra = find(a);
    final rb = find(b);
    if (ra == rb) return;
    parent[rb] = ra;
    reasons[ra] = reasons[ra] ?? reasons[rb] ?? reason;
  }

  final normTitleArtist = tracks.map((t) {
    final cleanTitle = CoverArtService.cleanSearchTitle(t.title)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
    final primaryArtist = splitArtistNames(t.artist)
            .firstOrNull
            ?.toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
            .trim() ??
        '';
    return (title: cleanTitle, artist: primaryArtist);
  }).toList();

  for (var i = 0; i < tracks.length; i++) {
    final a = tracks[i];
    final na = normTitleArtist[i];
    for (var j = i + 1; j < tracks.length; j++) {
      final b = tracks[j];
      if (a.filePath == b.filePath) continue;

      final durDiff = (a.durationMs > 0 && b.durationMs > 0)
          ? (a.durationMs - b.durationMs).abs()
          : 0;

      // 1. Exact file size & near-identical duration (renamed copy).
      if (a.fileSizeBytes > 0 &&
          a.fileSizeBytes == b.fileSizeBytes &&
          durDiff <= 1500) {
        union(i, j, 'Identical file size & length');
        continue;
      }

      // 2. Normalized title + primary artist with close duration.
      final nb = normTitleArtist[j];
      if (na.title.length >= 2 &&
          na.title == nb.title &&
          na.artist == nb.artist &&
          durDiff <= 4000) {
        union(i, j, 'Same title & artist');
      }
    }
  }

  final buckets = <int, List<LocalTrack>>{};
  for (var i = 0; i < tracks.length; i++) {
    buckets.putIfAbsent(find(i), () => []).add(tracks[i]);
  }

  final groups = <DuplicateGroup>[];
  for (final entry in buckets.entries) {
    final items = entry.value;
    if (items.length < 2) continue;

    // Sort best candidate first to recommend keeping it.
    items.sort((a, b) {
      final br = b.bitrate.compareTo(a.bitrate);
      if (br != 0) return br;
      final artA = (a.artworkPath?.isNotEmpty == true) ? 1 : 0;
      final artB = (b.artworkPath?.isNotEmpty == true) ? 1 : 0;
      if (artB != artA) return artB.compareTo(artA);
      final sz = b.fileSizeBytes.compareTo(a.fileSizeBytes);
      if (sz != 0) return sz;
      final playsA = stats[a.filePath]?.playCount ?? 0;
      final playsB = stats[b.filePath]?.playCount ?? 0;
      if (playsB != playsA) return playsB.compareTo(playsA);
      return a.dateAddedMs.compareTo(b.dateAddedMs);
    });

    groups.add(
      DuplicateGroup(
        reason: reasons[entry.key] ?? 'Possible duplicate',
        tracks: items,
        recommendedKeepPath: items.first.filePath,
      ),
    );
  }

  groups.sort((a, b) => b.tracks.length.compareTo(a.tracks.length));
  return groups;
}
