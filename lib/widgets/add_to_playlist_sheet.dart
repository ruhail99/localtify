import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/theme.dart';
import '../core/models/track.dart';
import '../core/providers/core_providers.dart';
import '../core/providers/library_providers.dart';

Future<void> showAddToPlaylistSheet(
  BuildContext context,
  WidgetRef ref,
  LocalTrack track,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _AddToPlaylistSheet(track: track),
  );
}

class _AddToPlaylistSheet extends ConsumerWidget {
  final LocalTrack track;
  const _AddToPlaylistSheet({required this.track});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlistsAsync = ref.watch(playlistsProvider);
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Add to playlist',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            ListTile(
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.add_rounded, color: Colors.black),
              ),
              title: const Text('New playlist'),
              onTap: () async {
                final created = await showCreatePlaylistDialog(context, ref);
                if (created != null && context.mounted) {
                  await ref
                      .read(playlistsProvider.notifier)
                      .addTrack(created, track.filePath);
                  if (context.mounted) {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Added "${track.title}" to new playlist')),
                    );
                  }
                }
              },
            ),
            const Divider(),
            playlistsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
              error: (e, _) => Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Error: $e'),
              ),
              data: (playlists) {
                if (playlists.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No playlists yet. Tap "New playlist" above.',
                      style: TextStyle(color: kTextSecondary),
                    ),
                  );
                }
                return ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: playlists.length,
                    itemBuilder: (_, i) {
                      final pl = playlists[i];
                      final alreadyIn = pl.trackPaths.contains(track.filePath);
                      return ListTile(
                        leading: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: kSurfaceElevated,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.queue_music_rounded),
                        ),
                        title: Text(pl.name),
                        subtitle: Text(
                          '${pl.trackPaths.length} songs',
                          style: const TextStyle(color: kTextSecondary),
                        ),
                        trailing: alreadyIn
                            ? Icon(Icons.check_circle_rounded, color: accent)
                            : null,
                        onTap: () async {
                          await ref
                              .read(playlistsProvider.notifier)
                              .addTrack(pl.id, track.filePath);
                          if (context.mounted) {
                            Navigator.pop(context);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Added to ${pl.name}')),
                            );
                          }
                        },
                      );
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

Future<int?> showCreatePlaylistDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final nameCtrl = TextEditingController();
  final descCtrl = TextEditingController();
  final created = await showDialog<int>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('New Playlist'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: nameCtrl,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'Playlist name'),
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: descCtrl,
            decoration: const InputDecoration(hintText: 'Description (optional)'),
            textCapitalization: TextCapitalization.sentences,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            final name = nameCtrl.text.trim();
            if (name.isEmpty) return;
            final id = await ref
                .read(playlistsProvider.notifier)
                .create(name, description: descCtrl.text.trim());
            if (ctx.mounted) Navigator.pop(ctx, id);
          },
          child: const Text('Create'),
        ),
      ],
    ),
  );
  nameCtrl.dispose();
  descCtrl.dispose();
  return created;
}
