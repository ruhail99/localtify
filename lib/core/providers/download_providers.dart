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
  final List<String> _pendingIds = [];
  final Set<String> _cancelledIds = {};
  bool _pumpRunning = false;
  int _batchTotal = 0;
  int _batchDone = 0;
  int _batchFailed = 0;
  int _batchCancelled = 0;
  String? _lastCompletedTitle;
  String? _lastErrorMessage;

  @override
  List<DownloadTask> build() => const [];

  Future<void> enqueue(RemoteTrack track, {bool? playWhileDownloading}) async {
    await enqueueAll([track], playWhileDownloading: playWhileDownloading);
  }

  Future<void> enqueueAll(
    List<RemoteTrack> tracks, {
    bool? playWhileDownloading,
  }) async {
    if (tracks.isEmpty) return;
    final settings = ref.read(settingsProvider);
    final baseTs = DateTime.now().millisecondsSinceEpoch;
    final newTasks = <DownloadTask>[];

    for (var i = 0; i < tracks.length; i++) {
      final track = tracks[i];
      final taskId = '${track.id}_${baseTs}_$i';
      newTasks.add(
        DownloadTask(
          id: taskId,
          track: track,
          status: DownloadStatus.queued,
          statusMessage: 'Queued',
        ),
      );
      _pendingIds.add(taskId);
    }

    if (!_pumpRunning) {
      _batchTotal = newTasks.length;
      _batchDone = 0;
      _batchFailed = 0;
      _batchCancelled = 0;
      _lastCompletedTitle = null;
      _lastErrorMessage = null;
    } else {
      _batchTotal += newTasks.length;
    }

    state = [...newTasks.reversed, ...state];

    if (tracks.length == 1) {
      final first = tracks.first;
      final shouldStreamNow =
          (playWhileDownloading ?? settings.playWhileDownloading) &&
              isDirectAudioUrl(first.audioUrl);
      if (shouldStreamNow) {
        ref.read(audioHandlerProvider).playPreview(first).catchError((_) {});
      }
    }

    _pumpQueue();
  }

  Future<void> retry(DownloadTask task) async {
    await enqueue(task.track, playWhileDownloading: false);
  }

  Future<void> _pumpQueue() async {
    if (_pumpRunning) return;
    _pumpRunning = true;
    try {
      while (_pendingIds.isNotEmpty) {
        final taskId = _pendingIds.removeAt(0);
        if (_cancelledIds.remove(taskId)) {
          _batchCancelled++;
          _update(
            taskId,
            (t) => t.copyWith(
              status: DownloadStatus.cancelled,
              etaSeconds: -1,
              errorMessage: 'Cancelled',
            ),
          );
          continue;
        }
        final task = state.where((t) => t.id == taskId).firstOrNull;
        if (task == null || task.status == DownloadStatus.cancelled) continue;
        final currentIndex = _batchDone + _batchFailed + _batchCancelled + 1;
        await _runTask(task, currentIndex: currentIndex, total: _batchTotal);
      }

      final ytDlp = ref.read(ytDlpServiceProvider);
      if (_batchDone == 0 && _batchFailed == 0) {
        await ytDlp.clearDownloadProgressNotification();
      } else if (_batchTotal <= 1) {
        if (_batchFailed > 0) {
          await ytDlp.showDownloadFinishedNotification(
            title: 'Download failed',
            message: _lastErrorMessage ?? 'Could not download audio.',
            isError: true,
          );
        } else {
          await ytDlp.showDownloadFinishedNotification(
            title: _lastCompletedTitle ?? 'Download complete',
            message: 'Saved to Music/Localtify/',
          );
        }
      } else {
        final summary = _batchFailed > 0
            ? 'Saved $_batchDone of $_batchTotal ($_batchFailed failed).'
            : 'Saved $_batchDone song${_batchDone == 1 ? '' : 's'} to Music/Localtify/.';
        await ytDlp.showDownloadFinishedNotification(
          title: 'Downloads complete',
          message: summary,
          isError: _batchDone == 0 && _batchFailed > 0,
        );
      }
    } finally {
      _pumpRunning = false;
      _batchTotal = 0;
      _batchDone = 0;
      _batchFailed = 0;
      _batchCancelled = 0;
      _lastCompletedTitle = null;
      _lastErrorMessage = null;
    }
  }

  Future<void> _runTask(
    DownloadTask task, {
    required int currentIndex,
    required int total,
  }) async {
    final taskId = task.id;
    final autoLyrics = ref.read(settingsProvider).autoDownloadLyrics;
    final notifTitle =
        total > 1 ? '($currentIndex/$total) ${task.track.title}' : task.track.title;

    _update(
      taskId,
      (t) => t.copyWith(
        status: DownloadStatus.downloading,
        statusMessage: 'Starting yt-dlp...',
      ),
    );

    try {
      final result = await ref.read(downloadServiceProvider).downloadTrack(
            taskId: taskId,
            track: task.track,
            autoDownloadLyrics: autoLyrics,
            notificationTitle: notifTitle,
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

      _batchDone++;
      _lastCompletedTitle = result.resolvedTrack.title;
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
      _batchCancelled++;
      _update(
        taskId,
        (t) => t.copyWith(
          status: DownloadStatus.cancelled,
          etaSeconds: -1,
          errorMessage: 'Cancelled',
        ),
      );
    } catch (e) {
      final errText = e.toString().replaceFirst('FormatException: ', '');
      _batchFailed++;
      _lastErrorMessage = errText;
      _update(
        taskId,
        (t) => t.copyWith(
          status: DownloadStatus.failed,
          etaSeconds: -1,
          errorMessage: errText,
        ),
      );
    } finally {
      _cancelledIds.remove(taskId);
    }
  }

  void cancel(String taskId) {
    final removedQueued = _pendingIds.remove(taskId);
    if (removedQueued) {
      _cancelledIds.remove(taskId);
      _update(
        taskId,
        (t) => t.copyWith(
          status: DownloadStatus.cancelled,
          etaSeconds: -1,
          errorMessage: 'Cancelled',
        ),
      );
      return;
    }
    _cancelledIds.add(taskId);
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
