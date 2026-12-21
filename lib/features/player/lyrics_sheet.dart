import 'package:file_picker/file_picker.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/providers/core_providers.dart';
import '../../core/providers/player_providers.dart';

Future<void> showLyricsSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const FractionallySizedBox(
      heightFactor: 0.85,
      child: _LyricsSheet(),
    ),
  );
}

class _LyricsSheet extends ConsumerStatefulWidget {
  const _LyricsSheet();

  @override
  ConsumerState<_LyricsSheet> createState() => _LyricsSheetState();
}

class _LyricsSheetState extends ConsumerState<_LyricsSheet> {
  bool _fetching = false;

  Future<void> _fetchOnlineLyrics() async {
    final track = ref.read(currentTrackProvider).asData?.value;
    if (track == null || _fetching) return;
    setState(() => _fetching = true);
    try {
      final res =
          await ref.read(lyricsServiceProvider).fetchAndSaveForTrack(track);
      if (!mounted) return;
      if (res.found) {
        ref.invalidate(currentLyricsProvider);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.message ?? (res.found ? 'Lyrics saved.' : 'No lyrics found.'),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not fetch lyrics right now.')),
      );
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = ref.watch(currentTrackProvider).asData?.value;
    final lyricsAsync = ref.watch(currentLyricsProvider);
    final position = ref.watch(positionProvider).asData?.value ?? Duration.zero;
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));
    final handler = ref.read(audioHandlerProvider);

    if (track == null) return const SizedBox.shrink();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Lyrics',
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kTextSecondary, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Fetch synced lyrics',
                icon: _fetching
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_download_outlined),
                onPressed: _fetching ? null : _fetchOnlineLyrics,
              ),
              IconButton(
                tooltip: 'Import .lrc file',
                icon: const Icon(Icons.file_open_outlined),
                onPressed: () async {
                  final picked = await FilePicker.pickFile(
                    dialogTitle: 'Pick .lrc lyrics file',
                    type: FileType.custom,
                    allowedExtensions: const ['lrc', 'txt'],
                  );
                  if (picked?.path == null) return;
                  final content = await File(picked!.path!).readAsString();
                  await ref.read(lyricsServiceProvider).saveForTrack(track, content);
                  ref.invalidate(currentLyricsProvider);
                },
              ),
              IconButton(
                tooltip: 'Edit / paste lyrics',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _openLyricsEditor(
                  context,
                  ref,
                  lyricsAsync.asData?.value?.rawText ?? '',
                ),
              ),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: lyricsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Could not load lyrics: $e')),
            data: (doc) {
              if (doc == null || doc.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.lyrics_outlined, size: 52, color: kTextMuted),
                        const SizedBox(height: 12),
                        const Text(
                          'No .lrc lyrics found next to this song',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Fetch synced lyrics from LRCLIB, import a .lrc file, or paste lyrics manually.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: kTextSecondary, fontSize: 13),
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: _fetching ? null : _fetchOnlineLyrics,
                          icon: _fetching
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.black,
                                  ),
                                )
                              : const Icon(Icons.cloud_download_rounded),
                          label: Text(_fetching ? 'Searching...' : 'Fetch synced lyrics'),
                        ),
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: () => _openLyricsEditor(context, ref, ''),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Add manually'),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final activeIdx = doc.activeIndexAt(position);
              return ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
                itemCount: doc.lines.length,
                itemBuilder: (_, i) {
                  final line = doc.lines[i];
                  final isActive = doc.isSynced && i == activeIdx;
                  final isPast = doc.isSynced && activeIdx >= 0 && i < activeIdx;
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: line.timestamp != null
                        ? () => handler.seek(line.timestamp!)
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 180),
                        style: TextStyle(
                          fontSize: isActive ? 22 : 18,
                          fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                          color: isActive
                              ? accent
                              : isPast
                                  ? Colors.white60
                                  : Colors.white,
                          height: 1.35,
                        ),
                        child: Text(line.text),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _openLyricsEditor(
    BuildContext context,
    WidgetRef ref,
    String initialText,
  ) async {
    final track = ref.read(currentTrackProvider).asData?.value;
    if (track == null) return;
    final ctrl = TextEditingController(text: initialText);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit .lrc Lyrics'),
        content: SizedBox(
          width: double.maxFinite,
          child: TextField(
            controller: ctrl,
            maxLines: 12,
            decoration: const InputDecoration(
              hintText: '[00:12.00] Paste synced LRC or plain lyrics...',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save .lrc'),
          ),
        ],
      ),
    );
    if (saved == true) {
      await ref.read(lyricsServiceProvider).saveForTrack(track, ctrl.text);
      ref.invalidate(currentLyricsProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saved .lrc lyrics file')),
        );
      }
    }
    ctrl.dispose();
  }
}
