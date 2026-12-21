import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../features/player/localtify_audio_handler.dart';
import '../models/app_settings.dart';
import '../services/catalog_service.dart';
import '../services/cover_art_service.dart';
import '../services/database_service.dart';
import '../services/download_service.dart';
import '../services/lyrics_service.dart';
import '../services/m3u_service.dart';
import '../services/media_store_service.dart';
import '../services/share_intent_service.dart';
import '../services/yt_dlp_service.dart';
import '../services/zip_backup_service.dart';

final databaseServiceProvider = Provider<DatabaseService>((ref) {
  throw UnimplementedError('Override in main.dart');
});

final audioHandlerProvider = Provider<LocaltifyAudioHandler>((ref) {
  throw UnimplementedError('Override in main.dart');
});

final mediaStoreServiceProvider = Provider<MediaStoreService>((ref) {
  return MediaStoreService();
});

final lyricsServiceProvider = Provider<LyricsService>((ref) {
  return LyricsService(ref.watch(mediaStoreServiceProvider));
});

final m3uServiceProvider = Provider<M3uService>((ref) {
  return M3uService(ref.watch(mediaStoreServiceProvider));
});

final zipBackupServiceProvider = Provider<ZipBackupService>((ref) {
  return ZipBackupService(
    ref.watch(mediaStoreServiceProvider),
    ref.watch(databaseServiceProvider),
    ref.watch(m3uServiceProvider),
  );
});

final catalogServiceProvider = Provider<CatalogService>((ref) {
  return CatalogService();
});

final ytDlpServiceProvider = Provider<YtDlpService>((ref) {
  return YtDlpService();
});

final coverArtServiceProvider = Provider<CoverArtService>((ref) {
  return CoverArtService();
});

final shareIntentServiceProvider = Provider<ShareIntentService>((ref) {
  final service = ShareIntentService();
  ref.onDispose(service.dispose);
  return service;
});

class PendingSharedUrlNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setUrl(String url) => state = url;
  void clear() => state = null;
}

final pendingSharedUrlProvider =
    NotifierProvider<PendingSharedUrlNotifier, String?>(
  PendingSharedUrlNotifier.new,
);

final downloadServiceProvider = Provider<DownloadService>((ref) {
  return DownloadService(
    ref.watch(mediaStoreServiceProvider),
    ref.watch(ytDlpServiceProvider),
    ref.watch(coverArtServiceProvider),
    lyricsService: ref.watch(lyricsServiceProvider),
  );
});

final musicFolderInfoProvider = FutureProvider<MusicFolderInfo>((ref) async {
  return ref.watch(mediaStoreServiceProvider).ensureMusicFolder();
});

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    _hydrate();
    return const AppSettings();
  }

  Future<void> _hydrate() async {
    final loaded = await ref.read(databaseServiceProvider).loadSettings();
    state = loaded;
    final handler = ref.read(audioHandlerProvider);
    await handler.player.setSpeed(loaded.playbackSpeed);
    await handler.player.setSkipSilenceEnabled(loaded.skipSilence);
    await handler.applyEqualizerPreset(
      loaded.equalizerPreset,
      enabled: loaded.equalizerEnabled,
    );
    await handler.setLoudnessBoostDb(loaded.loudnessBoostDb);
  }

  Future<void> update(AppSettings next) async {
    state = next;
    await ref.read(databaseServiceProvider).saveSettings(next);
  }

  Future<void> setAccent(AccentPreset accent) => update(state.copyWith(accent: accent));

  Future<void> setCatalogSource({
    required String baseUrl,
    required String searchPath,
    bool markOnboardingDone = true,
  }) =>
      update(
        state.copyWith(
          catalogBaseUrl: baseUrl.trim(),
          catalogSearchPath: searchPath.trim().isEmpty
              ? AppSettings.defaultCatalogSearchPath
              : searchPath.trim(),
          catalogOnboardingDone:
              markOnboardingDone ? true : state.catalogOnboardingDone,
        ),
      );

  Future<void> skipCatalogOnboarding() =>
      update(state.copyWith(catalogOnboardingDone: true));

  Future<void> setPlayWhileDownloading(bool value) =>
      update(state.copyWith(playWhileDownloading: value));

  Future<void> setIncludeAllDeviceMusic(bool value) =>
      update(state.copyWith(includeAllDeviceMusic: value));

  Future<void> addExtraFolder(String folderPath) {
    if (state.extraFolders.contains(folderPath)) return Future.value();
    return update(state.copyWith(extraFolders: [...state.extraFolders, folderPath]));
  }

  Future<void> removeExtraFolder(String folderPath) => update(
        state.copyWith(
          extraFolders: state.extraFolders.where((f) => f != folderPath).toList(),
        ),
      );

  Future<void> setSortOrder(LibrarySortOrder order) =>
      update(state.copyWith(sortOrder: order));

  Future<void> toggleGridView() =>
      update(state.copyWith(libraryGridView: !state.libraryGridView));

  Future<void> setSkipSilence(bool enabled) async {
    await ref.read(audioHandlerProvider).player.setSkipSilenceEnabled(enabled);
    await update(state.copyWith(skipSilence: enabled));
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    await ref.read(audioHandlerProvider).player.setSpeed(clamped);
    await update(state.copyWith(playbackSpeed: clamped));
  }

  Future<void> setEqualizer({bool? enabled, String? preset}) async {
    final nextEnabled = enabled ?? state.equalizerEnabled;
    final nextPreset = preset ?? state.equalizerPreset;
    await ref.read(audioHandlerProvider).applyEqualizerPreset(
          nextPreset,
          enabled: nextEnabled,
        );
    await update(
      state.copyWith(
        equalizerEnabled: nextEnabled,
        equalizerPreset: nextPreset,
      ),
    );
  }

  Future<void> setLoudnessBoostDb(double db) async {
    await ref.read(audioHandlerProvider).setLoudnessBoostDb(db);
    await update(state.copyWith(loudnessBoostDb: db));
  }

  Future<void> setAutoDownloadLyrics(bool value) =>
      update(state.copyWith(autoDownloadLyrics: value));

  Future<void> setAdBlockEnabled(bool value) =>
      update(state.copyWith(adBlockEnabled: value));
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

class AudioPermissionNotifier extends Notifier<bool> {
  @override
  bool build() {
    checkPermission();
    return false;
  }

  Future<bool> checkPermission() async {
    if (!Platform.isAndroid) {
      state = true;
      return true;
    }
    final audio = await Permission.audio.status;
    final storage = await Permission.storage.status;
    final granted = audio.isGranted || storage.isGranted;
    state = granted;
    return granted;
  }

  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) {
      state = true;
      return true;
    }
    final audioRes = await Permission.audio.request();
    var granted = audioRes.isGranted;
    if (!granted) {
      final storageRes = await Permission.storage.request();
      granted = storageRes.isGranted;
    }
    // Request notifications for lock-screen/foreground playback controls (non-blocking).
    await Permission.notification.request();
    state = granted;
    return granted;
  }
}

final audioPermissionProvider = NotifierProvider<AudioPermissionNotifier, bool>(
  AudioPermissionNotifier.new,
);
