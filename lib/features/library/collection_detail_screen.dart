import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/models/track.dart';
import '../../core/providers/core_providers.dart';
import '../../widgets/artwork_image.dart';
import '../../widgets/track_tile.dart';

class CollectionDetailScreen extends ConsumerWidget {
  final String title;
  final String subtitle;
  final List<LocalTrack> tracks;
  final String? artworkPath;
  final bool circularArtwork;
  final Color? heroColor;

  const CollectionDetailScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.tracks,
    this.artworkPath,
    this.circularArtwork = false,
    this.heroColor,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.read(audioHandlerProvider);
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));
    final tint = heroColor ??
        HSLColor.fromAHSL(
          1,
          (title.hashCode.abs() % 360).toDouble(),
          0.42,
          0.26,
        ).toColor();
    final art = artworkPath ??
        tracks.where((t) => t.artworkPath != null).firstOrNull?.artworkPath;

    return Scaffold(
      backgroundColor: kBackground,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 248,
            pinned: true,
            backgroundColor: Color.lerp(tint, Colors.black, 0.35),
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      tint,
                      Color.lerp(tint, kBackground, 0.72)!,
                      kBackground,
                    ],
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 44, 20, 12),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                    circularArtwork ? 56 : 8),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Colors.black54,
                                    blurRadius: 20,
                                    offset: Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: ArtworkImage(
                                filePath: art,
                                size: 108,
                                borderRadius: circularArtwork ? 54 : 8,
                                fallbackIcon: circularArtwork
                                    ? Icons.person_rounded
                                    : Icons.music_note_rounded,
                                seed: title,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.5,
                                      height: 1.1,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    subtitle,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Row(
                children: [
                  Text(
                    '${tracks.length} ${tracks.length == 1 ? 'track' : 'tracks'}',
                    style: const TextStyle(
                      color: kTextSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Shuffle play',
                    icon: const Icon(
                      Icons.shuffle_rounded,
                      color: kTextSecondary,
                      size: 26,
                    ),
                    onPressed: tracks.isEmpty
                        ? null
                        : () => handler.playQueue(tracks, shuffle: true),
                  ),
                  const SizedBox(width: 6),
                  Material(
                    color: tracks.isEmpty ? kSurfaceHighlight : accent,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap:
                          tracks.isEmpty ? null : () => handler.playQueue(tracks),
                      child: const SizedBox(
                        width: 50,
                        height: 50,
                        child: Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.black,
                          size: 30,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (tracks.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Text(
                  'No tracks here yet.',
                  style: TextStyle(color: kTextSecondary),
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, i) => TrackTile(
                  track: tracks[i],
                  indexNumber: i + 1,
                  showDuration: true,
                  onTap: () => handler.playQueue(tracks, initialIndex: i),
                ),
                childCount: tracks.length,
              ),
            ),
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 28),
          ),
        ],
      ),
    );
  }
}
