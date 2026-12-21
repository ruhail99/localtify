import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_settings.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../utils/formatters.dart';
import 'core_providers.dart';

class LibraryNotifier extends AsyncNotifier<List<LocalTrack>> {
  @override
  Future<List<LocalTrack>> build() async {
    final hasPerm = ref.watch(audioPermissionProvider);
    final scanConfig = ref.watch(
      settingsProvider.select(
        (s) => (s.includeAllDeviceMusic, s.extraFolders.join('|')),
      ),
    );
    if (!hasPerm) return const [];
    final extraFolders =
        scanConfig.$2.isEmpty ? const <String>[] : scanConfig.$2.split('|');
    await ref.read(mediaStoreServiceProvider).ensureMusicFolder();
    final scanned = await ref.read(mediaStoreServiceProvider).scanTracks(
          extraFolders: extraFolders,
          includeAllMusic: scanConfig.$1,
        );
    final tracks = await _applyTagOverrides(scanned);
    final handler = ref.read(audioHandlerProvider);
    // Restore previous queue once library finishes initial scan.
    await handler.restoreSavedQueue(tracks);
    handler.syncTrackMetadata(tracks);
    return tracks;
  }

  Future<List<LocalTrack>> _applyTagOverrides(List<LocalTrack> tracks) async {
    final overrides =
        await ref.read(databaseServiceProvider).loadTrackTagOverrides();
    if (overrides.isEmpty) return tracks;
    return [
      for (final t in tracks)
        if (overrides[t.filePath] case final ov?)
          t.copyWith(
            title: ov.title.isNotEmpty ? ov.title : t.title,
            artist: ov.artist.isNotEmpty ? ov.artist : t.artist,
            album: ov.album.isNotEmpty ? ov.album : t.album,
            genre: (ov.genre != null && ov.genre!.isNotEmpty)
                ? ov.genre
                : t.genre,
          )
        else
          t,
    ];
  }

  Future<void> rescan() async {
    final hasPerm = ref.read(audioPermissionProvider);
    if (!hasPerm) return;
    final settings = ref.read(settingsProvider);
    state = const AsyncValue.loading();
    final next = await AsyncValue.guard(() async {
      await ref.read(mediaStoreServiceProvider).ensureMusicFolder();
      final scanned = await ref.read(mediaStoreServiceProvider).scanTracks(
            extraFolders: settings.extraFolders,
            includeAllMusic: settings.includeAllDeviceMusic,
          );
      return _applyTagOverrides(scanned);
    });
    state = next;
    final tracks = next.asData?.value;
    if (tracks != null) {
      ref.read(audioHandlerProvider).syncTrackMetadata(tracks);
    }
  }

  Future<bool> deleteTrack(LocalTrack track) async {
    final ok = await ref.read(mediaStoreServiceProvider).deleteAudioFile(track.filePath);
    if (ok) {
      await ref.read(databaseServiceProvider).removeTrackReferences(track.filePath);
      ref.invalidate(likedPathsProvider);
      ref.invalidate(playlistsProvider);
      ref.invalidate(playStatsProvider);
      await rescan();
    }
    return ok;
  }
}

final libraryProvider = AsyncNotifierProvider<LibraryNotifier, List<LocalTrack>>(
  LibraryNotifier.new,
);

class LikedPathsNotifier extends AsyncNotifier<Set<String>> {
  @override
  Future<Set<String>> build() {
    return ref.read(databaseServiceProvider).loadLikedPaths();
  }

  Future<void> toggle(String filePath) async {
    final current = state.asData?.value ?? <String>{};
    final willLike = !current.contains(filePath);
    await ref.read(databaseServiceProvider).setLiked(filePath, willLike);
    final updated = Set<String>.from(current);
    if (willLike) {
      updated.add(filePath);
    } else {
      updated.remove(filePath);
    }
    state = AsyncValue.data(updated);
  }
}

