import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/models/app_settings.dart';
import '../../core/providers/core_providers.dart';
import '../../core/providers/library_providers.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/add_to_playlist_sheet.dart';
import '../../widgets/artwork_image.dart';
import '../../widgets/track_tile.dart';
import '../../widgets/zip_backup_dialogs.dart';
import '../settings/settings_screen.dart';
import 'cleanup_screen.dart';
import 'collection_detail_screen.dart';
import 'playlist_detail_screen.dart';

enum _LibraryFilter { songs, playlists, artists, albums, folders }

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  _LibraryFilter _filter = _LibraryFilter.songs;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final accent = settings.accent.color;
    final folderInfo = ref.watch(musicFolderInfoProvider).asData?.value;
    final sortedTracks = ref.watch(sortedTracksProvider);
    final playlists = ref.watch(playlistsProvider).asData?.value ?? const [];
    final liked = ref.watch(likedTracksProvider);
    final artists = ref.watch(groupedArtistsProvider);
    final albums = ref.watch(groupedAlbumsProvider);
    final folders = ref.watch(groupedFoldersProvider);
    final handler = ref.read(audioHandlerProvider);
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    return Scaffold(
      backgroundColor: kBackground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Spotify-style avatar + bold header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 6, 10),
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
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Your Library',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cleanup & duplicates',
                    icon: const Icon(Icons.cleaning_services_outlined, size: 22),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const CleanupScreen(),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Create playlist',
                    icon: const Icon(Icons.add_rounded, size: 26),
                    onPressed: () => showCreatePlaylistDialog(context, ref),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'import_audio') {
                        _importAudioFiles(context);
                      } else if (value == 'cleanup') {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const CleanupScreen(),
                          ),
                        );
                      } else if (value == 'export_zip') {
                        runExportZipFlow(context, ref);
                      } else if (value == 'import_zip') {
                        runImportZipFlow(context, ref);
                      } else if (value == 'import_m3u') {
                        _importM3uPlaylist(context);
                      } else if (value == 'settings') {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const SettingsScreen(),
                          ),
                        );
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'import_audio',
                        child: ListTile(
                          leading: Icon(Icons.note_add_outlined),
                          title: Text('Import audio files'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        value: 'cleanup',
                        child: ListTile(
                          leading: Icon(Icons.cleaning_services_outlined),
                          title: Text('Cleanup & duplicates'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        value: 'export_zip',
                        child: ListTile(
                          leading: Icon(Icons.archive_outlined),
                          title: Text('Export all music to ZIP'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        value: 'import_zip',
                        child: ListTile(
                          leading: Icon(Icons.unarchive_outlined),
                          title: Text('Import music from ZIP'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        value: 'import_m3u',
                        child: ListTile(
                          leading: Icon(Icons.playlist_play_rounded),
                          title: Text('Import .m3u8 playlist'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        value: 'settings',
                        child: ListTile(
                          leading: Icon(Icons.settings_outlined),
                          title: Text('Settings & stats'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            // Spotify-style rounded filter pills
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final f in _LibraryFilter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Material(
                        color: _filter == f ? accent : kSurfaceElevated,
                        borderRadius: BorderRadius.circular(18),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => setState(() => _filter = f),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 7,
                            ),
                            child: Center(
                              child: Text(
                                _labelFor(f),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: _filter == f
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _filter == f
                                      ? Colors.black
                                      : kTextPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // Sort + folder path banner
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${folderInfo?.relativePath ?? 'Music/Localtify/'} • ${sortedTracks.length} songs',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kTextMuted, fontSize: 12),
                  ),
                ),
                PopupMenuButton<LibrarySortOrder>(
                  initialValue: settings.sortOrder,
                  tooltip: 'Sort songs',
                  icon: const Icon(Icons.sort_rounded, size: 20),
                  onSelected: ref.read(settingsProvider.notifier).setSortOrder,
                  itemBuilder: (_) => [
                    for (final s in LibrarySortOrder.values)
                      PopupMenuItem(value: s, child: Text(s.label)),
                  ],
                ),
                IconButton(
                  tooltip: 'Toggle grid/list',
                  icon: Icon(
                    settings.libraryGridView
                        ? Icons.view_list_rounded
                        : Icons.grid_view_rounded,
                    size: 20,
                  ),
                  onPressed: ref.read(settingsProvider.notifier).toggleGridView,
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: switch (_filter) {
              _LibraryFilter.songs => sortedTracks.isEmpty
                  ? const Center(
                      child: Text(
                        'No songs yet in Music/Localtify/',
                        style: TextStyle(color: kTextSecondary),
                      ),
                    )
                  : settings.libraryGridView
                      ? GridView.builder(
                          padding: EdgeInsets.fromLTRB(16, 16, 16, bottomPad),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 14,
                            childAspectRatio: 0.78,
                          ),
                          itemCount: sortedTracks.length,
                          itemBuilder: (_, i) {
                            final t = sortedTracks[i];
                            return InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => handler.playQueue(
                                sortedTracks,
                                initialIndex: i,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: ArtworkImage(
                                      filePath: t.artworkPath,
                                      size: 200,
                                      borderRadius: 8,
                                      seed: t.album + t.artist,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    t.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    t.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: kTextSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        )
                      : ListView.builder(
                          padding: EdgeInsets.only(bottom: bottomPad),
                          itemCount: sortedTracks.length,
                          itemBuilder: (_, i) => TrackTile(
                            track: sortedTracks[i],
                            showDuration: true,
                            onTap: () => handler.playQueue(
                              sortedTracks,
                              initialIndex: i,
                            ),
                          ),
                        ),
              _LibraryFilter.playlists => ListView(
                  padding: EdgeInsets.only(bottom: bottomPad),
                  children: [
                    ListTile(
                      leading: Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF5D3FD3), Color(0xFF9B6DFF)],
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(Icons.favorite_rounded, color: Colors.white),
                      ),
                      title: const Text(
                        'Liked Songs',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text('Smart playlist • ${liked.length} songs'),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => CollectionDetailScreen(
                            title: 'Liked Songs',
                            subtitle: '${liked.length} songs',
                            tracks: liked,
                          ),
                        ),
                      ),
                    ),
                    for (final pl in playlists)
                      ListTile(
                        leading: Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            color: kSurfaceElevated,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Icon(Icons.queue_music_rounded),
                        ),
                        title: Text(
                          pl.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text('${pl.trackPaths.length} songs'),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => PlaylistDetailScreen(playlistId: pl.id),
                          ),
                        ),
                      ),
                  ],
                ),
              _LibraryFilter.artists => _buildGroupList(
                  context,
                  artists,
                  Icons.person_rounded,
                  'artist',
                ),
              _LibraryFilter.albums => _buildGroupList(
                  context,
                  albums,
                  Icons.album_rounded,
                  'album',
                ),
              _LibraryFilter.folders => _buildGroupList(
                  context,
                  folders,
                  Icons.folder_rounded,
                  'folder',
                ),
            },
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildGroupList(
    BuildContext context,
    Map<String, List<dynamic>> map,
    IconData icon,
    String kind,
  ) {
    final entries = map.entries.toList();
    if (entries.isEmpty) {
      return Center(
        child: Text(
          'No ${kind}s found yet.',
          style: const TextStyle(color: kTextSecondary),
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
      itemCount: entries.length,
      itemBuilder: (_, i) {
        final e = entries[i];
        final tracks = e.value.cast();
        return ListTile(
          leading: ArtworkImage(
            filePath: tracks.first.artworkPath,
            size: 50,
            borderRadius: kind == 'artist' ? 25 : 6,
            fallbackIcon: icon,
            seed: e.key,
          ),
          title: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${tracks.length} songs'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => CollectionDetailScreen(
                title: e.key,
                subtitle: '${tracks.length} songs',
                tracks: List.from(tracks),
              ),
            ),
          ),
        );
      },
    );
  }

  String _labelFor(_LibraryFilter f) => switch (f) {
        _LibraryFilter.songs => 'Songs',
        _LibraryFilter.playlists => 'Playlists',
        _LibraryFilter.artists => 'Artists',
        _LibraryFilter.albums => 'Albums',
        _LibraryFilter.folders => 'Folders',
      };

  Future<void> _importAudioFiles(BuildContext context) async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Import MP3 / Audio Files into Music/Localtify/',
      type: FileType.audio,
    );
    if (picked.isEmpty) return;
    final mediaStore = ref.read(mediaStoreServiceProvider);
    var count = 0;
    for (final f in picked) {
      final path = f.path;
      if (path == null || path.isEmpty) continue;
      await mediaStore.saveAudioFile(
        sourcePath: path,
        fileName: sanitizeFileName(f.name),
      );
      count++;
    }
    await ref.read(libraryProvider.notifier).rescan();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Copied $count audio files into Music/Localtify/')),
      );
    }
  }

  Future<void> _importM3uPlaylist(BuildContext context) async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Pick .m3u or .m3u8 playlist',
      type: FileType.custom,
      allowedExtensions: const ['m3u', 'm3u8'],
    );
    final path = picked?.path;
    if (path == null) return;
    final content = await File(path).readAsString();
    final allTracks = ref.read(libraryProvider).asData?.value ?? const [];
    final resolved = ref.read(m3uServiceProvider).parseM3uPaths(
          content,
          allTracks,
          playlistFileDir: File(path).parent.path,
        );
    final name = picked!.name.replaceAll(RegExp(r'\.m3u8?$', caseSensitive: false), '');
    final pid = await ref.read(playlistsProvider.notifier).create(name);
    await ref.read(playlistsProvider.notifier).replaceTracks(pid, resolved);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported playlist "$name" (${resolved.length} songs)')),
      );
    }
  }
}
