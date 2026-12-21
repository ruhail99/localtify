import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/models/track.dart';
import '../../core/providers/core_providers.dart';
import '../../core/providers/library_providers.dart';
import '../../widgets/artwork_image.dart';

class PlaylistDetailScreen extends ConsumerWidget {
  final int playlistId;

  const PlaylistDetailScreen({super.key, required this.playlistId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider).asData?.value ?? const [];
    final playlist = playlists.where((p) => p.id == playlistId).firstOrNull;
    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Playlist not found')),
      );
    }

    final allTracks = ref.watch(libraryProvider).asData?.value ?? const [];
    final byPath = {for (final t in allTracks) t.filePath: t};
    final tracks = playlist.trackPaths
        .map((p) => byPath[p])
        .whereType<LocalTrack>()
        .toList();
    final handler = ref.read(audioHandlerProvider);
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));

    return Scaffold(
      appBar: AppBar(
        title: Text(playlist.name),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) async {
              if (value == 'export_m3u') {
                final folder = await ref.read(musicFolderInfoProvider.future);
                final saved = await ref.read(m3uServiceProvider).exportPlaylist(
                      playlist,
                      allTracks,
                      folder.musicFolderPath,
                    );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Exported .m3u8 to $saved')),
                  );
                }
              } else if (value == 'rename') {
                final ctrl = TextEditingController(text: playlist.name);
                final next = await showDialog<String>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Rename Playlist'),
                    content: TextField(controller: ctrl, autofocus: true),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                );
                ctrl.dispose();
                if (next != null && next.isNotEmpty) {
                  await ref
                      .read(playlistsProvider.notifier)
                      .rename(playlist.id, next);
                }
              } else if (value == 'delete') {
                await ref.read(playlistsProvider.notifier).delete(playlist.id);
                if (context.mounted) Navigator.pop(context);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'export_m3u', child: Text('Export as .m3u8')),
              PopupMenuItem(value: 'rename', child: Text('Rename playlist')),
              PopupMenuItem(
                value: 'delete',
                child: Text(
                  'Delete playlist',
                  style: TextStyle(color: Colors.redAccent),
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${tracks.length} songs${playlist.description.isNotEmpty ? ' • ${playlist.description}' : ''}',
                    style: const TextStyle(color: kTextSecondary),
                  ),
                ),
                IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: accent),
                  onPressed: tracks.isEmpty
                      ? null
                      : () => handler.playQueue(tracks, shuffle: false),
                  icon: const Icon(Icons.play_arrow_rounded, color: Colors.black),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  onPressed: tracks.isEmpty
                      ? null
                      : () => handler.playQueue(tracks, shuffle: true),
                  icon: const Icon(Icons.shuffle_rounded),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: tracks.isEmpty
                ? const Center(
                    child: Text(
                      'No songs in this playlist yet.\nTap the ⋮ menu on any song to add it.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kTextSecondary),
                    ),
                  )
                : ReorderableListView.builder(
                    itemCount: tracks.length,
                    onReorderItem: (oldIdx, newIdx) async {
                      final next = List<String>.from(
                        tracks.map((t) => t.filePath),
                      );
                      final target = newIdx.clamp(0, next.length - 1);
                      final item = next.removeAt(oldIdx);
                      next.insert(target, item);
                      await ref
                          .read(playlistsProvider.notifier)
                          .replaceTracks(playlist.id, next);
                    },
                    itemBuilder: (_, index) {
                      final t = tracks[index];
                      return ListTile(
                        key: ValueKey('${t.id}_$index'),
                        onTap: () =>
                            handler.playQueue(tracks, initialIndex: index),
                        leading: ArtworkImage(
                          filePath: t.artworkPath,
                          size: 46,
                          seed: t.album + t.artist,
                        ),
                        title: Text(
                          t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          t.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: kTextSecondary),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline_rounded),
                              onPressed: () async {
                                final next = List<String>.from(
                                  tracks.map((x) => x.filePath),
                                )..removeAt(index);
                                await ref
                                    .read(playlistsProvider.notifier)
                                    .replaceTracks(playlist.id, next);
                              },
                            ),
                            const Icon(Icons.drag_handle_rounded, color: kTextMuted),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
