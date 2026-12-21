import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/theme.dart';
import '../../core/models/track.dart';
import '../../core/providers/core_providers.dart';
import '../../core/providers/library_providers.dart';
import '../../core/providers/player_providers.dart';
import '../../core/services/cover_art_service.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/add_to_playlist_sheet.dart';
import '../../widgets/artwork_image.dart';

Future<void> showTrackOptionsSheet(
  BuildContext context,
  WidgetRef ref,
  LocalTrack track,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _TrackOptionsSheet(track: track),
  );
}

class _TrackOptionsSheet extends ConsumerWidget {
  final LocalTrack track;
  const _TrackOptionsSheet({required this.track});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.read(audioHandlerProvider);
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));
    final liked = ref
            .watch(likedPathsProvider)
            .asData
            ?.value
            .contains(track.filePath) ??
        false;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Row(
                children: [
                  ArtworkImage(
                    filePath: track.artworkPath,
                    size: 52,
                    seed: track.album + track.artist,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${track.artist} • ${track.album}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kTextSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            ListTile(
              leading: Icon(
                liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: liked ? accent : null,
              ),
              title: Text(liked ? 'Remove from Liked Songs' : 'Like song'),
              onTap: () {
                ref.read(likedPathsProvider.notifier).toggle(track.filePath);
                Navigator.pop(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add_rounded),
              title: const Text('Add to playlist'),
              onTap: () {
                Navigator.pop(context);
                showAddToPlaylistSheet(context, ref, track);
              },
            ),
            ListTile(
              leading: const Icon(Icons.queue_play_next_rounded),
              title: const Text('Play next'),
              onTap: () {
                handler.playNext(track);
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Playing "${track.title}" next')),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.add_to_queue_rounded),
              title: const Text('Add to queue'),
              onTap: () {
                handler.addToQueue(track);
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Added to queue')),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit tags'),
              onTap: () {
                Navigator.pop(context);
                showEditTagsDialog(context, ref, track);
              },
            ),
            ListTile(
              leading: const Icon(Icons.image_search_rounded),
              title: const Text('Fetch cover art'),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                Navigator.pop(context);
                await fetchCoverArtForTrack(ref, messenger, track);
              },
            ),
            ListTile(
              leading: const Icon(Icons.lyrics_outlined),
              title: const Text('Fetch synced lyrics'),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                Navigator.pop(context);
                await _fetchLyrics(ref, messenger, track);
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('Audio & file info'),
              onTap: () {
                Navigator.pop(context);
                _showTrackInfoDialog(context, track);
              },
            ),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: const Text('Share audio file'),
              onTap: () {
                Navigator.pop(context);
                SharePlus.instance.share(
                  ShareParams(
                    files: [XFile(track.filePath)],
                    text: '${track.artist} - ${track.title}',
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
              title: const Text(
                'Delete file from device',
                style: TextStyle(color: Colors.redAccent),
              ),
              onTap: () async {
                Navigator.pop(context);
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Delete audio file?'),
                    content: Text(
                      'This permanently removes "${track.fileName}" from your device storage.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.redAccent,
                        ),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  await ref.read(libraryProvider.notifier).deleteTrack(track);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showTrackInfoDialog(BuildContext context, LocalTrack track) {
    final rows = <(String, String)>[
      ('Format', track.formatLabel),
      ('Duration', formatDuration(track.duration)),
      ('Bitrate', formatBitrate(track.bitrate)),
      if (track.sampleRate > 0) ('Sample rate', '${track.sampleRate} Hz'),
      ('File size', formatBytes(track.fileSizeBytes)),
      ('Folder', track.folderName),
      ('File name', track.fileName),
      ('Path', track.filePath),
    ];

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(track.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (k, v) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(k, style: const TextStyle(color: kTextMuted, fontSize: 11.5)),
                      Text(v, style: const TextStyle(fontSize: 13.5)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: track.filePath));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('File path copied')),
              );
            },
            child: const Text('Copy path'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _fetchLyrics(
    WidgetRef ref,
    ScaffoldMessengerState messenger,
    LocalTrack track,
  ) async {
    messenger.showSnackBar(
      SnackBar(content: Text('Searching lyrics for "${track.title}"...')),
    );
    try {
      final res = await ref.read(lyricsServiceProvider).fetchAndSaveForTrack(track);
      if (res.found) {
        final active = ref.read(currentTrackProvider).asData?.value;
        if (active?.filePath == track.filePath) {
          ref.invalidate(currentLyricsProvider);
        }
      }
      messenger.showSnackBar(
        SnackBar(content: Text(res.message ?? (res.found ? 'Lyrics saved.' : 'No lyrics found.'))),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not fetch lyrics right now.')),
      );
    }
  }
}

Future<void> fetchCoverArtForTrack(
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  LocalTrack track,
) async {
  messenger.showSnackBar(
    SnackBar(content: Text('Searching cover art for "${track.title}"...')),
  );
  File? tempFile;
  try {
    final coverArt = ref.read(coverArtServiceProvider);
    final url = await coverArt.searchCoverArtUrl(
      title: track.title,
      artist: track.artist,
    );
    if (url == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('No matching cover art found.')),
      );
      return;
    }
    final tempDir = await getTemporaryDirectory();
    final tempPath = p.join(
      tempDir.path,
      'cover_fetch_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
    tempFile = File(tempPath);
    final downloaded = await coverArt.downloadImage(
      url: url,
      targetPath: tempPath,
    );
    if (downloaded == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Failed to download cover image.')),
      );
      return;
    }
    final result = await ref.read(mediaStoreServiceProvider).embedArtwork(
          audioPath: track.filePath,
          imagePath: downloaded,
          saveSidecarOnFallback: true,
        );
    if (result.artworkPath != null) {
      await FileImage(File(result.artworkPath!)).evict();
    }
    await ref.read(libraryProvider.notifier).rescan();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          result.embedded
              ? 'Cover art embedded into MP3.'
              : 'Cover art saved alongside track.',
        ),
      ),
    );
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not fetch cover art right now.')),
    );
  } finally {
    if (tempFile != null && await tempFile.exists()) {
      try {
        await tempFile.delete();
      } catch (_) {}
    }
  }
}

