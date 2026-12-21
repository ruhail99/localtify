import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../app/theme.dart';
import '../core/providers/core_providers.dart';
import '../core/providers/download_providers.dart';
import '../core/providers/library_providers.dart';
import '../core/services/zip_backup_service.dart';
import '../core/utils/formatters.dart';

Future<void> runExportZipFlow(BuildContext context, WidgetRef ref) async {
  final tracks = ref.read(libraryProvider).asData?.value ?? const [];
  if (tracks.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Your library is empty — add music first.')),
    );
    return;
  }

  var includeMetadata = true;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Export Library to ZIP'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Packs ${tracks.length} audio files from Music/Localtify/ into a single backup archive in Download/Localtify/.',
              style: const TextStyle(color: kTextSecondary),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: includeMetadata,
              onChanged: (v) => setState(() => includeMetadata = v),
              title: const Text('Include playlists, likes & stats'),
              subtitle: const Text(
                'Adds localtify_backup.json and .m3u8 files for effortless setup on a new phone.',
                style: TextStyle(fontSize: 12, color: kTextSecondary),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Export ZIP'),
          ),
        ],
      ),
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final progress = ValueNotifier<ZipProgress>(
    const ZipProgress(0, 'Preparing backup...'),
  );
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ZipProgressDialog(title: 'Exporting ZIP', notifier: progress),
  );

  try {
    final folder = await ref.read(musicFolderInfoProvider.future);
    final playlists = ref.read(playlistsProvider).asData?.value ?? const [];
    final likes = ref.read(likedPathsProvider).asData?.value ?? const <String>{};
    final stats = ref.read(playStatsProvider).asData?.value ?? const {};
    final result = await ref.read(zipBackupServiceProvider).exportLibraryToZip(
          tracks: tracks,
          playlists: playlists,
          likedPaths: likes,
          stats: stats,
          musicFolderPath: folder.musicFolderPath,
          includeMetadata: includeMetadata,
          onProgress: (p) => progress.value = p,
        );

    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Backup Ready'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Saved ${result.audioCount} songs (${formatBytes(result.zipSizeBytes)})'),
              if (result.lyricsCount > 0) Text('• ${result.lyricsCount} .lrc lyrics files'),
              if (result.playlistCount > 0) Text('• ${result.playlistCount} .m3u8 playlists'),
              const SizedBox(height: 10),
              Text(
                result.savedPath,
                style: const TextStyle(fontSize: 12, color: kTextSecondary),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => SharePlus.instance.share(
                ShareParams(files: [XFile(result.tempPath)]),
              ),
              child: const Text('Share'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    }
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export failed: $e')),
      );
    }
  } finally {
    progress.dispose();
  }
}

Future<void> runImportZipFlow(BuildContext context, WidgetRef ref) async {
  final picked = await FilePicker.pickFile(
    dialogTitle: 'Select Localtify Backup ZIP',
    type: FileType.custom,
    allowedExtensions: const ['zip'],
  );
  final zipPath = picked?.path;
  if (zipPath == null || zipPath.isEmpty || !context.mounted) return;

  ZipInspection info;
  try {
    info = await ref.read(zipBackupServiceProvider).inspectZip(zipPath);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not read ZIP file: $e')),
      );
    }
    return;
  }

  if (info.audioCount == 0 && info.lyricsCount == 0) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No audio files found inside that ZIP archive.')),
      );
    }
    return;
  }

  if (!context.mounted) return;

  var strategy = ZipDuplicateStrategy.skip;
  var restoreMetadata = info.hasManifest;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Import Music from ZIP'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Found ${info.audioCount} audio files (${formatBytes(info.totalUncompressedBytes)})',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (info.lyricsCount > 0)
              Text('• ${info.lyricsCount} .lrc lyrics files',
                  style: const TextStyle(color: kTextSecondary)),
            if (info.playlistCount > 0)
              Text('• ${info.playlistCount} playlist files',
                  style: const TextStyle(color: kTextSecondary)),
            if (info.skippedUnsafeEntries > 0)
              Text(
                '• ${info.skippedUnsafeEntries} unsafe path entries will be ignored',
                style: const TextStyle(color: Colors.amber, fontSize: 12),
              ),
            const SizedBox(height: 14),
            const Text('If a file already exists:', style: TextStyle(fontSize: 13)),
            const SizedBox(height: 6),
            DropdownButtonFormField<ZipDuplicateStrategy>(
              initialValue: strategy,
              items: ZipDuplicateStrategy.values
                  .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => strategy = v);
              },
            ),
            if (info.hasManifest) ...[
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: restoreMetadata,
                onChanged: (v) => setState(() => restoreMetadata = v),
                title: const Text('Restore playlists & liked songs'),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import'),
          ),
        ],
      ),
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final progress = ValueNotifier<ZipProgress>(
    const ZipProgress(0, 'Starting import...'),
  );
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ZipProgressDialog(title: 'Importing ZIP', notifier: progress),
  );

  try {
    final result = await ref.read(zipBackupServiceProvider).importLibraryFromZip(
          zipPath: zipPath,
          duplicateStrategy: strategy,
          restoreMetadata: restoreMetadata,
          onProgress: (p) => progress.value = p,
        );
    await ref.read(libraryProvider.notifier).rescan();
    ref.invalidate(playlistsProvider);
    ref.invalidate(likedPathsProvider);
    ref.invalidate(playStatsProvider);
    ref.invalidate(rssFeedsProvider);

    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${result.importedAudioCount} songs'
            '${result.restoredPlaylistsCount > 0 ? ', ${result.restoredPlaylistsCount} playlists' : ''}'
            '${result.restoredLikesCount > 0 ? ', ${result.restoredLikesCount} likes' : ''}.',
          ),
        ),
      );
    }
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Import failed: $e')),
      );
    }
  } finally {
    progress.dispose();
  }
}

class _ZipProgressDialog extends StatelessWidget {
  final String title;
  final ValueNotifier<ZipProgress> notifier;

  const _ZipProgressDialog({required this.title, required this.notifier});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title),
      content: ValueListenableBuilder<ZipProgress>(
        valueListenable: notifier,
        builder: (_, value, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(value: value.fraction > 0 ? value.fraction : null),
            const SizedBox(height: 12),
            Text(
              value.status,
              style: const TextStyle(color: kTextSecondary, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
