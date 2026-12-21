import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/models/track.dart';
import '../../core/providers/core_providers.dart';
import '../../core/providers/library_providers.dart';
import '../../widgets/artwork_image.dart';
import '../../widgets/track_tile.dart';
import '../library/collection_detail_screen.dart';
import '../library/playlist_detail_screen.dart';
import '../settings/settings_screen.dart';

class SearchScreen extends ConsumerStatefulWidget {
  final VoidCallback onOpenDiscover;

  const SearchScreen({super.key, required this.onOpenDiscover});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _firstArtwork(List<LocalTrack> tracks) {
    for (final t in tracks) {
      if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
        return t.artworkPath;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final tracks = ref.watch(libraryProvider).asData?.value ?? const [];
    final playlists = ref.watch(playlistsProvider).asData?.value ?? const [];
    final liked = ref.watch(likedTracksProvider);
    final neverPlayed = ref.watch(neverPlayedTracksProvider);
    final topArtists = ref.watch(topArtistsProvider);
    final albums = ref.watch(groupedAlbumsProvider);
    final folders = ref.watch(groupedFoldersProvider);
    final genres = ref.watch(groupedGenresProvider);
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));
    final handler = ref.read(audioHandlerProvider);
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    final q = _query.trim().toLowerCase();
    final matchedArtists = q.isEmpty
        ? const <MapEntry<String, List<LocalTrack>>>[]
        : topArtists
            .where((e) => e.key.toLowerCase().contains(q))
            .toList();
    final matchedTracks = q.isEmpty
        ? const <LocalTrack>[]
        : tracks
            .where(
              (t) =>
                  t.title.toLowerCase().contains(q) ||
                  t.artist.toLowerCase().contains(q) ||
                  t.album.toLowerCase().contains(q) ||
                  t.fileName.toLowerCase().contains(q) ||
                  (t.genre?.toLowerCase().contains(q) ?? false),
            )
            .toList();
    final matchedPlaylists = q.isEmpty
        ? const []
        : playlists.where((p) => p.name.toLowerCase().contains(q)).toList();

