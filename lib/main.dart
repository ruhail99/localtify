import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app_shell.dart';
import 'app/theme.dart';
import 'core/providers/core_providers.dart';
import 'core/services/database_service.dart';
import 'features/player/localtify_audio_handler.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: kNavSurface,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final db = DatabaseService();
  await db.database;

  final audioHandler = await AudioService.init<LocaltifyAudioHandler>(
    builder: () => LocaltifyAudioHandler(db),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.localtify.audio.playback',
      androidNotificationChannelName: 'Localtify Playback',
      androidNotificationChannelDescription:
          'Media playback controls for Localtify',
      androidNotificationIcon: 'drawable/ic_stat_localtify',
      notificationColor: Color(0xFF1DB954),
      // Keep foreground service active on pause so Android/OriginOS doesn't kill
      // the playback notification or collapse Origin Island unexpectedly.
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: false,
      artDownscaleWidth: 512,
      artDownscaleHeight: 512,
      preloadArtwork: false,
    ),
  );

  runApp(
    ProviderScope(
      overrides: [
        databaseServiceProvider.overrideWithValue(db),
        audioHandlerProvider.overrideWithValue(audioHandler),
      ],
      child: const LocaltifyApp(),
    ),
  );
}

class LocaltifyApp extends ConsumerWidget {
  const LocaltifyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));
    return MaterialApp(
      title: 'Localtify',
      debugShowCheckedModeBanner: false,
      theme: buildLocaltifyTheme(accent),
      home: const AppShell(),
    );
  }
}
