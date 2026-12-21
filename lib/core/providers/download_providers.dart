import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/remote_track.dart';
import '../services/yt_dlp_service.dart';
import '../utils/formatters.dart';
import 'core_providers.dart';
import 'library_providers.dart';

class CatalogSearchState {
  final bool loading;
  final String query;
  final List<RemoteTrack> results;
  final String? error;
  final bool hasSearched;

  const CatalogSearchState({
    this.loading = false,
    this.query = '',
    this.results = const [],
    this.error,
    this.hasSearched = false,
  });

  CatalogSearchState copyWith({
    bool? loading,
    String? query,
    List<RemoteTrack>? results,
    String? error,
    bool? hasSearched,
    bool clearError = false,
  }) {
    return CatalogSearchState(
      loading: loading ?? this.loading,
      query: query ?? this.query,
      results: results ?? this.results,
      error: clearError ? null : (error ?? this.error),
      hasSearched: hasSearched ?? this.hasSearched,
    );
  }
}

class CatalogSearchNotifier extends Notifier<CatalogSearchState> {
  @override
  CatalogSearchState build() => const CatalogSearchState();

  Future<void> search(String query) async {
    final settings = ref.read(settingsProvider);
    state = state.copyWith(
      loading: true,
      query: query,
      clearError: true,
      hasSearched: true,
    );
    try {
      final results = await ref.read(catalogServiceProvider).searchCatalog(
            settings: settings,
            query: query,
          );
      state = state.copyWith(
        loading: false,
        results: results,
        clearError: true,
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      final hint = status == 404
          ? 'Endpoint returned 404 (${settings.resolvedSearchEndpoint}). Check Settings → Catalog Source or see docs/CATALOG_API.md.'
          : 'Could not reach ${settings.catalogBaseUrl}: ${e.message ?? 'Network error'}';
      state = state.copyWith(loading: false, error: hint, results: const []);
    } catch (e) {
      state = state.copyWith(
        loading: false,
        error: e.toString().replaceFirst('FormatException: ', ''),
        results: const [],
      );
    }
  }
}

final catalogSearchProvider =
    NotifierProvider<CatalogSearchNotifier, CatalogSearchState>(
  CatalogSearchNotifier.new,
);

class DownloadsNotifier extends Notifier<List<DownloadTask>> {
  @override
  List<DownloadTask> build() => const [];

  Future<void> enqueue(RemoteTrack track, {bool? playWhileDownloading}) async {
    final taskId = '${track.id}_${DateTime.now().millisecondsSinceEpoch}';

    final initial = DownloadTask(
      id: taskId,
      track: track,
      status: DownloadStatus.downloading,
      statusMessage: 'Starting yt-dlp...',
    );
    state = [initial, ...state];

    final settings = ref.read(settingsProvider);
    final shouldStreamNow =
        (playWhileDownloading ?? settings.playWhileDownloading) &&
            isDirectAudioUrl(track.audioUrl);
    if (shouldStreamNow) {
      // Stream immediately when the URL points directly to a playable audio file.
      ref.read(audioHandlerProvider).playPreview(track).catchError((_) {});
    }

    final autoLyrics = settings.autoDownloadLyrics;

    try {
      final result = await ref.read(downloadServiceProvider).downloadTrack(
            taskId: taskId,
            track: track,
            autoDownloadLyrics: autoLyrics,
            onProgress: (progress, etaSeconds, line) {
              final trimmedLine = line.trim();
              _update(
                taskId,
                (t) => t.copyWith(
                  status: DownloadStatus.downloading,
                  progress: progress > 0 ? progress : t.progress,
                  etaSeconds: etaSeconds,
                  statusMessage: trimmedLine.isNotEmpty
                      ? trimmedLine
                      : t.statusMessage,
                ),
              );
            },
            onSaving: () {
              _update(
                taskId,
                (t) => t.copyWith(
                  status: DownloadStatus.saving,
                  progress: 1.0,
                  etaSeconds: -1,
                  statusMessage: 'Saving to Music/Localtify/...',
                ),
              );
            },
          );

      _update(
        taskId,
        (t) => t.copyWith(
          track: result.resolvedTrack,
          status: DownloadStatus.completed,
          progress: 1.0,
          etaSeconds: -1,
          statusMessage: 'Saved to Music/Localtify/',
          savedPath: result.savedPath,
        ),
      );
      await ref.read(libraryProvider.notifier).rescan();
    } on YtDlpCancelledException {
      _update(
        taskId,
        (t) => t.copyWith(
          status: DownloadStatus.cancelled,
          etaSeconds: -1,
          errorMessage: 'Cancelled',
        ),
      );
    } catch (e) {
      _update(
        taskId,
        (t) => t.copyWith(
          status: DownloadStatus.failed,
          etaSeconds: -1,
          errorMessage: e.toString().replaceFirst('FormatException: ', ''),
        ),
      );
    }
  }

  void cancel(String taskId) {
    ref.read(downloadServiceProvider).cancel(taskId);
  }

  void clearFinished() {
    state = state
        .where(
          (t) =>
              t.status == DownloadStatus.queued ||
              t.status == DownloadStatus.downloading ||
              t.status == DownloadStatus.saving,
        )
        .toList();
  }

  void _update(String id, DownloadTask Function(DownloadTask) transform) {
    state = [
      for (final task in state)
        if (task.id == id) transform(task) else task,
    ];
  }
}

final downloadsProvider =
    NotifierProvider<DownloadsNotifier, List<DownloadTask>>(
  DownloadsNotifier.new,
);

class RssFeedsNotifier extends AsyncNotifier<List<RssFeedSource>> {
  @override
  Future<List<RssFeedSource>> build() {
    return ref.read(databaseServiceProvider).loadRssFeeds();
  }

  Future<void> addFeed(String url) async {
    final parsed = await ref.read(catalogServiceProvider).fetchRssFeed(url);
    await ref.read(databaseServiceProvider).upsertRssFeed(
          title: parsed.title,
          url: url,
          artworkUrl: parsed.artworkUrl,
        );
    ref.invalidateSelf();
  }

  Future<void> removeFeed(int id) async {
    await ref.read(databaseServiceProvider).deleteRssFeed(id);
    ref.invalidateSelf();
  }
}

final rssFeedsProvider =
    AsyncNotifierProvider<RssFeedsNotifier, List<RssFeedSource>>(
  RssFeedsNotifier.new,
);
