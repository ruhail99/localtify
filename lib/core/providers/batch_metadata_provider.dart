import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/track.dart';
import 'core_providers.dart';
import 'library_providers.dart';
import 'player_providers.dart';

enum BatchMetadataKind { coverArt, lyrics }

class BatchMetadataState {
  final bool running;
  final BatchMetadataKind? kind;
  final int current;
  final int total;
  final int found;
  final int failed;
  final String currentTitle;
  final String? lastSummary;

  const BatchMetadataState({
    this.running = false,
    this.kind,
    this.current = 0,
    this.total = 0,
    this.found = 0,
    this.failed = 0,
    this.currentTitle = '',
    this.lastSummary,
  });

  double get progress => total > 0 ? (current / total).clamp(0.0, 1.0) : 0.0;
}

class BatchMetadataNotifier extends Notifier<BatchMetadataState> {
  bool _cancelRequested = false;

  @override
  BatchMetadataState build() => const BatchMetadataState();

  void cancel() {
    _cancelRequested = true;
  }

  Future<void> fetchMissingCoverArt() async {
    if (state.running) return;
    final allTracks = ref.read(libraryProvider).asData?.value ?? const [];
    final targets = allTracks
        .where((t) => t.artworkPath == null || t.artworkPath!.isEmpty)
        .toList();
    if (targets.isEmpty) {
      state = const BatchMetadataState(
        lastSummary: 'All songs already have cover art.',
      );
      return;
    }

    _cancelRequested = false;
    state = BatchMetadataState(
      running: true,
      kind: BatchMetadataKind.coverArt,
      total: targets.length,
    );

    final coverArt = ref.read(coverArtServiceProvider);
    final mediaStore = ref.read(mediaStoreServiceProvider);
    final tempDir = await getTemporaryDirectory();
    var found = 0;
    var failed = 0;

    for (var i = 0; i < targets.length; i++) {
      if (_cancelRequested) break;
      final track = targets[i];
      state = BatchMetadataState(
        running: true,
        kind: BatchMetadataKind.coverArt,
        current: i,
        total: targets.length,
        found: found,
        failed: failed,
        currentTitle: track.title,
      );

      File? tempFile;
      try {
        final url = await coverArt.searchCoverArtUrl(
          title: track.title,
          artist: track.artist,
        );
        if (url != null) {
          final tempPath = p.join(
            tempDir.path,
            'batch_art_${DateTime.now().millisecondsSinceEpoch}_$i.jpg',
          );
          tempFile = File(tempPath);
          final downloaded = await coverArt.downloadImage(
            url: url,
            targetPath: tempPath,
          );
          if (downloaded != null) {
            final res = await mediaStore.embedArtwork(
              audioPath: track.filePath,
              imagePath: downloaded,
              saveSidecarOnFallback: true,
            );
            if (res.artworkPath != null) {
              await FileImage(File(res.artworkPath!)).evict();
              found++;
            } else {
              failed++;
            }
          } else {
            failed++;
          }
        } else {
          failed++;
        }
      } catch (_) {
        failed++;
      } finally {
        if (tempFile != null && await tempFile.exists()) {
          try {
            await tempFile.delete();
          } catch (_) {}
        }
      }

      if (i + 1 < targets.length && !_cancelRequested) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }

    if (found > 0) {
      await ref.read(libraryProvider.notifier).rescan();
    }
    final stopped = _cancelRequested;
    state = BatchMetadataState(
      running: false,
      lastSummary: stopped
          ? 'Cover art fetch cancelled ($found saved, $failed skipped).'
          : 'Cover art updated for $found of ${targets.length} songs.',
    );
  }

  Future<void> fetchMissingLyrics() async {
    if (state.running) return;
    final allTracks = ref.read(libraryProvider).asData?.value ?? const [];
    if (allTracks.isEmpty) {
      state = const BatchMetadataState(
        lastSummary: 'No songs in your library yet.',
      );
      return;
    }

    _cancelRequested = false;
    final lyrics = ref.read(lyricsServiceProvider);
    state = const BatchMetadataState(
      running: true,
      kind: BatchMetadataKind.lyrics,
      currentTitle: 'Checking existing .lrc files...',
    );

    final targets = <LocalTrack>[];
    for (final t in allTracks) {
      if (_cancelRequested) break;
      if (!await lyrics.hasLocalLyrics(t)) {
        targets.add(t);
      }
    }

    if (_cancelRequested) {
      state = const BatchMetadataState(lastSummary: 'Lyrics fetch cancelled.');
      return;
    }

    if (targets.isEmpty) {
      state = const BatchMetadataState(
        lastSummary: 'All songs already have .lrc lyrics.',
      );
      return;
    }

    var found = 0;
    var failed = 0;
    for (var i = 0; i < targets.length; i++) {
      if (_cancelRequested) break;
      final track = targets[i];
      state = BatchMetadataState(
        running: true,
        kind: BatchMetadataKind.lyrics,
        current: i,
        total: targets.length,
        found: found,
        failed: failed,
        currentTitle: track.title,
      );

      try {
        final res = await lyrics.fetchAndSaveForTrack(track);
        if (res.found) {
          found++;
        } else {
          failed++;
        }
      } catch (_) {
        failed++;
      }

      if (i + 1 < targets.length && !_cancelRequested) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }

    if (found > 0) {
      ref.invalidate(currentLyricsProvider);
    }
    final stopped = _cancelRequested;
    state = BatchMetadataState(
      running: false,
      lastSummary: stopped
          ? 'Lyrics fetch cancelled ($found saved, $failed skipped).'
          : 'Lyrics saved for $found of ${targets.length} songs.',
    );
  }
}

final batchMetadataProvider =
    NotifierProvider<BatchMetadataNotifier, BatchMetadataState>(
  BatchMetadataNotifier.new,
);
