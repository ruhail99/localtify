import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/models/remote_track.dart';
import '../../core/models/track.dart';
import '../../core/services/database_service.dart';

class EqPresetDefinition {
  final String name;
  /// Gains in normalized [-1.0, 1.0] mapped across available equalizer bands.
  final List<double> curve;

  const EqPresetDefinition(this.name, this.curve);
}

const kEqPresets = <EqPresetDefinition>[
  EqPresetDefinition('Flat', [0.0, 0.0, 0.0, 0.0, 0.0]),
  EqPresetDefinition('Bass Boost', [0.85, 0.55, 0.0, -0.05, 0.1]),
  EqPresetDefinition('Vocal', [-0.25, 0.1, 0.65, 0.45, 0.05]),
  EqPresetDefinition('Rock', [0.6, 0.25, -0.15, 0.35, 0.65]),
  EqPresetDefinition('Pop', [-0.1, 0.35, 0.55, 0.3, -0.1]),
  EqPresetDefinition('Jazz', [0.4, 0.15, -0.1, 0.25, 0.45]),
  EqPresetDefinition('Classical', [0.45, 0.15, -0.15, 0.3, 0.55]),
  EqPresetDefinition('Electronic', [0.75, 0.35, -0.1, 0.3, 0.7]),
  EqPresetDefinition('Late Night', [0.35, 0.15, 0.0, -0.25, -0.4]),
];

class LocaltifyAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  final DatabaseService db;
  final AndroidEqualizer equalizer = AndroidEqualizer();
  final AndroidLoudnessEnhancer loudnessEnhancer = AndroidLoudnessEnhancer();

  late final AudioPlayer player;

  final List<LocalTrack> _queueTracks = [];
  final ValueNotifier<List<LocalTrack>> queueTracksNotifier =
      ValueNotifier<List<LocalTrack>>(const []);
  final ValueNotifier<LocalTrack?> currentTrackNotifier =
      ValueNotifier<LocalTrack?>(null);
  final ValueNotifier<RemoteTrack?> previewTrackNotifier =
      ValueNotifier<RemoteTrack?>(null);
  final ValueNotifier<Duration?> sleepRemainingNotifier =
      ValueNotifier<Duration?>(null);
  final ValueNotifier<bool> sleepEndOfTrackNotifier =
      ValueNotifier<bool>(false);

  void Function(String filePath)? onTrackStarted;

  static const MethodChannel _lifecycleChannel =
      MethodChannel('com.localtify/lifecycle');

  Timer? _sleepTimer;
  Timer? _saveTimer;
  String? _lastCountedPath;
  DateTime? _lastListenTick;
  bool _allowIdleState = false;
  bool _handlingCompletion = false;
  bool _stopping = false;
  StreamSubscription<int?>? _indexSub;
  StreamSubscription<PlaybackEvent>? _eventSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<ProcessingState>? _procStateSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<Duration>? _posSub;

  LocaltifyAudioHandler(this.db) {
    final pipeline = AudioPipeline(
      androidAudioEffects: [
        if (Platform.isAndroid) equalizer,
        if (Platform.isAndroid) loudnessEnhancer,
      ],
    );
    player = AudioPlayer(audioPipeline: pipeline);
    _lifecycleChannel.setMethodCallHandler(_handleLifecycleCall);
    _wireStreams();
  }

  Future<dynamic> _handleLifecycleCall(MethodCall call) async {
    if (call.method == 'onTaskRemoved') {
      await onTaskRemoved();
    }
    return null;
  }

  List<LocalTrack> get queueTracks => List.unmodifiable(_queueTracks);
  LocalTrack? get currentTrack => currentTrackNotifier.value;

  void _wireStreams() {
    _eventSub = player.playbackEventStream.listen(_broadcastState);
    _playingSub =
        player.playingStream.listen((_) => _broadcastState(player.playbackEvent));
    _procStateSub = player.processingStateStream
        .listen((_) => _broadcastState(player.playbackEvent));
    _durSub = player.durationStream.listen((resolved) {
      if (resolved == null || resolved <= Duration.zero) return;
      final active = mediaItem.value;
      if (active == null) return;
      final existing = active.duration;
      if (existing == null || (existing - resolved).abs() > const Duration(seconds: 1)) {
        mediaItem.add(active.copyWith(duration: resolved));
      }
    });
    _stateSub = player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        if (!_handlingCompletion) {
          _handlingCompletion = true;
          if (sleepEndOfTrackNotifier.value) {
            cancelSleepTimer();
          }
          // Pause at 0:00 instead of calling stop() so the notification and
          // Origin Island capsule remain ready to replay the queue.
          pause().then((_) => seek(Duration.zero)).catchError((_) {});
        }
      } else {
        _handlingCompletion = false;
      }
      if (state.playing) {
        _lastListenTick ??= DateTime.now();
      } else {
        _flushListenTime();
        _scheduleSaveState();
      }
    });

    _indexSub = player.currentIndexStream.listen((index) {
      if (previewTrackNotifier.value != null) return;
      if (index != null && index >= 0 && index < _queueTracks.length) {
        final track = _queueTracks[index];
        currentTrackNotifier.value = track;
        mediaItem.add(_toMediaItem(track));
        if (_lastCountedPath != track.filePath) {
          _lastCountedPath = track.filePath;
          db.recordTrackPlay(track.filePath);
          onTrackStarted?.call(track.filePath);
        }
        if (sleepEndOfTrackNotifier.value && _lastListenTick != null) {
          cancelSleepTimer();
          pause();
        }
        _scheduleSaveState();
      }
    });

    _posSub = player.positionStream.listen((_) {
      if (player.playing) {
        final now = DateTime.now();
        final prev = _lastListenTick;
        if (prev != null) {
          final delta = now.difference(prev).inMilliseconds;
          if (delta >= 15000 && delta < 120000) {
            final current = currentTrackNotifier.value;
            if (current != null && previewTrackNotifier.value == null) {
              db.addListenTime(current.filePath, delta);
            }
            _lastListenTick = now;
            _scheduleSaveState();
          }
        } else {
          _lastListenTick = now;
        }
      }
    });
  }

  void _flushListenTime() {
    final prev = _lastListenTick;
    _lastListenTick = null;
    if (prev == null || previewTrackNotifier.value != null) return;
    final current = currentTrackNotifier.value;
    if (current == null) return;
    final delta = DateTime.now().difference(prev).inMilliseconds;
    if (delta > 1500 && delta < 600000) {
      db.addListenTime(current.filePath, delta);
    }
  }

  void _scheduleSaveState() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), _persistPlaybackState);
  }

  SavedPlaybackState? _snapshotPlaybackState() {
    if (previewTrackNotifier.value != null || _queueTracks.isEmpty) return null;
    final idx = player.currentIndex ?? 0;
    return SavedPlaybackState(
      queuePaths: _queueTracks.map((t) => t.filePath).toList(),
      currentIndex: idx.clamp(0, _queueTracks.length - 1),
      positionMs: player.position.inMilliseconds,
      shuffleEnabled: player.shuffleModeEnabled,
      repeatMode: player.loopMode.index,
    );
  }

  Future<void> _persistPlaybackState([SavedPlaybackState? snapshot]) async {
    final state = snapshot ?? _snapshotPlaybackState();
    if (state == null) return;
    await db.savePlaybackState(state);
  }

  Future<void> restoreSavedQueue(List<LocalTrack> libraryTracks) async {
    if (_queueTracks.isNotEmpty || previewTrackNotifier.value != null) return;
    final saved = await db.loadPlaybackState();
    if (saved == null) return;
    final byPath = {for (final t in libraryTracks) t.filePath: t};
    final restored = saved.queuePaths
        .map((path) => byPath[path])
        .whereType<LocalTrack>()
        .toList();
    if (restored.isEmpty) return;

    final safeIdx = saved.currentIndex.clamp(0, restored.length - 1);
    _queueTracks
      ..clear()
      ..addAll(restored);
    queueTracksNotifier.value = List.unmodifiable(_queueTracks);
    queue.add(_queueTracks.map(_toMediaItem).toList());
    currentTrackNotifier.value = _queueTracks[safeIdx];
    mediaItem.add(_toMediaItem(_queueTracks[safeIdx]));
    _lastCountedPath = _queueTracks[safeIdx].filePath;

    try {
      _allowIdleState = false;
      await player.setAudioSources(
        _queueTracks.map(_toAudioSource).toList(),
        initialIndex: safeIdx,
        initialPosition: Duration(milliseconds: saved.positionMs),
        preload: true,
      );
      await player.setShuffleModeEnabled(saved.shuffleEnabled);
      final mode = LoopMode.values[saved.repeatMode.clamp(0, LoopMode.values.length - 1)];
      await player.setLoopMode(mode);
      _broadcastState(player.playbackEvent);
    } catch (_) {
      // Keep UI state empty on unplayable restored file.
    }
  }

  /// Refreshes queued/active track metadata (e.g. after fetching cover art)
  /// without interrupting playback.
  void syncTrackMetadata(List<LocalTrack> latestTracks) {
    if (_queueTracks.isEmpty || latestTracks.isEmpty) return;
    final byPath = {for (final t in latestTracks) t.filePath: t};
    var changed = false;
    for (var i = 0; i < _queueTracks.length; i++) {
      final oldTrack = _queueTracks[i];
      final updated = byPath[oldTrack.filePath];
      if (updated != null &&
          (updated.artworkPath != oldTrack.artworkPath ||
              updated.title != oldTrack.title ||
              updated.artist != oldTrack.artist ||
              updated.album != oldTrack.album ||
              updated.durationMs != oldTrack.durationMs)) {
        _queueTracks[i] = updated;
        changed = true;
      }
    }
    if (!changed) return;
    queueTracksNotifier.value = List.unmodifiable(_queueTracks);
    queue.add(_queueTracks.map(_toMediaItem).toList());
    final current = currentTrackNotifier.value;
    if (previewTrackNotifier.value == null && current != null) {
      final updatedCurrent = byPath[current.filePath];
      if (updatedCurrent != null) {
        currentTrackNotifier.value = updatedCurrent;
        mediaItem.add(_toMediaItem(updatedCurrent));
      }
    }
  }

  Future<void> playQueue(
    List<LocalTrack> tracks, {
    int initialIndex = 0,
    bool shuffle = false,
  }) async {
    if (tracks.isEmpty) return;
    _allowIdleState = false;
    _handlingCompletion = false;
    _stopping = false;
    previewTrackNotifier.value = null;
    _lastCountedPath = null;
    final safeIdx = initialIndex.clamp(0, tracks.length - 1);

    _queueTracks
      ..clear()
      ..addAll(tracks);
    queueTracksNotifier.value = List.unmodifiable(_queueTracks);
    queue.add(_queueTracks.map(_toMediaItem).toList());
    currentTrackNotifier.value = _queueTracks[safeIdx];
    mediaItem.add(_toMediaItem(_queueTracks[safeIdx]));

    await player.setAudioSources(
      _queueTracks.map(_toAudioSource).toList(),
      initialIndex: safeIdx,
      initialPosition: Duration.zero,
    );
    await player.setShuffleModeEnabled(shuffle);
    if (shuffle) {
      await player.shuffle();
    }
    unawaited(
      player.play().catchError((Object e) {
        debugPrint('[LocaltifyAudio] playQueue play error: $e');
      }),
    );
    _broadcastState(player.playbackEvent);
    _scheduleSaveState();
  }

  Future<void> playPreview(RemoteTrack remote) async {
    _flushListenTime();
    _allowIdleState = false;
    _handlingCompletion = false;
    _stopping = false;
    _lastCountedPath = null;
    previewTrackNotifier.value = remote;
    final item = MediaItem(
      id: remote.audioUrl,
      title: remote.title,
      artist: remote.artist,
      album: '${remote.sourceLabel} (Preview)',
      duration: remote.durationMs > 0 ? remote.duration : null,
      artUri: remote.artworkUrl != null ? Uri.tryParse(remote.artworkUrl!) : null,
    );
    mediaItem.add(item);
    await player.setAudioSources(
      [AudioSource.uri(Uri.parse(remote.audioUrl), tag: item)],
      initialIndex: 0,
      initialPosition: Duration.zero,
    );
    unawaited(
      player.play().catchError((Object e) {
        debugPrint('[LocaltifyAudio] playPreview play error: $e');
      }),
    );
    _broadcastState(player.playbackEvent);
  }

  Future<void> playNext(LocalTrack track) async {
    if (previewTrackNotifier.value != null || _queueTracks.isEmpty) {
      await playQueue([track]);
      return;
    }
    final insertAt = ((player.currentIndex ?? -1) + 1).clamp(0, _queueTracks.length);
    _queueTracks.insert(insertAt, track);
    queueTracksNotifier.value = List.unmodifiable(_queueTracks);
    queue.add(_queueTracks.map(_toMediaItem).toList());
    await player.insertAudioSource(insertAt, _toAudioSource(track));
    _scheduleSaveState();
  }

  Future<void> addToQueue(LocalTrack track) async {
    if (previewTrackNotifier.value != null || _queueTracks.isEmpty) {
      await playQueue([track]);
      return;
    }
    _queueTracks.add(track);
    queueTracksNotifier.value = List.unmodifiable(_queueTracks);
    queue.add(_queueTracks.map(_toMediaItem).toList());
    await player.addAudioSource(_toAudioSource(track));
    _scheduleSaveState();
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= _queueTracks.length) return;
    _queueTracks.removeAt(index);
    queueTracksNotifier.value = List.unmodifiable(_queueTracks);
    queue.add(_queueTracks.map(_toMediaItem).toList());
    await player.removeAudioSourceAt(index);
    if (_queueTracks.isEmpty) {
      currentTrackNotifier.value = null;
      mediaItem.add(null);
    }
    _scheduleSaveState();
  }

  Future<void> moveQueueItem(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _queueTracks.length) return;
    final target = newIndex.clamp(0, _queueTracks.length - 1);
    if (oldIndex == target) return;
    final moved = _queueTracks.removeAt(oldIndex);
    _queueTracks.insert(target, moved);
    queueTracksNotifier.value = List.unmodifiable(_queueTracks);
    queue.add(_queueTracks.map(_toMediaItem).toList());
    await player.moveAudioSource(oldIndex, target);
    _scheduleSaveState();
  }

  Future<void> clearQueue() async {
    _allowIdleState = true;
    _handlingCompletion = false;
    _queueTracks.clear();
    queueTracksNotifier.value = const [];
    currentTrackNotifier.value = null;
    previewTrackNotifier.value = null;
    queue.add(const []);
    mediaItem.add(null);
    await player.stop();
    await player.clearAudioSources();
    _broadcastState(player.playbackEvent);
  }

  Future<void> skipToQueueIndex(int index) async {
    if (index < 0 || index >= _queueTracks.length) return;
    _allowIdleState = false;
    _handlingCompletion = false;
    _stopping = false;
    final wasPreview = previewTrackNotifier.value != null;
    previewTrackNotifier.value = null;
    final target = _queueTracks[index];
    currentTrackNotifier.value = target;
    mediaItem.add(_toMediaItem(target));
    if (wasPreview) {
      await player.setAudioSources(
        _queueTracks.map(_toAudioSource).toList(),
        initialIndex: index,
        initialPosition: Duration.zero,
      );
    } else {
      await player.seek(Duration.zero, index: index);
    }
    if (!player.playing) {
      unawaited(
        player.play().catchError((Object e) {
          debugPrint('[LocaltifyAudio] skipToQueueIndex play error: $e');
        }),
      );
    }
    _broadcastState(player.playbackEvent);
  }

  Future<void> toggleShuffle() async {
    final next = !player.shuffleModeEnabled;
    await player.setShuffleModeEnabled(next);
    if (next) {
      await player.shuffle();
    }
    _broadcastState(player.playbackEvent);
    _scheduleSaveState();
  }

  Future<void> cycleRepeatMode() async {
    final next = switch (player.loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    await player.setLoopMode(next);
    _broadcastState(player.playbackEvent);
    _scheduleSaveState();
  }

  // --- Sleep timer ---

  void setSleepTimer(Duration duration) {
    _sleepTimer?.cancel();
    sleepEndOfTrackNotifier.value = false;
    sleepRemainingNotifier.value = duration;
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final current = sleepRemainingNotifier.value;
      if (current == null || current <= const Duration(seconds: 1)) {
        cancelSleepTimer();
        pause();
      } else {
        sleepRemainingNotifier.value = current - const Duration(seconds: 1);
      }
    });
  }

  void setSleepEndOfTrack() {
    _sleepTimer?.cancel();
    sleepRemainingNotifier.value = null;
    sleepEndOfTrackNotifier.value = true;
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepRemainingNotifier.value = null;
    sleepEndOfTrackNotifier.value = false;
  }

  // --- Audio effects & speed ---

  Future<void> applyEqualizerPreset(String presetName, {bool? enabled}) async {
    if (!Platform.isAndroid) return;
    if (enabled != null) {
      await equalizer.setEnabled(enabled);
    }
    final preset = kEqPresets.firstWhere(
      (p) => p.name == presetName,
      orElse: () => kEqPresets.first,
    );
    try {
      final params = await equalizer.parameters;
      final bands = params.bands;
      if (bands.isEmpty) return;
      final maxAbs = (params.maxDecibels - params.minDecibels) / 2;
      final center = (params.maxDecibels + params.minDecibels) / 2;
      for (var i = 0; i < bands.length; i++) {
        final t = bands.length == 1 ? 0.5 : i / (bands.length - 1);
        final curvePos = t * (preset.curve.length - 1);
        final lo = curvePos.floor();
        final hi = curvePos.ceil();
        final frac = curvePos - lo;
        final gainNorm = preset.curve[lo] * (1 - frac) + preset.curve[hi] * frac;
        final targetDb = (center + gainNorm * maxAbs * 0.72)
            .clamp(params.minDecibels, params.maxDecibels);
        await bands[i].setGain(targetDb);
      }
    } catch (_) {
      // Equalizer parameters become available once audio session opens on Android.
    }
  }

  Future<void> setLoudnessBoostDb(double db) async {
    if (!Platform.isAndroid) return;
    final clamped = db.clamp(0.0, 12.0);
    await loudnessEnhancer.setEnabled(clamped > 0.1);
    await loudnessEnhancer.setTargetGain(clamped);
  }

  // --- AudioService overrides ---

  @override
  Future<void> play() async {
    try {
      debugPrint('[LocaltifyAudio] play');
      _allowIdleState = false;
      _stopping = false;
      unawaited(
        player.play().catchError((Object e) {
          debugPrint('[LocaltifyAudio] play error: $e');
        }),
      );
      _broadcastState(player.playbackEvent);
    } catch (e, st) {
      debugPrint('[LocaltifyAudio] play failed: $e\n$st');
    }
  }

  @override
  Future<void> pause() async {
    try {
      debugPrint('[LocaltifyAudio] pause');
      await player.pause();
      _broadcastState(player.playbackEvent);
    } catch (e, st) {
      debugPrint('[LocaltifyAudio] pause failed: $e\n$st');
    }
  }

  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    debugPrint('[LocaltifyAudio] click: $button (playing=${player.playing})');
    switch (button) {
      case MediaButton.media:
        if (player.playing) {
          await pause();
        } else {
          await play();
        }
      case MediaButton.next:
        await skipToNext();
      case MediaButton.previous:
        await skipToPrevious();
    }
  }

  @override
  Future<void> seek(Duration position) async {
    try {
      await player.seek(position);
      _broadcastState(player.playbackEvent);
    } catch (e, st) {
      debugPrint('[LocaltifyAudio] seek failed: $e\n$st');
    }
  }

  @override
  Future<void> skipToNext() async {
    try {
      debugPrint('[LocaltifyAudio] skipToNext');
      if (player.hasNext) {
        await player.seekToNext();
      } else if (_queueTracks.isNotEmpty) {
        await player.seek(Duration.zero, index: 0);
      }
      _broadcastState(player.playbackEvent);
    } catch (e, st) {
      debugPrint('[LocaltifyAudio] skipToNext failed: $e\n$st');
    }
  }

  @override
  Future<void> skipToPrevious() async {
    try {
      debugPrint('[LocaltifyAudio] skipToPrevious');
      if (player.position > const Duration(seconds: 3)) {
        await player.seek(Duration.zero);
      } else if (player.hasPrevious) {
        await player.seekToPrevious();
      } else if (_queueTracks.isNotEmpty) {
        await player.seek(Duration.zero, index: _queueTracks.length - 1);
      }
      _broadcastState(player.playbackEvent);
    } catch (e, st) {
      debugPrint('[LocaltifyAudio] skipToPrevious failed: $e\n$st');
    }
  }

  @override
  Future<void> skipToQueueItem(int index) => skipToQueueIndex(index);

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enabled = shuffleMode != AudioServiceShuffleMode.none;
    await player.setShuffleModeEnabled(enabled);
    if (enabled) await player.shuffle();
    _broadcastState(player.playbackEvent);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    final mode = switch (repeatMode) {
      AudioServiceRepeatMode.none => LoopMode.off,
      AudioServiceRepeatMode.one => LoopMode.one,
      AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => LoopMode.all,
    };
    await player.setLoopMode(mode);
    _broadcastState(player.playbackEvent);
  }

  @override
  Future<void> onTaskRemoved() async {
    // Stop playback, cancel notification/Origin Island, and close the service when swiped from Recents.
    debugPrint('[LocaltifyAudio] onTaskRemoved');
    await stop();
  }

  @override
  Future<void> stop() async {
    if (_stopping) return;
    _stopping = true;
    try {
      debugPrint('[LocaltifyAudio] stop');
      _allowIdleState = true;
      _handlingCompletion = false;
      _saveTimer?.cancel();
      _flushListenTime();
      final snapshot = _snapshotPlaybackState();
      // Persist best-effort without blocking stop(), so teardown from Recents
      // silences playback and dismisses the notification immediately.
      final saveFuture = _persistPlaybackState(snapshot)
          .timeout(const Duration(milliseconds: 200))
          .catchError((Object e) {
        debugPrint('[LocaltifyAudio] stop persist error: $e');
      });
      await player.stop();
      _broadcastState(player.playbackEvent);
      await super.stop();
      await saveFuture;
    } catch (e, st) {
      debugPrint('[LocaltifyAudio] stop failed: $e\n$st');
    } finally {
      _stopping = false;
    }
  }

  Future<void> disposeHandler() async {
    _lifecycleChannel.setMethodCallHandler(null);
    _sleepTimer?.cancel();
    _saveTimer?.cancel();
    await _indexSub?.cancel();
    await _eventSub?.cancel();
    await _stateSub?.cancel();
    await _playingSub?.cancel();
    await _procStateSub?.cancel();
    await _durSub?.cancel();
    await _posSub?.cancel();
    queueTracksNotifier.dispose();
    currentTrackNotifier.dispose();
    previewTrackNotifier.dispose();
    sleepRemainingNotifier.dispose();
    sleepEndOfTrackNotifier.dispose();
    await player.dispose();
  }

  AudioSource _toAudioSource(LocalTrack track) {
    final uri = track.filePath.isNotEmpty
        ? Uri.file(track.filePath)
        : Uri.parse(track.contentUri);
    return AudioSource.uri(uri, tag: _toMediaItem(track));
  }

  MediaItem _toMediaItem(LocalTrack track) {
    return MediaItem(
      id: track.filePath.isNotEmpty ? track.filePath : track.id,
      title: track.title,
      artist: track.artist,
      album: track.album,
      duration: track.durationMs > 0 ? track.duration : null,
      artUri: track.artworkPath != null ? Uri.file(track.artworkPath!) : null,
    );
  }

  void _broadcastState(PlaybackEvent event) {
    final playing = player.playing;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.play,
          MediaAction.pause,
          MediaAction.playPause,
          MediaAction.skipToPrevious,
          MediaAction.skipToNext,
          MediaAction.stop,
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.setShuffleMode,
          MediaAction.setRepeatMode,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (player.processingState) {
          // Never drop to idle mid-switch; AudioService treats idle as stop()
          // and dismisses the notification and Origin Island capsule.
          ProcessingState.idle =>
            (!_allowIdleState &&
                    (_queueTracks.isNotEmpty || previewTrackNotifier.value != null))
                ? AudioProcessingState.loading
                : AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: playing,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
        queueIndex: event.currentIndex,
        shuffleMode: player.shuffleModeEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (player.loopMode) {
          LoopMode.off => AudioServiceRepeatMode.none,
          LoopMode.one => AudioServiceRepeatMode.one,
          LoopMode.all => AudioServiceRepeatMode.all,
        },
      ),
    );
  }
}
