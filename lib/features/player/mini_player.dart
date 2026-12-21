import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/remote_track.dart';
import '../../core/providers/core_providers.dart';
import '../../core/providers/download_providers.dart';
import '../../core/providers/library_providers.dart';
import '../../core/providers/player_providers.dart';
import '../../widgets/artwork_image.dart';

class MiniPlayer extends ConsumerWidget {
  final VoidCallback onTap;

  const MiniPlayer({super.key, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(currentTrackProvider).asData?.value;
    final preview = ref.watch(previewTrackProvider).asData?.value;
    if (track == null && preview == null) return const SizedBox.shrink();

    final playerState = ref.watch(playerStateProvider).asData?.value;
    final playing = playerState?.playing ?? false;
    final position = ref.watch(positionProvider).asData?.value ?? Duration.zero;
    final total = ref.watch(durationProvider).asData?.value ??
        (preview?.duration ?? track?.duration ?? Duration.zero);
    final progress = total.inMilliseconds > 0
        ? (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    final rawTint = preview != null
        ? const Color(0xFF1F2B38)
        : (ref.watch(currentArtworkColorProvider).asData?.value ??
            const Color(0xFF3A1A2B));
    final bgColor = Color.lerp(rawTint, Colors.black, 0.25)!;
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));
    final downloads = ref.watch(downloadsProvider);
    final activeDownload = preview == null
        ? null
        : downloads
            .where((d) => d.track.audioUrl == preview.audioUrl)
            .firstOrNull;
    final isActivelyDownloading = activeDownload != null &&
        (activeDownload.status == DownloadStatus.downloading ||
            activeDownload.status == DownloadStatus.saving);
    final liked = track != null &&
        (ref.watch(likedPathsProvider).asData?.value.contains(track.filePath) ??
            false);
    final handler = ref.read(audioHandlerProvider);

    final statusLine = preview != null
        ? isActivelyDownloading
            ? activeDownload.status == DownloadStatus.saving
                ? 'Saving to Music/Localtify/...'
                : 'Downloading ${(activeDownload.progress * 100).round()}%'
            : activeDownload?.status == DownloadStatus.completed
                ? 'Saved to Music/Localtify/'
                : 'Streaming preview'
        : track!.formatLabel;

    final displayTitle = preview?.title ?? track!.title;
    final displayArtist = preview?.artist ?? track!.artist;

    return GestureDetector(
      onTap: preview == null ? onTap : null,
      onHorizontalDragEnd: preview == null
          ? (details) {
              final v = details.primaryVelocity ?? 0;
              if (v < -300) {
                handler.skipToNext();
              } else if (v > 300) {
                handler.skipToPrevious();
              }
            }
          : null,
      child: Container(
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 4),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          boxShadow: const [
            BoxShadow(
              color: Colors.black54,
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 4, 7),
              child: Row(
                children: [
                  ArtworkImage(
                    filePath: preview == null ? track?.artworkPath : null,
                    networkUrl: preview?.artworkUrl,
                    size: 42,
                    borderRadius: 5,
                    seed: preview?.title ?? (track!.album + track.artist),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: displayTitle,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              TextSpan(
                                text: ' • $displayArtist',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 1),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              preview != null
                                  ? Icons.cloud_outlined
                                  : Icons.headphones_rounded,
                              size: 12,
                              color: accent,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                statusLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (preview == null && track != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        liked
                            ? Icons.check_circle_rounded
                            : Icons.add_circle_outline_rounded,
                        color: liked ? accent : Colors.white,
                        size: 24,
                      ),
                      onPressed: () => ref
                          .read(likedPathsProvider.notifier)
                          .toggle(track.filePath),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 30,
                    ),
                    onPressed: () => playing ? handler.pause() : handler.play(),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 2,
              child: LinearProgressIndicator(
                value: isActivelyDownloading && activeDownload.progress > 0
                    ? activeDownload.progress
                    : progress,
                backgroundColor: Colors.white24,
                valueColor: AlwaysStoppedAnimation<Color>(
                  isActivelyDownloading ? accent : Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
