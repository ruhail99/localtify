import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/theme.dart';
import '../core/models/track.dart';
import '../core/providers/core_providers.dart';
import '../core/providers/library_providers.dart';
import '../core/providers/player_providers.dart';
import '../core/utils/formatters.dart';
import '../features/player/track_options_sheet.dart';
import 'artwork_image.dart';

class TrackTile extends ConsumerWidget {
  final LocalTrack track;
  final VoidCallback onTap;
  final VoidCallback? onMore;
  final Widget? trailing;
  final bool showDuration;
  final int? indexNumber;

  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.onMore,
    this.trailing,
    this.showDuration = false,
    this.indexNumber,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(currentTrackProvider).asData?.value;
    final preview = ref.watch(previewTrackProvider).asData?.value;
    final isCurrent = preview == null && current?.filePath == track.filePath;
    final isPlaying =
        isCurrent && (ref.watch(playerStateProvider).asData?.value.playing ?? false);
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));
    final liked = ref
            .watch(likedPathsProvider)
            .asData
            ?.value
            .contains(track.filePath) ??
        false;

    return InkWell(
      onTap: onTap,
      onLongPress: () =>
          (onMore ?? () => showTrackOptionsSheet(context, ref, track))(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            if (indexNumber != null)
              SizedBox(
                width: 28,
                child: Text(
                  '$indexNumber',
                  style: TextStyle(
                    color: isCurrent ? accent : kTextSecondary,
                    fontSize: 13,
                    fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ArtworkImage(
              filePath: track.artworkPath,
              size: 50,
              borderRadius: 6,
              seed: track.album + track.artist,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (isCurrent) ...[
                        Icon(
                          isPlaying
                              ? Icons.equalizer_rounded
                              : Icons.pause_circle_filled_rounded,
                          size: 16,
                          color: accent,
                        ),
                        const SizedBox(width: 5),
                      ],
                      Expanded(
                        child: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isCurrent ? accent : kTextPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (liked) ...[
                        Icon(Icons.favorite_rounded, size: 12, color: accent),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          '${track.artist} • ${track.album}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kTextSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (showDuration && track.durationMs > 0) ...[
              const SizedBox(width: 6),
              Text(
                formatDuration(track.duration),
                style: const TextStyle(color: kTextMuted, fontSize: 12),
              ),
            ],
            trailing ??
                IconButton(
                  icon: const Icon(Icons.more_vert_rounded, color: kTextSecondary),
                  onPressed: onMore ??
                      () => showTrackOptionsSheet(context, ref, track),
                ),
          ],
        ),
      ),
    );
  }
}
