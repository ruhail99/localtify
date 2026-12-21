import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/models/track.dart';
import '../../core/providers/core_providers.dart';
import '../../core/providers/library_providers.dart';
import '../../core/utils/duplicate_detector.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/artwork_image.dart';
import '../player/track_options_sheet.dart';

class CleanupScreen extends ConsumerStatefulWidget {
  const CleanupScreen({super.key});

  @override
  ConsumerState<CleanupScreen> createState() => _CleanupScreenState();
}

class _CleanupScreenState extends ConsumerState<CleanupScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final Set<String> _selectedPaths = {};
  bool _deleting = false;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _deleteSelected(List<LocalTrack> allTracks) async {
    if (_selectedPaths.isEmpty || _deleting) return;
    final targets =
        allTracks.where((t) => _selectedPaths.contains(t.filePath)).toList();
    if (targets.isEmpty) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${targets.length} duplicate files?'),
        content: Text(
          'This permanently removes ${targets.length} selected audio file${targets.length == 1 ? '' : 's'} from your device storage.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _deleting = true);
    var deleted = 0;
    for (final track in targets) {
      final ok = await ref.read(libraryProvider.notifier).deleteTrack(track);
      if (ok) {
        deleted++;
        _selectedPaths.remove(track.filePath);
      }
    }
    if (!mounted) return;
    setState(() => _deleting = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Removed $deleted duplicate file${deleted == 1 ? '' : 's'}.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tracks = ref.watch(libraryProvider).asData?.value ?? const [];
    final stats = ref.watch(playStatsProvider).asData?.value ?? const {};
    final accent = ref.watch(settingsProvider.select((s) => s.accent.color));
    final dupGroups = findDuplicateGroups(tracks, stats: stats);
    final metadataIssues = findMissingMetadataTracks(tracks);
    final allExtras = [
      for (final g in dupGroups) ...g.extras.map((t) => t.filePath),
    ];

    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kSurface,
        title: const Text('Cleanup & Duplicates'),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: accent,
          labelColor: accent,
          unselectedLabelColor: kTextSecondary,
          tabs: [
            Tab(text: 'Duplicates (${dupGroups.length})'),
            Tab(text: 'Tags & Art (${metadataIssues.length})'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _buildDuplicatesTab(
            tracks: tracks,
            stats: stats,
            groups: dupGroups,
            allExtras: allExtras,
            accent: accent,
          ),
          _buildMetadataTab(metadataIssues, accent),
        ],
      ),
      bottomNavigationBar: _selectedPaths.isNotEmpty
          ? SafeArea(
              child: Container(
                color: kSurface,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed: _deleting ? null : () => _deleteSelected(tracks),
                  icon: _deleting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.delete_outline_rounded),
                  label: Text(
                    _deleting
                        ? 'Deleting...'
                        : 'Delete ${_selectedPaths.length} selected',
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildDuplicatesTab({
    required List<LocalTrack> tracks,
    required Map<String, TrackPlayStat> stats,
    required List<DuplicateGroup> groups,
    required List<String> allExtras,
    required Color accent,
  }) {
    if (groups.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.verified_rounded, size: 54, color: kTextMuted),
              SizedBox(height: 12),
              Text(
                'No duplicate tracks found',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 6),
              Text(
                'Your library looks clean — no matching titles, artists, or identical audio files were detected.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kTextSecondary, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 4),
          child: Row(
            children: [
              Text(
                '${allExtras.length} extra cop${allExtras.length == 1 ? 'y' : 'ies'} found',
                style: const TextStyle(color: kTextSecondary, fontSize: 13),
              ),
              const Spacer(),
              TextButton(
                onPressed: () {
                  setState(() {
                    if (_selectedPaths.length == allExtras.length &&
                        allExtras.isNotEmpty) {
                      _selectedPaths.clear();
                    } else {
                      _selectedPaths
                        ..clear()
                        ..addAll(allExtras);
                    }
                  });
                },
                child: Text(
                  _selectedPaths.length == allExtras.length &&
                          allExtras.isNotEmpty
                      ? 'Clear selection'
                      : 'Select all extras',
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
            itemCount: groups.length,
            itemBuilder: (_, i) {
              final group = groups[i];
              return Card(
                color: kSurfaceElevated,
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 8, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.copy_all_rounded, size: 16, color: accent),
                          const SizedBox(width: 6),
                          Text(
                            group.reason,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      for (final t in group.tracks)
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: _selectedPaths.contains(t.filePath),
                          activeColor: Colors.redAccent,
                          onChanged: (checked) {
                            setState(() {
                              if (checked == true) {
                                _selectedPaths.add(t.filePath);
                              } else {
                                _selectedPaths.remove(t.filePath);
                              }
                            });
                          },
                          secondary: ArtworkImage(
                            filePath: t.artworkPath,
                            size: 42,
                            seed: t.title + t.artist,
                          ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  t.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (t.filePath == group.recommendedKeepPath)
                                Container(
                                  margin: const EdgeInsets.only(left: 6),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'Best',
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          subtitle: Text(
                            [
                              t.formatLabel,
                              if (t.bitrate > 0) formatBitrate(t.bitrate),
                              formatBytes(t.fileSizeBytes),
                              if ((stats[t.filePath]?.playCount ?? 0) > 0)
                                '${stats[t.filePath]!.playCount} plays',
                              t.folderName,
                            ].join(' • '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: kTextSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMetadataTab(List<LocalTrack> issues, Color accent) {
    if (issues.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check_circle_outline_rounded,
                  size: 54, color: kTextMuted),
              SizedBox(height: 12),
              Text(
                'All songs have clean tags & artwork',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: issues.length,
      itemBuilder: (_, i) {
        final t = issues[i];
        final missingArt = t.artworkPath == null || t.artworkPath!.isEmpty;
        final tags = <String>[
          if (missingArt) 'No cover art',
          if (isMissingArtist(t)) 'Missing artist',
          if (hasNoisyVideoTags(t.title)) 'Noisy title tag',
        ].join(' • ');

        return ListTile(
          leading: ArtworkImage(
            filePath: t.artworkPath,
            size: 46,
            seed: t.title + t.artist,
          ),
          title: Text(
            t.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            '${t.artist}\n$tags',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: accent),
          ),
          isThreeLine: true,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (missingArt)
                IconButton(
                  tooltip: 'Fetch cover art',
                  icon: const Icon(Icons.image_search_rounded),
                  onPressed: () => fetchCoverArtForTrack(
                    ref,
                    ScaffoldMessenger.of(context),
                    t,
                  ),
                ),
              IconButton(
                tooltip: 'Edit tags',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => showEditTagsDialog(context, ref, t),
              ),
            ],
          ),
        );
      },
    );
  }
}