Future<bool> showEditTagsDialog(
  BuildContext context,
  WidgetRef ref,
  LocalTrack track,
) async {
  final titleCtrl = TextEditingController(text: track.title);
  final artistCtrl = TextEditingController(text: track.artist);
  final albumCtrl = TextEditingController(text: track.album);
  final genreCtrl = TextEditingController(text: track.genre ?? '');

  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Edit track tags'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: InputDecoration(
                labelText: 'Title',
                suffixIcon: IconButton(
                  tooltip: 'Clean video tags',
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                  onPressed: () {
                    final cleaned = CoverArtService.cleanSearchTitle(titleCtrl.text);
                    if (cleaned.isNotEmpty) {
                      titleCtrl.text = cleaned;
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: artistCtrl,
              decoration: const InputDecoration(
                labelText: 'Artist',
                hintText: 'Use commas or & for multiple artists',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: albumCtrl,
              decoration: const InputDecoration(labelText: 'Album'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: genreCtrl,
              decoration: const InputDecoration(labelText: 'Genre (optional)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Save'),
        ),
      ],
    ),
  );

  final newTitle = titleCtrl.text.trim();
  final newArtist = artistCtrl.text.trim();
  final newAlbum = albumCtrl.text.trim();
  final newGenre = genreCtrl.text.trim();
  titleCtrl.dispose();
  artistCtrl.dispose();
  albumCtrl.dispose();
  genreCtrl.dispose();

  if (saved != true || newTitle.isEmpty) return false;

  final safeArtist = newArtist.isNotEmpty ? newArtist : 'Unknown Artist';
  final safeAlbum = newAlbum.isNotEmpty ? newAlbum : track.folderName;
  final messenger = ScaffoldMessenger.of(context);

  final result = await ref.read(mediaStoreServiceProvider).updateTrackTags(
        audioPath: track.filePath,
        title: newTitle,
        artist: safeArtist,
        album: safeAlbum,
        genre: newGenre.isEmpty ? null : newGenre,
      );

  if (result.embedded) {
    // Keep SQLite override in sync as clean truth only if file write didn't cover genre or failed.
    await ref.read(databaseServiceProvider).removeTrackTagOverride(track.filePath);
  } else {
    await ref.read(databaseServiceProvider).saveTrackTagOverride(
          filePath: track.filePath,
          title: newTitle,
          artist: safeArtist,
          album: safeAlbum,
          genre: newGenre.isEmpty ? null : newGenre,
        );
  }

  await ref.read(libraryProvider.notifier).rescan();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        result.embedded
            ? 'Tags written into MP3 file.'
            : 'Tags updated in Localtify library.',
      ),
    ),
  );
  return true;
}