    return Scaffold(
      backgroundColor: kBackground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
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
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Search',
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Discover & download',
                        icon: const Icon(Icons.download_for_offline_outlined),
                        onPressed: widget.onOpenDiscover,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // Authentic Spotify solid white search bar
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: TextField(
                      controller: _controller,
                      onChanged: (v) => setState(() => _query = v),
                      style: const TextStyle(
                        color: Color(0xFF121212),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      cursorColor: const Color(0xFF121212),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.white,
                        hintText: 'What do you want to listen to?',
                        hintStyle: const TextStyle(
                          color: Color(0xFF535353),
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        prefixIcon: const Icon(
                          Icons.search_rounded,
                          color: Color(0xFF121212),
                          size: 26,
                        ),
                        suffixIcon: _query.isNotEmpty
                            ? IconButton(
                                icon: const Icon(
                                  Icons.clear_rounded,
                                  color: Color(0xFF121212),
                                ),
                                onPressed: () {
                                  _controller.clear();
                                  setState(() => _query = '');
                                },
                              )
                            : null,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: q.isEmpty
                  ? ListView(
                      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
                      children: [
                        // Vibrant 2-column Spotify-style category grid
                        GridView.count(
                          crossAxisCount: 2,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 1.72,
                          children: [
                            _BrowseTile(
                              title: 'Music',
                              color: const Color(0xFFDC148C),
                              artworkPath: _firstArtwork(tracks),
                              icon: Icons.music_note_rounded,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => CollectionDetailScreen(
                                    title: 'All Songs',
                                    subtitle: '${tracks.length} local tracks',
                                    tracks: tracks,
                                    heroColor: const Color(0xFFDC148C),
                                  ),
                                ),
                              ),
                            ),
                            _BrowseTile(
                              title: 'Artists',
                              color: const Color(0xFF006450),
                              artworkPath: topArtists.isNotEmpty
                                  ? _firstArtwork(topArtists.first.value)
                                  : null,
                              icon: Icons.person_rounded,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => _ArtistsDirectoryScreen(
                                    artists: topArtists,
                                  ),
                                ),
                              ),
                            ),
                            _BrowseTile(
                              title: 'Liked Songs',
                              color: const Color(0xFF450AF5),
                              artworkPath: _firstArtwork(liked),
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
                            _BrowseTile(
                              title: 'Albums',
                              color: const Color(0xFF8400E7),
                              artworkPath: albums.isNotEmpty
                                  ? _firstArtwork(albums.values.first)
                                  : null,
                              icon: Icons.album_rounded,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => _GroupDirectoryScreen(
                                    title: 'Albums',
                                    groups: albums,
                                    circular: false,
                                    fallbackIcon: Icons.album_rounded,
                                  ),
                                ),
                              ),
                            ),
                            _BrowseTile(
                              title: 'Rediscover',
                              color: const Color(0xFF1E3264),
                              artworkPath: _firstArtwork(neverPlayed),
                              icon: Icons.explore_rounded,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => CollectionDetailScreen(
                                    title: 'Unplayed Tracks',
                                    subtitle: '${neverPlayed.length} songs',
                                    tracks: neverPlayed,
                                    heroColor: const Color(0xFF1E3264),
                                  ),
                                ),
                              ),
                            ),
                            _BrowseTile(
                              title: 'Folders',
                              color: const Color(0xFF9C72CF),
                              artworkPath: folders.isNotEmpty
                                  ? _firstArtwork(folders.values.first)
                                  : null,
                              icon: Icons.folder_rounded,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => _GroupDirectoryScreen(
                                    title: 'Folders',
                                    groups: folders,
                                    circular: false,
                                    fallbackIcon: Icons.folder_rounded,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (topArtists.isNotEmpty) ...[
                          const SizedBox(height: 24),
                          const Text(
                            'Browse by artist',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 12),
                          GridView.count(
                            crossAxisCount: 2,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 1.72,
                            children: [
                              for (var i = 0;
                                  i < topArtists.length.clamp(0, 8);
                                  i++)
                                _BrowseTile(
                                  title: topArtists[i].key,
                                  color: HSLColor.fromAHSL(
                                    1,
                                    ((topArtists[i].key.hashCode.abs() +
                                                i * 47) %
                                            360)
                                        .toDouble(),
                                    0.58,
                                    0.32,
                                  ).toColor(),
                                  artworkPath:
                                      _firstArtwork(topArtists[i].value),
                                  icon: Icons.person_rounded,
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => CollectionDetailScreen(
                                        title: topArtists[i].key,
                                        subtitle:
                                            'Artist • ${topArtists[i].value.length} songs',
                                        tracks: topArtists[i].value,
                                        artworkPath: _firstArtwork(
                                            topArtists[i].value),
                                        circularArtwork: true,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (genres.length > 1) ...[
                          const SizedBox(height: 24),
                          const Text(
                            'Genres',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 12),
                          GridView.count(
                            crossAxisCount: 2,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 1.72,
                            children: [
                              for (final entry in genres.entries.take(6))
                                _BrowseTile(
                                  title: entry.key,
                                  color: HSLColor.fromAHSL(
                                    1,
                                    (entry.key.hashCode.abs() % 360).toDouble(),
                                    0.55,
                                    0.30,
                                  ).toColor(),
                                  artworkPath: _firstArtwork(entry.value),
                                  icon: Icons.album_rounded,
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => CollectionDetailScreen(
                                        title: entry.key,
                                        subtitle: '${entry.value.length} songs',
                                        tracks: entry.value,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    )
                  : (matchedTracks.isEmpty &&
                          matchedArtists.isEmpty &&
                          matchedPlaylists.isEmpty)
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.search_off_rounded,
                                  size: 48, color: kTextMuted),
                              const SizedBox(height: 10),
                              Text('No local matches for "$_query"'),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: widget.onOpenDiscover,
                                icon: const Icon(Icons.download_rounded),
                                label: const Text('Open Discover / yt-dlp'),
                              ),
                            ],
                          ),
                        )
                      : ListView(
                          children: [
                            if (matchedArtists.isNotEmpty) ...[
                              const _ResultHeader('Artists'),
                              for (final artist in matchedArtists)
                                ListTile(
                                  leading: ArtworkImage(
                                    filePath: _firstArtwork(artist.value),
                                    size: 48,
                                    borderRadius: 24,
                                    fallbackIcon: Icons.person_rounded,
                                    seed: artist.key,
                                  ),
                                  title: Text(
                                    artist.key,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                  ),
                                  subtitle: Text(
                                    'Artist • ${artist.value.length} ${artist.value.length == 1 ? 'song' : 'songs'}',
                                    style:
                                        const TextStyle(color: kTextSecondary),
                                  ),
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => CollectionDetailScreen(
                                        title: artist.key,
                                        subtitle:
                                            'Artist • ${artist.value.length} songs',
                                        tracks: artist.value,
                                        artworkPath:
                                            _firstArtwork(artist.value),
                                        circularArtwork: true,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                            if (matchedPlaylists.isNotEmpty) ...[
                              const _ResultHeader('Playlists'),
                              for (final pl in matchedPlaylists)
                                ListTile(
                                  leading: Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: kSurfaceElevated,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Icon(Icons.queue_music_rounded),
                                  ),
                                  title: Text(pl.name),
                                  subtitle: Text('${pl.trackPaths.length} songs'),
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => PlaylistDetailScreen(
                                        playlistId: pl.id,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                            if (matchedTracks.isNotEmpty) ...[
                              _ResultHeader('Songs (${matchedTracks.length})'),
                              for (var i = 0; i < matchedTracks.length; i++)
                                TrackTile(
                                  track: matchedTracks[i],
                                  showDuration: true,
                                  onTap: () => handler.playQueue(
                                    matchedTracks,
                                    initialIndex: i,
                                  ),
                                ),
                            ],
                            SizedBox(height: bottomPad),
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultHeader extends StatelessWidget {
  final String text;
  const _ResultHeader(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: kTextSecondary,
        ),
      ),
    );
  }
}

class _BrowseTile extends StatelessWidget {
  final String title;
  final Color color;
  final String? artworkPath;
  final IconData icon;
  final VoidCallback onTap;

  const _BrowseTile({
    required this.title,
    required this.color,
    this.artworkPath,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Positioned(
              right: -12,
              bottom: -6,
              child: Transform.rotate(
                angle: 0.42,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black38,
                        blurRadius: 8,
                        offset: Offset(-2, 2),
                      ),
                    ],
                  ),
                  child: artworkPath != null
                      ? ArtworkImage(
                          filePath: artworkPath,
                          size: 70,
                          borderRadius: 6,
                          fallbackIcon: icon,
                          seed: title,
                        )
                      : Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            color: Colors.white12,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Icon(icon, size: 36, color: Colors.white70),
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 62, 12),
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtistsDirectoryScreen extends StatelessWidget {
  final List<MapEntry<String, List<LocalTrack>>> artists;
  const _ArtistsDirectoryScreen({required this.artists});

  String? _firstArtwork(List<LocalTrack> tracks) {
    for (final t in tracks) {
      if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
        return t.artworkPath;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Artists (${artists.length})')),
      body: artists.isEmpty
          ? const Center(
              child: Text(
                'No artists found yet.',
                style: TextStyle(color: kTextSecondary),
              ),
            )
          : ListView.builder(
              itemCount: artists.length,
              itemBuilder: (_, i) {
                final entry = artists[i];
                final art = _firstArtwork(entry.value);
                return ListTile(
                  leading: ArtworkImage(
                    filePath: art,
                    size: 52,
                    borderRadius: 26,
                    fallbackIcon: Icons.person_rounded,
                    seed: entry.key,
                  ),
                  title: Text(
                    entry.key,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${entry.value.length} ${entry.value.length == 1 ? 'song' : 'songs'}',
                    style: const TextStyle(color: kTextSecondary),
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => CollectionDetailScreen(
                        title: entry.key,
                        subtitle: 'Artist • ${entry.value.length} songs',
                        tracks: entry.value,
                        artworkPath: art,
                        circularArtwork: true,
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _GroupDirectoryScreen extends StatelessWidget {
  final String title;
  final Map<String, List<LocalTrack>> groups;
  final bool circular;
  final IconData fallbackIcon;

  const _GroupDirectoryScreen({
    required this.title,
    required this.groups,
    required this.circular,
    required this.fallbackIcon,
  });

  @override
  Widget build(BuildContext context) {
    final entries = groups.entries.toList();
    return Scaffold(
      appBar: AppBar(title: Text('$title (${entries.length})')),
      body: entries.isEmpty
          ? Center(
              child: Text(
                'No ${title.toLowerCase()} found yet.',
                style: const TextStyle(color: kTextSecondary),
              ),
            )
          : ListView.builder(
              itemCount: entries.length,
              itemBuilder: (_, i) {
                final entry = entries[i];
                final art = entry.value
                    .where((t) => t.artworkPath != null)
                    .firstOrNull
                    ?.artworkPath;
                return ListTile(
                  leading: ArtworkImage(
                    filePath: art,
                    size: 52,
                    borderRadius: circular ? 26 : 6,
                    fallbackIcon: fallbackIcon,
                    seed: entry.key,
                  ),
                  title: Text(
                    entry.key,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${entry.value.length} songs',
                    style: const TextStyle(color: kTextSecondary),
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => CollectionDetailScreen(
                        title: entry.key,
                        subtitle: '${entry.value.length} songs',
                        tracks: entry.value,
                        artworkPath: art,
                        circularArtwork: circular,
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
