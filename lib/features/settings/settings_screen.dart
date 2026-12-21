import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/models/app_settings.dart';
import '../../core/providers/batch_metadata_provider.dart';
import '../../core/providers/core_providers.dart';
import '../../core/providers/library_providers.dart';
import '../../core/utils/duplicate_detector.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/catalog_setup_dialog.dart';
import '../../widgets/zip_backup_dialogs.dart';
import '../library/cleanup_screen.dart';
import '../player/equalizer_sheet.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final folder = ref.watch(musicFolderInfoProvider).asData?.value;
    final tracks = ref.watch(libraryProvider).asData?.value ?? const [];
    final stats = ref.watch(playStatsProvider).asData?.value ?? const {};
    final batch = ref.watch(batchMetadataProvider);
    final accent = settings.accent.color;
    final missingArtCount = tracks
        .where((t) => t.artworkPath == null || t.artworkPath!.isEmpty)
        .length;
    final duplicateCount = findDuplicateGroups(tracks, stats: stats)
        .fold<int>(0, (sum, g) => sum + g.extras.length);
    final totalSizeBytes =
        tracks.fold<int>(0, (sum, t) => sum + t.fileSizeBytes);
    final totalListenMs =
        stats.values.fold<int>(0, (sum, s) => sum + s.totalListenMs);
    final totalPlays =
        stats.values.fold<int>(0, (sum, s) => sum + s.playCount);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const _Header('Storage & Plain Android Folder'),
          ListTile(
            leading: const Icon(Icons.folder_rounded),
            title: const Text('Primary music folder'),
            subtitle: Text(
              folder?.musicFolderPath ?? '/storage/emulated/0/Music/Localtify',
              style: const TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            trailing: IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => ref.read(libraryProvider.notifier).rescan(),
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.library_music_outlined),
            title: const Text('Include all device music'),
            subtitle: const Text(
              'Also show audio outside Music/Localtify/ (e.g., Downloads)',
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            value: settings.includeAllDeviceMusic,
            onChanged: (v) async {
              await notifier.setIncludeAllDeviceMusic(v);
              await ref.read(libraryProvider.notifier).rescan();
            },
          ),
          ListTile(
            leading: const Icon(Icons.create_new_folder_outlined),
            title: const Text('Add extra folder'),
            subtitle: Text(
              settings.extraFolders.isEmpty
                  ? 'No extra folders selected'
                  : settings.extraFolders.join('\n'),
              style: const TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            onTap: () async {
              final path = await FilePicker.getDirectoryPath(
                dialogTitle: 'Pick an extra folder with MP3 files',
              );
              if (path != null && path.isNotEmpty) {
                await notifier.addExtraFolder(path);
                await ref.read(libraryProvider.notifier).rescan();
              }
            },
          ),
          const Divider(),
          const _Header('Library Maintenance'),
          if (batch.running)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kSurfaceElevated,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          batch.kind == BatchMetadataKind.coverArt
                              ? 'Fetching cover art (${batch.current}/${batch.total})'
                              : batch.total > 0
                                  ? 'Fetching lyrics (${batch.current}/${batch.total})'
                                  : batch.currentTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(
                        onPressed:
                            ref.read(batchMetadataProvider.notifier).cancel,
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                  if (batch.total > 0 && batch.currentTitle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        batch.currentTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kTextSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  LinearProgressIndicator(
                    value: batch.total > 0 ? batch.progress : null,
                    color: accent,
                  ),
                ],
              ),
            )
          else if (batch.lastSummary != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                batch.lastSummary!,
                style: TextStyle(color: accent, fontSize: 12.5),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.image_search_rounded),
            title: const Text('Fetch missing cover art'),
            subtitle: Text(
              missingArtCount == 0
                  ? 'All songs already have cover art'
                  : '$missingArtCount song${missingArtCount == 1 ? '' : 's'} missing artwork',
              style: const TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            enabled: !batch.running,
            onTap: () => ref
                .read(batchMetadataProvider.notifier)
                .fetchMissingCoverArt(),
          ),
          ListTile(
            leading: const Icon(Icons.lyrics_outlined),
            title: const Text('Fetch missing synced lyrics'),
            subtitle: const Text(
              'Searches LRCLIB and saves .lrc files beside your tracks',
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            enabled: !batch.running,
            onTap: () =>
                ref.read(batchMetadataProvider.notifier).fetchMissingLyrics(),
          ),
          ListTile(
            leading: const Icon(Icons.cleaning_services_outlined),
            title: const Text('Cleanup & duplicate detector'),
            subtitle: Text(
              duplicateCount == 0
                  ? 'Scan duplicates, missing tags, and noisy video titles'
                  : '$duplicateCount possible duplicate file${duplicateCount == 1 ? '' : 's'} found',
              style: const TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const CleanupScreen(),
              ),
            ),
          ),
          const Divider(),
          const _Header('Backup & Setup (ZIP)'),
          ListTile(
            leading: const Icon(Icons.archive_outlined),
            title: const Text('Export all music to ZIP'),
            subtitle: const Text(
              'Saves MP3s, .lrc lyrics, playlists & stats to Download/Localtify/',
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            onTap: () => runExportZipFlow(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.unarchive_outlined),
            title: const Text('Import music from ZIP'),
            subtitle: const Text(
              'Unpacks into Music/Localtify/ and restores playlists & likes',
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            onTap: () => runImportZipFlow(context, ref),
          ),
          const Divider(),
          const _Header('Browser & Downloader'),
          ListTile(
            leading: const Icon(Icons.public_rounded),
            title: const Text('Default browser website'),
            subtitle: Text(
              settings.hasCatalogConfigured
                  ? settings.catalogBaseUrl
                  : 'Not set — tap to configure',
              style: const TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            onTap: () => showCatalogSetupDialog(context, ref),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.play_lesson_outlined),
            title: const Text('Play while downloading'),
            subtitle: const Text(
              'Start streaming audio immediately while saving the MP3 to Music/Localtify/',
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            value: settings.playWhileDownloading,
            onChanged: notifier.setPlayWhileDownloading,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.lyrics_outlined),
            title: const Text('Auto-download matching .lrc lyrics'),
            subtitle: const Text(
              'Automatically searches LRCLIB and saves .lrc lyrics after downloads',
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            value: settings.autoDownloadLyrics,
            onChanged: notifier.setAutoDownloadLyrics,
          ),
          const _YtDlpUpdateTile(),
          const Divider(),
          const _Header('Audio & Appearance'),
          ListTile(
            leading: const Icon(Icons.graphic_eq_rounded),
            title: const Text('Equalizer, loudness & speed'),
            subtitle: Text(
              '${settings.equalizerEnabled ? settings.equalizerPreset : 'EQ Off'} • ${settings.playbackSpeed.toStringAsFixed(2)}×',
              style: const TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            onTap: () => showEqualizerSheet(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.battery_saver_rounded),
            title: const Text('Keep player in notification'),
            subtitle: const Text(
              'On OriginOS/iQOO, set Battery to Unrestricted & allow Background activity so the notification and Origin Island stay active.',
              style: TextStyle(color: kTextSecondary, fontSize: 12),
            ),
            onTap: () => ref.read(mediaStoreServiceProvider).openAppSettings(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Accent color',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final preset in AccentPreset.values)
                      ChoiceChip(
                        avatar: CircleAvatar(backgroundColor: preset.color, radius: 8),
                        label: Text(preset.label),
                        selected: settings.accent == preset,
                        selectedColor: preset.color,
                        onSelected: (_) => notifier.setAccent(preset),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(),
          const _Header('Library Stats'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: Row(
              children: [
                _StatCard(label: 'Tracks', value: '${tracks.length}'),
                const SizedBox(width: 10),
                _StatCard(label: 'Size', value: formatBytes(totalSizeBytes)),
                const SizedBox(width: 10),
                _StatCard(label: 'Plays', value: '$totalPlays'),
                const SizedBox(width: 10),
                _StatCard(
                  label: 'Listened',
                  value: formatListeningDuration(totalListenMs),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String text;
  const _Header(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: kTextMuted,
          fontSize: 11.5,
          letterSpacing: 1.0,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  const _StatCard({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        decoration: BoxDecoration(
          color: kSurfaceElevated,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(fontSize: 11, color: kTextSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _YtDlpUpdateTile extends ConsumerStatefulWidget {
  const _YtDlpUpdateTile();

  @override
  ConsumerState<_YtDlpUpdateTile> createState() => _YtDlpUpdateTileState();
}

class _YtDlpUpdateTileState extends ConsumerState<_YtDlpUpdateTile> {
  bool _updating = false;
  String? _version;

  Future<void> _update() async {
    if (_updating) return;
    setState(() => _updating = true);
    try {
      final result = await ref.read(ytDlpServiceProvider).updateYtDlp();
      if (!mounted) return;
      setState(() {
        if (result.version.isNotEmpty) {
          _version = result.version;
        }
      });
      final msg = result.isUpdated
          ? 'yt-dlp updated${result.version.isNotEmpty ? ' to ${result.version}' : ''}'
          : result.isAlreadyUpToDate
              ? 'yt-dlp is already up to date${result.version.isNotEmpty ? ' (${result.version})' : ''}'
              : 'yt-dlp update status: ${result.status}';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'yt-dlp update failed: ${e.toString().replaceFirst('FormatException: ', '')}',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _updating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = _updating
        ? 'Updating yt-dlp binary...'
        : _version != null
            ? 'Version $_version • Tap to check for updates'
            : 'Bundled on-device downloader • Tap to update yt-dlp';
    return ListTile(
      leading: const Icon(Icons.system_update_alt_rounded),
      title: const Text('Update yt-dlp downloader'),
      subtitle: Text(
        subtitle,
        style: const TextStyle(color: kTextSecondary, fontSize: 12),
      ),
      trailing: _updating
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      onTap: _updating ? null : _update,
    );
  }
}