final likedPathsProvider = AsyncNotifierProvider<LikedPathsNotifier, Set<String>>(
  LikedPathsNotifier.new,
);

class PlaylistsNotifier extends AsyncNotifier<List<UserPlaylist>> {
  @override
  Future<List<UserPlaylist>> build() {
    return ref.read(databaseServiceProvider).loadPlaylists();
  }

  Future<int> create(String name, {String description = ''}) async {
    final id = await ref
        .read(databaseServiceProvider)
        .createPlaylist(name, description: description);
    ref.invalidateSelf();
    await future;
    return id;
  }

  Future<void> rename(int id, String name, {String? description}) async {
    await ref
        .read(databaseServiceProvider)
        .renamePlaylist(id, name, description: description);
    ref.invalidateSelf();
  }

  Future<void> delete(int id) async {
    await ref.read(databaseServiceProvider).deletePlaylist(id);
    ref.invalidateSelf();
  }

  Future<void> addTrack(int playlistId, String filePath) async {
    await ref.read(databaseServiceProvider).addTrackToPlaylist(playlistId, filePath);
    ref.invalidateSelf();
  }

  Future<void> replaceTracks(int playlistId, List<String> paths) async {
    await ref.read(databaseServiceProvider).replacePlaylistTracks(playlistId, paths);
    ref.invalidateSelf();
  }
}

final playlistsProvider =
    AsyncNotifierProvider<PlaylistsNotifier, List<UserPlaylist>>(
  PlaylistsNotifier.new,
);

class PlayStatsNotifier extends AsyncNotifier<Map<String, TrackPlayStat>> {
  @override
  Future<Map<String, TrackPlayStat>> build() {
    final handler = ref.read(audioHandlerProvider);
    handler.onTrackStarted = (_) {
      Future.microtask(refresh);
    };
    return ref.read(databaseServiceProvider).loadPlayStats();
  }

  Future<void> refresh() async {
    final loaded = await ref.read(databaseServiceProvider).loadPlayStats();
    state = AsyncValue.data(loaded);
  }
}

final playStatsProvider =
    AsyncNotifierProvider<PlayStatsNotifier, Map<String, TrackPlayStat>>(
  PlayStatsNotifier.new,
);

