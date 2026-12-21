String formatDuration(Duration d) {
  if (d.isNegative) return '0:00';
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60);
  final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
  }
  return '$minutes:$seconds';
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unitIndex = 0;
  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex++;
  }
  return unitIndex == 0
      ? '${value.toInt()} ${units[unitIndex]}'
      : '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[unitIndex]}';
}

String formatBitrate(int rawBitrate) {
  if (rawBitrate <= 0) return 'Unknown';
  final kbps = rawBitrate > 2000 ? (rawBitrate / 1000).round() : rawBitrate;
  return '$kbps kbps';
}

String formatListeningDuration(int totalMs) {
  final duration = Duration(milliseconds: totalMs);
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  if (hours > 0) {
    return '${hours}h ${minutes}m';
  }
  if (minutes > 0) return '${minutes}m';
  return '${duration.inSeconds}s';
}

String sanitizeFileName(String raw, {String fallback = 'track.mp3'}) {
  final base = raw.split('/').last.split('\\').last;
  final cleaned = base
      .replaceAll(RegExp(r'[\x00-\x1F<>:"/\\|?*]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(RegExp(r'^\.+|\.+$'), '');
  if (cleaned.isEmpty) return fallback;
  return cleaned.length > 160 ? cleaned.substring(0, 160) : cleaned;
}

String sanitizeRelativeSubpath(String raw) {
  final parts = raw
      .replaceAll('\\', '/')
      .split('/')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty && s != '.' && s != '..')
      .map((s) => s.replaceAll(RegExp(r'[\x00-\x1F<>:"/\\|?*]'), '_'))
      .toList();
  return parts.join('/');
}

bool isValidHttpUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return false;
  return (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
}

bool isDirectAudioUrl(String raw) {
  if (!isValidHttpUrl(raw)) return false;
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.pathSegments.isEmpty) return false;
  final ext = extensionOfFile(uri.pathSegments.last);
  return supportedAudioExtensions.contains(ext);
}

String greetingForHour(int hour) {
  if (hour < 12) return 'Good morning';
  if (hour < 17) return 'Good afternoon';
  return 'Good evening';
}

const supportedAudioExtensions = {
  'mp3',
  'm4a',
  'aac',
  'flac',
  'ogg',
  'opus',
  'wav',
  'webm',
  'wma',
};

String extensionOfFile(String pathOrName) {
  final dot = pathOrName.lastIndexOf('.');
  if (dot < 0 || dot >= pathOrName.length - 1) return '';
  return pathOrName.substring(dot + 1).toLowerCase();
}

/// Splits multi-artist tags (e.g. "Artist A, Artist B feat. C") into clean unique artist names.
List<String> splitArtistNames(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), '').trim();
  if (cleaned.isEmpty || cleaned.toLowerCase() == '<unknown>') {
    return const ['Unknown Artist'];
  }
  final parts = cleaned
      .split(
        RegExp(
          r'\s*(?:,|;|/|\s+&\s+|\s+[x×]\s+|\s+(?:feat\.?|ft\.?|featuring|with)\s+)\s*',
          caseSensitive: false,
        ),
      )
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  if (parts.isEmpty) return const ['Unknown Artist'];
  final seen = <String>{};
  final unique = <String>[];
  for (final name in parts) {
    final key = name.toLowerCase();
    if (seen.add(key)) {
      unique.add(name);
    }
  }
  return unique;
}
