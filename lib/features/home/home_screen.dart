import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/models/track.dart';
import '../../core/providers/core_providers.dart';
import '../../core/providers/library_providers.dart';
import '../../widgets/artwork_image.dart';
import '../../widgets/track_tile.dart';
import '../../widgets/zip_backup_dialogs.dart';
import '../library/collection_detail_screen.dart';
import '../library/playlist_detail_screen.dart';
import '../settings/settings_screen.dart';

enum _HomeFilter { all, songs, artists, playlists }

const _kMixColors = <Color>[
  Color(0xFFD2F556),
  Color(0xFF7FD1AE),
  Color(0xFF8CB4FF),
  Color(0xFFD5A6FF),
  Color(0xFFFFB454),
  Color(0xFFFF7A85),
];

class HomeScreen extends ConsumerStatefulWidget {
  final ValueChanged<int> onSwitchTab;

  const HomeScreen({super.key, required this.onSwitchTab});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  _HomeFilter _filter = _HomeFilter.all;

  @override
  Widget build(BuildContext context) {
    final hasPerm = ref.watch(audioPermissionProvider);
    final tracksAsync = ref.watch(libraryProvider);
    final liked = ref.watch(likedTracksProvider);
    final recent = ref.watch(recentlyPlayedTracksProvider);
    final mostPlayed = ref.watch(mostPlayedTracksProvider);
    final topArtists = ref.watch(topArtistsProvider);
    final allArtists = ref.watch(groupedArtistsProvider);
    final playlists = ref.watch(playlistsProvider).asData?.value ?? const [];
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));
    final handler = ref.read(audioHandlerProvider);
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    return Scaffold(
      backgroundColor: kBackground,
      body: SafeArea(
        bottom: false,
        child: !hasPerm
            ? _PermissionBanner(
                onGrant: () async {
                  final ok = await ref
                      .read(audioPermissionProvider.notifier)
                      .requestPermission();
                  if (ok) {
                    ref.invalidate(libraryProvider);
                  }
                },
              )
            : RefreshIndicator(
                color: accent,
                onRefresh: () => ref.read(libraryProvider.notifier).rescan(),
                child: tracksAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => ListView(
                    children: [
                      const SizedBox(height: 120),
                      Center(child: Text('Error scanning folder: $e')),
                    ],
                  ),
                  data: (tracks) {
                    final recentlyAdded = List<LocalTrack>.from(tracks)
                      ..sort((a, b) => b.dateAddedMs.compareTo(a.dateAddedMs));
                    final mix = List<LocalTrack>.from(tracks)
                      ..shuffle(Random(DateTime.now().day + tracks.length));

                    return CustomScrollView(
                      slivers: [
                        // Spotify-style avatar + pill filter bar
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                            child: Row(
                              children: [
                                GestureDetector(
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => const SettingsScreen(),
                                    ),
                                  ),
                                  child: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: accent,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.graphic_eq_rounded,
                                      color: Colors.black,
                                      size: 20,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: SizedBox(
                                    height: 34,
                                    child: ListView(
                                      scrollDirection: Axis.horizontal,
                                      children: [
                                        for (final f in _HomeFilter.values)
                                          Padding(
                                            padding: const EdgeInsets.only(right: 8),
                                            child: _FilterPill(
                                              label: switch (f) {
                                                _HomeFilter.all => 'All',
                                                _HomeFilter.songs => 'Songs',
                                                _HomeFilter.artists => 'Artists',
                                                _HomeFilter.playlists =>
                                                  'Playlists',
                                              },
                                              selected: _filter == f,
                                              accent: accent,
                                              onTap: () =>
                                                  setState(() => _filter = f),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Settings',
                                  icon: const Icon(
                                    Icons.settings_outlined,
                                    size: 22,
                                  ),
                                  onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => const SettingsScreen(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (tracks.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: _EmptyLibraryState(
                              onOpenDiscover: () => widget.onSwitchTab(2),
                              onImportZip: () => runImportZipFlow(context, ref),
                              onRescan: () =>
                                  ref.read(libraryProvider.notifier).rescan(),
                            ),
                          )
                        else if (_filter == _HomeFilter.songs) ...[
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                            sliver: SliverToBoxAdapter(
                              child: Row(
                                children: [
                                  Text(
                                    'All Songs (${tracks.length})',
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.4,
                                    ),
                                  ),
                                  const Spacer(),
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: accent,
                                      foregroundColor: Colors.black,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 8,
                                      ),
                                    ),
                                    onPressed: () => handler.playQueue(
                                      recentlyAdded,
                                      shuffle: true,
                                    ),
                                    icon: const Icon(Icons.shuffle_rounded,
                                        size: 18),
                                    label: const Text('Shuffle'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (context, index) => TrackTile(
                                track: recentlyAdded[index],
                                showDuration: true,
                                onTap: () => handler.playQueue(
                                  recentlyAdded,
                                  initialIndex: index,
                                ),
                              ),
                              childCount: recentlyAdded.length,
                            ),
                          ),
                          SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
                        ] else if (_filter == _HomeFilter.artists) ...[
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                              child: Text(
                                'Artists (${allArtists.length})',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                ),
                              ),
                            ),
                          ),
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            sliver: SliverGrid(
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                mainAxisSpacing: 16,
                                crossAxisSpacing: 12,
                                childAspectRatio: 0.78,
                              ),
                              delegate: SliverChildBuilderDelegate(
                                (context, index) {
                                  final entry = topArtists[index];
                                  return _ArtistCircleCard(
                                    name: entry.key,
                                    artworkPath: _firstArtwork(entry.value),
                                    subtitle:
                                        '${entry.value.length} ${entry.value.length == 1 ? 'song' : 'songs'}',
                                    size: 92,
                                    onTap: () => _openArtist(
                                      context,
                                      entry.key,
                                      entry.value,
                                    ),
                                  );
                                },
                                childCount: topArtists.length,
                              ),
                            ),
                          ),
                          SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
                        ] else if (_filter == _HomeFilter.playlists) ...[
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                              child: Text(
                                'Playlists & Mixes',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                ),
                              ),
                            ),
                          ),
                          SliverList(
                            delegate: SliverChildListDelegate([
                              _PlaylistRow(
                                title: 'Liked Songs',
                                subtitle: 'Smart playlist • ${liked.length} songs',
                                gradient: const [
                                  Color(0xFF450AF5),
                                  Color(0xFF9EC5F8),
                                ],
                                icon: Icons.favorite_rounded,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) => CollectionDetailScreen(
                                      title: 'Liked Songs',
                                      subtitle: '${liked.length} songs',
                                      tracks: liked,
                                      heroColor: const Color(0xFF450AF5),
                                    ),
                                  ),
                                ),
                              ),
                              _PlaylistRow(
                                title: 'On Repeat',
                                subtitle:
                                    'Most played • ${mostPlayed.length} songs',
                                gradient: const [
                                  Color(0xFFD1495B),
                                  Color(0xFFEDAE49),
                                ],
                                icon: Icons.local_fire_department_rounded,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) => CollectionDetailScreen(
                                      title: 'On Repeat',
                                      subtitle: 'Most played tracks',
                                      tracks: mostPlayed,
                                      heroColor: const Color(0xFFD1495B),
                                    ),
                                  ),
                                ),
                              ),
                              _PlaylistRow(
                                title: 'Recently Added',
                                subtitle: '${recentlyAdded.length} songs',
                                gradient: const [
                                  Color(0xFF1F7A8C),
                                  Color(0xFF52B788),
                                ],
                                icon: Icons.schedule_rounded,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) => CollectionDetailScreen(
                                      title: 'Recently Added',
                                      subtitle: '${recentlyAdded.length} songs',
                                      tracks: recentlyAdded.take(50).toList(),
                                      heroColor: const Color(0xFF1F7A8C),
                                    ),
                                  ),
                                ),
                              ),
                              for (final pl in playlists)
                                ListTile(
                                  leading: Container(
                                    width: 52,
                                    height: 52,
                                    decoration: BoxDecoration(
                                      color: kSurfaceElevated,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Icon(Icons.queue_music_rounded),
                                  ),
                                  title: Text(
                                    pl.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                  ),
                                  subtitle:
                                      Text('${pl.trackPaths.length} songs'),
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => PlaylistDetailScreen(
                                        playlistId: pl.id,
                                      ),
                                    ),
                                  ),
                                ),
                            ]),
                          ),
                          SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
                        ] else ...[
                          // Spotify-style 2-column quick-access grid (artists + Liked Songs)
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            sliver: SliverGrid.count(
                              crossAxisCount: 2,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                              childAspectRatio: 3.15,
                              children: _buildQuickGridCards(
                                context: context,
                                liked: liked,
                                topArtists: topArtists,
                                recentlyAdded: recentlyAdded,
                                mostPlayed: mostPlayed,
                                allTracks: tracks,
                                accent: accent,
                              ),
                            ),
                          ),
                          // Spotify-style "Your top mixes" (artist mixes with bold color banner)
                          if (topArtists.isNotEmpty) ...[
                            const _SectionHeader('Your top mixes'),
                            SliverToBoxAdapter(
                              child: SizedBox(
                                height: 204,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16),
                                  itemCount: topArtists.length.clamp(0, 10),
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 12),
                                  itemBuilder: (_, i) {
                                    final entry = topArtists[i];
                                    final barColor =
                                        _kMixColors[i % _kMixColors.length];
                                    final sampleTitles = entry.value
                                        .take(2)
                                        .map((t) => t.title)
                                        .join(', ');
                                    return _ArtistMixCard(
                                      artistName: entry.key,
                                      artworkPath: _firstArtwork(entry.value),
                                      barColor: barColor,
                                      subtitle: sampleTitles.isNotEmpty
                                          ? sampleTitles
                                          : '${entry.value.length} songs',
                                      accent: accent,
                                      onTap: () => _openArtist(
                                        context,
                                        entry.key,
                                        entry.value,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ],
                          // Circular artists shelf
                          if (topArtists.length > 1) ...[
                            _SectionHeader(
                              'Your artists',
                              trailingLabel: 'See all',
                              onTrailingTap: () =>
                                  setState(() => _filter = _HomeFilter.artists),
                            ),
                            SliverToBoxAdapter(
                              child: SizedBox(
                                height: 158,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16),
                                  itemCount: topArtists.length.clamp(0, 12),
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 14),
                                  itemBuilder: (_, i) {
                                    final entry = topArtists[i];
                                    return _ArtistCircleCard(
                                      name: entry.key,
                                      artworkPath: _firstArtwork(entry.value),
                                      size: 112,
                                      onTap: () => _openArtist(
                                        context,
                                        entry.key,
                                        entry.value,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ],
                          if (recent.isNotEmpty) ...[
                            const _SectionHeader('Recently played'),
                            SliverToBoxAdapter(
                              child: _HorizontalTrackShelf(
                                tracks: recent,
                                onTapTrack: (idx) =>
                                    handler.playQueue(recent, initialIndex: idx),
                              ),
                            ),
                          ],
                          const _SectionHeader('Recently added'),
                          SliverToBoxAdapter(
                            child: _HorizontalTrackShelf(
                              tracks: recentlyAdded.take(15).toList(),
                              onTapTrack: (idx) => handler.playQueue(
                                recentlyAdded,
                                initialIndex: idx,
                              ),
                            ),
                          ),
                          const _SectionHeader('Recommended for today'),
                          SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (context, index) => TrackTile(
                                track: mix[index],
                                showDuration: true,
                                onTap: () => handler.playQueue(
                                  mix,
                                  initialIndex: index,
                                ),
                              ),
                              childCount: mix.length.clamp(0, 12),
                            ),
                          ),
                          SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
                        ],
                      ],
                    );
                  },
                ),
              ),
      ),
    );
  }

  List<Widget> _buildQuickGridCards({
    required BuildContext context,
    required List<LocalTrack> liked,
    required List<MapEntry<String, List<LocalTrack>>> topArtists,
    required List<LocalTrack> recentlyAdded,
    required List<LocalTrack> mostPlayed,
    required List<LocalTrack> allTracks,
    required Color accent,
  }) {
    final handler = ref.read(audioHandlerProvider);
    final cards = <Widget>[
      _QuickCard(
        title: 'Liked Songs',
        icon: Icons.favorite_rounded,
        gradient: const [Color(0xFF450AF5), Color(0xFF9EC5F8)],
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => CollectionDetailScreen(
              title: 'Liked Songs',
              subtitle: '${liked.length} songs',
              tracks: liked,
              heroColor: const Color(0xFF450AF5),
            ),
          ),
        ),
      ),
    ];

    for (final artist in topArtists.take(5)) {
      cards.add(
        _QuickCard(
          title: artist.key,
          artworkPath: _firstArtwork(artist.value),
          icon: Icons.person_rounded,
          color: kSurfaceHighlight,
          onTap: () => _openArtist(context, artist.key, artist.value),
        ),
      );
    }

    if (cards.length < 8) {
      cards.add(
        _QuickCard(
          title: 'On Repeat',
          icon: Icons.local_fire_department_rounded,
          gradient: const [Color(0xFFD1495B), Color(0xFFEDAE49)],
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => CollectionDetailScreen(
                title: 'On Repeat',
                subtitle: 'Most played tracks',
                tracks: mostPlayed,
                heroColor: const Color(0xFFD1495B),
              ),
            ),
          ),
        ),
      );
    }
    if (cards.length < 8) {
      cards.add(
        _QuickCard(
          title: 'Shuffle All',
          icon: Icons.shuffle_rounded,
          color: accent,
          iconColor: Colors.black,
          onTap: () => handler.playQueue(allTracks, shuffle: true),
        ),
      );
    }
    if (cards.length < 8) {
      cards.add(
        _QuickCard(
          title: 'Recently Added',
          artworkPath: _firstArtwork(recentlyAdded),
          icon: Icons.schedule_rounded,
          color: const Color(0xFF1F7A8C),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => CollectionDetailScreen(
                title: 'Recently Added',
                subtitle: '${recentlyAdded.length} songs',
                tracks: recentlyAdded.take(50).toList(),
                heroColor: const Color(0xFF1F7A8C),
              ),
            ),
          ),
        ),
      );
    }
    if (cards.length < 8) {
      cards.add(
        _QuickCard(
          title: 'Discover',
          icon: Icons.download_rounded,
          color: const Color(0xFF2B59C3),
          onTap: () => widget.onSwitchTab(2),
        ),
      );
    }

    return cards.take(8).toList();
  }

  void _openArtist(
    BuildContext context,
    String artistName,
    List<LocalTrack> tracks,
  ) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CollectionDetailScreen(
          title: artistName,
          subtitle:
              'Artist • ${tracks.length} ${tracks.length == 1 ? 'song' : 'songs'}',
          tracks: tracks,
          artworkPath: _firstArtwork(tracks),
          circularArtwork: true,
        ),
      ),
    );
  }

  String? _firstArtwork(List<LocalTrack> tracks) {
    for (final t in tracks) {
      if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
        return t.artworkPath;
      }
    }
    return null;
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? accent : kSurfaceElevated,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? Colors.black : kTextPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PermissionBanner extends StatelessWidget {
  final VoidCallback onGrant;
  const _PermissionBanner({required this.onGrant});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.folder_open_rounded,
                size: 68, color: kTextSecondary),
            const SizedBox(height: 16),
            const Text(
              'Allow Audio Access',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Text(
              'Localtify plays MP3 and audio files directly from your plain Android folder:\nMusic/Localtify/',
              textAlign: TextAlign.center,
              style: TextStyle(color: kTextSecondary, height: 1.45),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: onGrant,
              icon: const Icon(Icons.lock_open_rounded),
              label: const Text('Grant permission'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyLibraryState extends StatelessWidget {
  final VoidCallback onOpenDiscover;
  final VoidCallback onImportZip;
  final VoidCallback onRescan;

  const _EmptyLibraryState({
    required this.onOpenDiscover,
    required this.onImportZip,
    required this.onRescan,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.library_music_outlined, size: 64, color: kTextMuted),
          const SizedBox(height: 14),
          const Text(
            'Your Music/Localtify/ folder is empty',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const Text(
            'Drop MP3 files into Music/Localtify/ using any Android file explorer, import a backup ZIP, or download from Discover.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kTextSecondary, height: 1.4),
          ),
          const SizedBox(height: 22),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: onOpenDiscover,
                icon: const Icon(Icons.download_rounded),
                label: const Text('Discover / Import URL'),
              ),
              OutlinedButton.icon(
                onPressed: onImportZip,
                icon: const Icon(Icons.unarchive_outlined),
                label: const Text('Import ZIP'),
              ),
              TextButton.icon(
                onPressed: onRescan,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Rescan'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickCard extends StatelessWidget {
  final String title;
  final String? artworkPath;
  final IconData icon;
  final Color? color;
  final List<Color>? gradient;
  final Color iconColor;
  final VoidCallback onTap;

  const _QuickCard({
    required this.title,
    this.artworkPath,
    required this.icon,
    this.color,
    this.gradient,
    this.iconColor = Colors.white,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kSurfaceElevated,
      borderRadius: BorderRadius.circular(5),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Row(
          children: [
            SizedBox(
              width: 54,
              height: double.infinity,
              child: artworkPath != null
                  ? ArtworkImage(
                      filePath: artworkPath,
                      size: 54,
                      borderRadius: 0,
                      fallbackIcon: icon,
                      seed: title,
                    )
                  : Container(
                      decoration: BoxDecoration(
                        color: gradient == null ? color : null,
                        gradient: gradient != null
                            ? LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: gradient!,
                              )
                            : null,
                      ),
                      child: Icon(icon, color: iconColor, size: 22),
                    ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}

class _PlaylistRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Color> gradient;
  final IconData icon;
  final VoidCallback onTap;

  const _PlaylistRow({
    required this.title,
    required this.subtitle,
    required this.gradient,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradient,
          ),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(icon, color: Colors.white),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle, style: const TextStyle(color: kTextSecondary)),
      onTap: onTap,
    );
  }
}

class _ArtistMixCard extends StatelessWidget {
  final String artistName;
  final String? artworkPath;
  final Color barColor;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  const _ArtistMixCard({
    required this.artistName,
    required this.artworkPath,
    required this.barColor,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: SizedBox(
        width: 148,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: 148,
                height: 148,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ArtworkImage(
                      filePath: artworkPath,
                      size: 148,
                      borderRadius: 0,
                      fallbackIcon: Icons.person_rounded,
                      seed: artistName,
                    ),
                    // Subtle bottom vignette
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0.55, 1.0],
                          colors: [Colors.transparent, Color(0x88000000)],
                        ),
                      ),
                    ),
                    // Small Localtify corner badge
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: const BoxDecoration(
                          color: Color(0x99000000),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.graphic_eq_rounded,
                          size: 13,
                          color: accent,
                        ),
                      ),
                    ),
                    // Bold Spotify-style colored mix title bar
                    Positioned(
                      left: 0,
                      right: 12,
                      bottom: 12,
                      child: Row(
                        children: [
                          Container(width: 4, height: 26, color: barColor),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              color: barColor,
                              child: Text(
                                '$artistName Mix',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.black,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                color: kTextSecondary,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtistCircleCard extends StatelessWidget {
  final String name;
  final String? artworkPath;
  final String? subtitle;
  final double size;
  final VoidCallback onTap;

  const _ArtistCircleCard({
    required this.name,
    required this.artworkPath,
    this.subtitle,
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: SizedBox(
        width: size,
        child: Column(
          children: [
            ArtworkImage(
              filePath: artworkPath,
              size: size,
              borderRadius: size / 2,
              fallbackIcon: Icons.person_rounded,
              seed: name,
            ),
            const SizedBox(height: 8),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: kTextSecondary),
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String? trailingLabel;
  final VoidCallback? onTrailingTap;

  const _SectionHeader(
    this.title, {
    this.trailingLabel,
    this.onTrailingTap,
  });

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            if (trailingLabel != null && onTrailingTap != null)
              GestureDetector(
                onTap: onTrailingTap,
                child: Text(
                  trailingLabel!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: kTextSecondary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HorizontalTrackShelf extends StatelessWidget {
  final List<LocalTrack> tracks;
  final ValueChanged<int> onTapTrack;

  const _HorizontalTrackShelf({
    required this.tracks,
    required this.onTapTrack,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 196,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: tracks.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, index) {
          final track = tracks[index];
          return InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => onTapTrack(index),
            child: SizedBox(
              width: 140,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ArtworkImage(
                    filePath: track.artworkPath,
                    size: 140,
                    borderRadius: 6,
                    seed: track.album + track.artist,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: kTextSecondary),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
