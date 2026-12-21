import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../models/lyrics.dart';
import '../models/remote_track.dart';
import '../models/track.dart';
import '../services/color_extractor.dart';
import 'core_providers.dart';

Stream<T> _streamFromNotifier<T>(ValueNotifier<T> notifier) {
  late final StreamController<T> controller;
  void onChanged() {
    if (!controller.isClosed) {
      controller.add(notifier.value);
    }
  }

  controller = StreamController<T>(
    onListen: () {
      controller.add(notifier.value);
      notifier.addListener(onChanged);
    },
    onCancel: () {
      notifier.removeListener(onChanged);
      controller.close();
    },
  );
  return controller.stream;
}

final playerStateProvider = StreamProvider<PlayerState>((ref) {
  return ref.watch(audioHandlerProvider).player.playerStateStream;
});

final positionProvider = StreamProvider<Duration>((ref) {
  return ref.watch(audioHandlerProvider).player.positionStream;
});

final durationProvider = StreamProvider<Duration?>((ref) {
  return ref.watch(audioHandlerProvider).player.durationStream;
});

final shuffleEnabledProvider = StreamProvider<bool>((ref) {
  return ref.watch(audioHandlerProvider).player.shuffleModeEnabledStream;
});

final loopModeProvider = StreamProvider<LoopMode>((ref) {
  return ref.watch(audioHandlerProvider).player.loopModeStream;
});

final currentTrackProvider = StreamProvider<LocalTrack?>((ref) {
  return _streamFromNotifier(ref.watch(audioHandlerProvider).currentTrackNotifier);
});

final previewTrackProvider = StreamProvider<RemoteTrack?>((ref) {
  return _streamFromNotifier(ref.watch(audioHandlerProvider).previewTrackNotifier);
});

final queueTracksProvider = StreamProvider<List<LocalTrack>>((ref) {
  return _streamFromNotifier(ref.watch(audioHandlerProvider).queueTracksNotifier);
});

final sleepRemainingProvider = StreamProvider<Duration?>((ref) {
  return _streamFromNotifier(ref.watch(audioHandlerProvider).sleepRemainingNotifier);
});

final sleepEndOfTrackProvider = StreamProvider<bool>((ref) {
  return _streamFromNotifier(ref.watch(audioHandlerProvider).sleepEndOfTrackNotifier);
});

final currentArtworkColorProvider = FutureProvider<Color>((ref) async {
  final track = ref.watch(currentTrackProvider).asData?.value;
  final fallback = ref.watch(settingsProvider.select((s) => s.accent.color));
  if (track?.artworkPath == null) {
    return HSLColor.fromColor(fallback)
        .withLightness(0.24)
        .withSaturation(0.45)
        .toColor();
  }
  final extracted = await ColorExtractor.dominantColorFromFile(track!.artworkPath);
  return extracted ??
      HSLColor.fromColor(fallback)
          .withLightness(0.24)
          .withSaturation(0.45)
          .toColor();
});

final currentLyricsProvider = FutureProvider<LyricsDocument?>((ref) async {
  final track = ref.watch(currentTrackProvider).asData?.value;
  if (track == null) return null;
  return ref.watch(lyricsServiceProvider).loadForTrack(track);
});