final sortedTracksProvider = Provider<List<LocalTrack>>((ref) {
  final tracks = List<LocalTrack>.from(
    ref.watch(libraryProvider).asData?.value ?? const [],
  );
  final sort = ref.watch(settingsProvider.select((s) => s.sortOrder));
  final stats = ref.watch(playStatsProvider).asData?.value ?? const {};
  switch (sort) {
    case LibrarySortOrder.dateAdded:
      tracks.sort((a, b) => b.dateAddedMs.compareTo(a.dateAddedMs));
    case LibrarySortOrder.title:
      tracks.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    case LibrarySortOrder.artist:
      tracks.sort((a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
    case LibrarySortOrder.album:
      tracks.sort((a, b) => a.album.toLowerCase().compareTo(b.album.toLowerCase()));
    case LibrarySortOrder.duration:
      tracks.sort((a, b) => b.durationMs.compareTo(a.durationMs));
    case LibrarySortOrder.mostPlayed:
      tracks.sort((a, b) {
        final pa = stats[a.filePath]?.playCount ?? 0;
        final pb = stats[b.filePath]?.playCount ?? 0;
        return pb.compareTo(pa);
      });
  }
  return tracks;
});

final likedTracksProvider = Provider<List<LocalTrack>>((ref) {
  final all = ref.watch(libraryProvider).asData?.value ?? const [];
  final liked = ref.watch(likedPathsProvider).asData?.value ?? const <String>{};
  return all.where((t) => liked.contains(t.filePath)).toList();
});

final recentlyPlayedTracksProvider = Provider<List<LocalTrack>>((ref) {
  final all = ref.watch(libraryProvider).asData?.value ?? const [];
  final stats = ref.watch(playStatsProvider).asData?.value ?? const {};
  final played = all.where((t) => (stats[t.filePath]?.lastPlayedMs ?? 0) > 0).toList();
  played.sort(
    (a, b) => (stats[b.filePath]?.lastPlayedMs ?? 0)
        .compareTo(stats[a.filePath]?.lastPlayedMs ?? 0),
  );
  return played.take(20).toList();
});

final mostPlayedTracksProvider = Provider<List<LocalTrack>>((ref) {
  final all = ref.watch(libraryProvider).asData?.value ?? const [];
  final stats = ref.watch(playStatsProvider).asData?.value ?? const {};
  final played = all.where((t) => (stats[t.filePath]?.playCount ?? 0) > 0).toList();
  played.sort(
    (a, b) => (stats[b.filePath]?.playCount ?? 0)
        .compareTo(stats[a.filePath]?.playCount ?? 0),
  );
  return played.take(25).toList();
});

final neverPlayedTracksProvider = Provider<List<LocalTrack>>((ref) {
  final all = ref.watch(libraryProvider).asData?.value ?? const [];
  final stats = ref.watch(playStatsProvider).asData?.value ?? const {};
  return all.where((t) => (stats[t.filePath]?.playCount ?? 0) == 0).toList();
});

final groupedArtistsProvider = Provider<Map<String, List<LocalTrack>>>((ref) {
  final all = ref.watch(libraryProvider).asData?.value ?? const [];
  final grouped = <String, List<LocalTrack>>{};
  final seenPerArtist = <String, Set<String>>{};
  final displayNameByKey = <String, String>{};
  for (final t in all) {
    for (final artist in splitArtistNames(t.artist)) {
      final key = artist.toLowerCase();
      final canonical = displayNameByKey.putIfAbsent(key, () => artist);
      final seen = seenPerArtist.putIfAbsent(key, () => <String>{});
      if (seen.add(t.filePath)) {
        grouped.putIfAbsent(canonical, () => []).add(t);
      }
    }
  }
  return Map.fromEntries(
    grouped.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase())),
  );
});

final topArtistsProvider = Provider<List<MapEntry<String, List<LocalTrack>>>>((ref) {
  final artists = ref.watch(groupedArtistsProvider);
  final entries = artists.entries.toList();
  final nonUnknown = entries
      .where((e) => e.key.toLowerCase() != 'unknown artist')
      .toList();
  final source = nonUnknown.isNotEmpty ? nonUnknown : entries;
  source.sort((a, b) {
    final cmp = b.value.length.compareTo(a.value.length);
    return cmp != 0 ? cmp : a.key.toLowerCase().compareTo(b.key.toLowerCase());
  });
  return source;
});

final groupedAlbumsProvider = Provider<Map<String, List<LocalTrack>>>((ref) {
  final all = ref.watch(libraryProvider).asData?.value ?? const [];
  final grouped = <String, List<LocalTrack>>{};
  for (final t in all) {
    grouped.putIfAbsent(t.album, () => []).add(t);
  }
  return Map.fromEntries(
    grouped.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase())),
  );
});

final groupedGenresProvider = Provider<Map<String, List<LocalTrack>>>((ref) {
  final all = ref.watch(libraryProvider).asData?.value ?? const [];
  final grouped = <String, List<LocalTrack>>{};
  for (final t in all) {
    final g = (t.genre != null && t.genre!.trim().isNotEmpty)
        ? t.genre!.trim()
        : 'Uncategorized';
    grouped.putIfAbsent(g, () => []).add(t);
  }
  return Map.fromEntries(
    grouped.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase())),
  );
});

final groupedFoldersProvider = Provider<Map<String, List<LocalTrack>>>((ref) {
  final all = ref.watch(libraryProvider).asData?.value ?? const [];
  final grouped = <String, List<LocalTrack>>{};
  for (final t in all) {
    grouped.putIfAbsent(t.folderName, () => []).add(t);
  }
  return Map.fromEntries(
    grouped.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase())),
  );
});
