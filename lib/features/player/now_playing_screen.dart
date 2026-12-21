import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/theme.dart';
import '../../core/providers/core_providers.dart';
import '../../core/providers/library_providers.dart';
import '../../core/providers/player_providers.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/artwork_image.dart';
import 'equalizer_sheet.dart';
import 'lyrics_sheet.dart';
import 'queue_sheet.dart';
import 'track_options_sheet.dart';

class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final track = ref.watch(currentTrackProvider).asData?.value;
    if (track == null) {
      return Container(
        height: 220,
        decoration: const BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: const Center(child: Text('Nothing playing right now')),
      );
    }

    final handler = ref.read(audioHandlerProvider);
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));
    final tint = ref.watch(currentArtworkColorProvider).asData?.value ??
        const Color(0xFF3A1A2B);
    final lyricsDoc = ref.watch(currentLyricsProvider).asData?.value;
    final playerState = ref.watch(playerStateProvider).asData?.value;
    final playing = playerState?.playing ?? false;
    final shuffle = ref.watch(shuffleEnabledProvider).asData?.value ?? false;
    final loopMode = ref.watch(loopModeProvider).asData?.value ?? LoopMode.off;
    final position = ref.watch(positionProvider).asData?.value ?? Duration.zero;
    final duration = ref.watch(durationProvider).asData?.value ?? track.duration;
    final liked = ref
            .watch(likedPathsProvider)
            .asData
            ?.value
            .contains(track.filePath) ??
        false;
    final sleepRemaining = ref.watch(sleepRemainingProvider).asData?.value;
    final sleepEndOfTrack =
        ref.watch(sleepEndOfTrackProvider).asData?.value ?? false;
    final speed = ref.watch(settingsProvider.select((s) => s.playbackSpeed));
    final eqEnabled =
        ref.watch(settingsProvider.select((s) => s.equalizerEnabled));

    final maxMs =
        duration.inMilliseconds > 0 ? duration.inMilliseconds.toDouble() : 1.0;
    final sliderValue =
        (_dragValue ?? position.inMilliseconds.toDouble()).clamp(0.0, maxMs);
    final mediaQuery = MediaQuery.of(context);
    final artSize = (mediaQuery.size.width - 48).clamp(220.0, 360.0);

    // Rich Spotify-style artwork-tinted background colors
    final topColor = Color.lerp(tint, Colors.black, 0.08)!;
    final midColor = Color.lerp(tint, Colors.black, 0.42)!;
    final bottomColor = Color.lerp(tint, Colors.black, 0.62)!;
    final cardColor = Color.lerp(tint, Colors.black, 0.22)!;

    // Active synced lyric line preview under album art
    String? activeLyricLine;
    List<String> lyricPreviewLines = const [];
    if (lyricsDoc != null && lyricsDoc.lines.isNotEmpty) {
      if (lyricsDoc.isSynced) {
        final idx = lyricsDoc.activeIndexAt(position);
        final safeIdx = idx >= 0 ? idx : 0;
        activeLyricLine = lyricsDoc.lines[safeIdx].text;
        lyricPreviewLines = lyricsDoc.lines
            .skip(safeIdx)
            .take(3)
            .map((l) => l.text)
            .toList();
      } else {
        activeLyricLine = lyricsDoc.lines.first.text;
        lyricPreviewLines =
            lyricsDoc.lines.take(3).map((l) => l.text).toList();
      }
    }

    final audioBadge = eqEnabled
        ? 'EQ On • ${track.formatLabel}'
        : speed != 1.0
            ? '${speed.toStringAsFixed(1)}× • ${track.formatLabel}'
            : '${track.formatLabel}${track.bitrate > 0 ? ' • ${formatBitrate(track.bitrate)}' : ''}';

    return Container(
      height: mediaQuery.size.height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.55, 1.0],
          colors: [topColor, midColor, bottomColor],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Top bar
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 32,
                      color: Colors.white,
                    ),
                    onPressed: () => Navigator.pop(context),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          'PLAYING FROM ${track.folderName.toUpperCase()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            letterSpacing: 1.0,
                            fontWeight: FontWeight.w500,
                            color: Colors.white70,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          track.album,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                    onPressed: () => showTrackOptionsSheet(context, ref, track),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  24,
                  16,
                  24,
                  20 + mediaQuery.padding.bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Swipeable square album art
                    Center(
                      child: GestureDetector(
                        onHorizontalDragEnd: (details) {
                          final v = details.primaryVelocity ?? 0;
                          if (v < -350) {
                            handler.skipToNext();
                          } else if (v > 350) {
                            handler.skipToPrevious();
                          }
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.42),
                                blurRadius: 28,
                                offset: const Offset(0, 14),
                              ),
                            ],
                          ),
                          child: ArtworkImage(
                            filePath: track.artworkPath,
                            size: artSize,
                            borderRadius: 10,
                            seed: track.album + track.artist,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    // Inline synced lyric preview (Spotify style)
                    if (activeLyricLine != null &&
                        activeLyricLine.trim().isNotEmpty)
                      GestureDetector(
                        onTap: () => showLyricsSheet(context, ref),
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 18),
                          child: Text(
                            activeLyricLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: 12),
                    // Track title + artist + Spotify circular Add/Check button
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Sleep timer',
                          icon: Icon(
                            Icons.bedtime_outlined,
                            color: (sleepEndOfTrack || sleepRemaining != null)
                                ? accent
                                : Colors.white70,
                            size: 24,
                          ),
                          onPressed: () => _showSleepTimerSheet(context, ref),
                        ),
                        IconButton(
                          tooltip: liked ? 'Saved to Liked Songs' : 'Like song',
                          icon: Icon(
                            liked
                                ? Icons.check_circle_rounded
                                : Icons.add_circle_outline_rounded,
                            color: liked ? accent : Colors.white,
                            size: 29,
                          ),
                          onPressed: () => ref
                              .read(likedPathsProvider.notifier)
                              .toggle(track.filePath),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Slim white Spotify seekbar
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: Colors.white,
                        inactiveTrackColor: Colors.white24,
                        thumbColor: Colors.white,
                        trackHeight: 2.8,
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                        overlayShape:
                            const RoundSliderOverlayShape(overlayRadius: 14),
                        trackShape: const RectangularSliderTrackShape(),
                      ),
                      child: Slider(
                        value: sliderValue,
                        min: 0,
                        max: maxMs,
                        onChanged: (v) => setState(() => _dragValue = v),
                        onChangeEnd: (v) {
                          setState(() => _dragValue = null);
                          handler.seek(Duration(milliseconds: v.round()));
                        },
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          formatDuration(
                            Duration(milliseconds: sliderValue.round()),
                          ),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Colors.white70,
                          ),
                        ),
                        if (sleepEndOfTrack || sleepRemaining != null)
                          Text(
                            sleepEndOfTrack
                                ? 'Timer: End of track'
                                : 'Timer: ${formatDuration(sleepRemaining!)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        Text(
                          formatDuration(duration),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Spotify transport controls
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.shuffle_rounded,
                            color: shuffle ? accent : Colors.white,
                            size: 24,
                          ),
                          onPressed: handler.toggleShuffle,
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.skip_previous_rounded,
                            size: 40,
                            color: Colors.white,
                          ),
                          onPressed: handler.skipToPrevious,
                        ),
                        Material(
                          color: Colors.white,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () =>
                                playing ? handler.pause() : handler.play(),
                            child: SizedBox(
                              width: 66,
                              height: 66,
                              child: Icon(
                                playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.black,
                                size: 38,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.skip_next_rounded,
                            size: 40,
                            color: Colors.white,
                          ),
                          onPressed: handler.skipToNext,
                        ),
                        IconButton(
                          icon: Icon(
                            loopMode == LoopMode.one
                                ? Icons.repeat_one_rounded
                                : Icons.repeat_rounded,
                            color: loopMode == LoopMode.off
                                ? Colors.white
                                : accent,
                            size: 24,
                          ),
                          onPressed: handler.cycleRepeatMode,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    // Bottom utility row (green audio/EQ label on left, Share + Queue on right)
                    Row(
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => showEqualizerSheet(context, ref),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 6,
                              horizontal: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.graphic_eq_rounded,
                                  color: accent,
                                  size: 18,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  audioBadge,
                                  style: TextStyle(
                                    color: accent,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Share',
                          icon: const Icon(
                            Icons.share_outlined,
                            color: Colors.white,
                            size: 22,
                          ),
                          onPressed: () => SharePlus.instance.share(
                            ShareParams(
                              files: [XFile(track.filePath)],
                              text: '${track.artist} - ${track.title}',
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Queue',
                          icon: const Icon(
                            Icons.queue_music_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                          onPressed: () => showQueueSheet(context, ref),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    // Spotify-style rounded tinted Lyrics card at bottom
                    Material(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(14),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => showLyricsSheet(context, ref),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 16, 14, 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Lyrics',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: const BoxDecoration(
                                      color: Colors.black26,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.open_in_full_rounded,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              if (lyricPreviewLines.isNotEmpty)
                                for (final line in lyricPreviewLines)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: Text(
                                      line,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                        height: 1.25,
                                      ),
                                    ),
                                  )
                              else
                                const Text(
                                  'Tap to fetch synced lyrics automatically or add your own.',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.white70,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSleepTimerSheet(BuildContext context, WidgetRef ref) {
    final handler = ref.read(audioHandlerProvider);
    final options = <(String, VoidCallback)>[
      ('5 minutes', () => handler.setSleepTimer(const Duration(minutes: 5))),
      ('10 minutes', () => handler.setSleepTimer(const Duration(minutes: 10))),
      ('15 minutes', () => handler.setSleepTimer(const Duration(minutes: 15))),
      ('30 minutes', () => handler.setSleepTimer(const Duration(minutes: 30))),
      ('45 minutes', () => handler.setSleepTimer(const Duration(minutes: 45))),
      ('60 minutes', () => handler.setSleepTimer(const Duration(minutes: 60))),
      ('End of current track', handler.setSleepEndOfTrack),
    ];

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Sleep timer',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            for (final (label, action) in options)
              ListTile(
                title: Text(label),
                onTap: () {
                  action();
                  Navigator.pop(ctx);
                },
              ),
            ListTile(
              leading:
                  const Icon(Icons.timer_off_outlined, color: kTextSecondary),
              title: const Text('Turn off timer'),
              onTap: () {
                handler.cancelSleepTimer();
                Navigator.pop(ctx);
              },
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
