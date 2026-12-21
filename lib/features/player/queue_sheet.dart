import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/providers/core_providers.dart';
import '../../core/providers/player_providers.dart';
import '../../widgets/artwork_image.dart';

Future<void> showQueueSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const FractionallySizedBox(
      heightFactor: 0.78,
      child: _QueueSheet(),
    ),
  );
}

class _QueueSheet extends ConsumerWidget {
  const _QueueSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(queueTracksProvider).asData?.value ?? const [];
    final current = ref.watch(currentTrackProvider).asData?.value;
    final handler = ref.read(audioHandlerProvider);
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Playing Queue (${queue.length})',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              if (queue.isNotEmpty)
                TextButton(
                  onPressed: () {
                    handler.clearQueue();
                    Navigator.pop(context);
                  },
                  child: const Text('Clear'),
                ),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: queue.isEmpty
              ? const Center(
                  child: Text(
                    'Queue is empty',
                    style: TextStyle(color: kTextSecondary),
                  ),
                )
              : ReorderableListView.builder(
                  itemCount: queue.length,
                  onReorderItem: handler.moveQueueItem,
                  itemBuilder: (context, index) {
                    final track = queue[index];
                    final isCurrent = current?.filePath == track.filePath;
                    return ListTile(
                      key: ValueKey('${track.id}_$index'),
                      onTap: () => handler.skipToQueueIndex(index),
                      leading: ArtworkImage(
                        filePath: track.artworkPath,
                        size: 44,
                        seed: track.album + track.artist,
                      ),
                      title: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isCurrent ? accent : kTextPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kTextSecondary, fontSize: 12),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.close_rounded,
                                size: 20, color: kTextSecondary),
                            onPressed: () => handler.removeFromQueue(index),
                          ),
                          const Icon(Icons.drag_handle_rounded, color: kTextMuted),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
