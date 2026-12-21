import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/playlist.dart';
import '../models/track.dart';
import '../utils/formatters.dart';
import 'media_store_service.dart';

class M3uService {
  final MediaStoreService _mediaStore;

  M3uService(this._mediaStore);

  String buildM3u8Content(
    UserPlaylist playlist,
    Map<String, LocalTrack> tracksByPath, {
    String? baseMusicDir,
  }) {
    final buffer = StringBuffer()
      ..writeln('#EXTM3U')
      ..writeln('#PLAYLIST:${playlist.name}');

    for (final path in playlist.trackPaths) {
      final track = tracksByPath[path];
      if (track == null) continue;
      final seconds = track.duration.inSeconds;
      buffer.writeln('#EXTINF:$seconds,${track.artist} - ${track.title}');
      if (baseMusicDir != null &&
          path.replaceAll('\\', '/').toLowerCase().startsWith(
                baseMusicDir.replaceAll('\\', '/').toLowerCase(),
              )) {
        final rel = p.relative(path, from: p.join(baseMusicDir, 'Playlists'));
        buffer.writeln(rel.replaceAll('\\', '/'));
      } else {
        buffer.writeln(path);
      }
    }
    return buffer.toString();
  }

  Future<String> exportPlaylist(
    UserPlaylist playlist,
    List<LocalTrack> allTracks,
    String musicFolderPath,
  ) async {
    final map = {for (final t in allTracks) t.filePath: t};
    final content = buildM3u8Content(
      playlist,
      map,
      baseMusicDir: musicFolderPath,
    );
    final fileName = '${sanitizeFileName(playlist.name, fallback: 'playlist')}.m3u8';
    final tempDir = await getTemporaryDirectory();
    final tempFile = File(p.join(tempDir.path, fileName));
    await tempFile.writeAsString(content);
    try {
      return await _mediaStore.saveSidecarFile(
        sourcePath: tempFile.path,
        fileName: fileName,
        relativeSubdir: 'Playlists',
        mimeType: 'audio/x-mpegurl',
        overwrite: true,
      );
    } finally {
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
    }
  }

  List<String> parseM3uPaths(
    String content,
    List<LocalTrack> libraryTracks, {
    String? playlistFileDir,
  }) {
    final byExact = {
      for (final t in libraryTracks) t.filePath.replaceAll('\\', '/').toLowerCase(): t.filePath,
    };
    final byName = {
      for (final t in libraryTracks) t.fileName.toLowerCase(): t.filePath,
    };

    final resolved = <String>[];
    for (final rawLine in content.replaceAll('\r\n', '\n').split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;

      final normalized = line.replaceAll('\\', '/').toLowerCase();
      if (byExact.containsKey(normalized)) {
        resolved.add(byExact[normalized]!);
        continue;
      }

      if (playlistFileDir != null && !p.isAbsolute(line)) {
        final joined = p.normalize(p.join(playlistFileDir, line)).replaceAll('\\', '/').toLowerCase();
        if (byExact.containsKey(joined)) {
          resolved.add(byExact[joined]!);
          continue;
        }
      }

      final baseName = line.split('/').last.split('\\').last.toLowerCase();
      if (byName.containsKey(baseName)) {
        resolved.add(byName[baseName]!);
      }
    }
    return resolved;
  }
}
