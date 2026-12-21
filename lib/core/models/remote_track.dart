enum DownloadStatus { queued, downloading, saving, completed, failed, cancelled }

class RemoteTrack {
  final String id;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final String audioUrl;
  final String? artworkUrl;
  final String? lyricsUrl;
  final String format;
  final int bitrateKbps;
  final int fileSizeBytes;
  final String sourceLabel;
  final String? description;
  final DateTime? publishedAt;
  final bool preferExtractedMetadata;

  const RemoteTrack({
    required this.id,
    required this.title,
    required this.artist,
    this.album = 'Downloads',
    this.durationMs = 0,
    required this.audioUrl,
    this.artworkUrl,
    this.lyricsUrl,
    this.format = 'MP3',
    this.bitrateKbps = 0,
    this.fileSizeBytes = 0,
    this.sourceLabel = 'Catalog',
    this.description,
    this.publishedAt,
    this.preferExtractedMetadata = false,
  });

  RemoteTrack copyWith({
    String? title,
    String? artist,
    String? album,
    int? durationMs,
    String? artworkUrl,
    String? format,
    int? fileSizeBytes,
    bool? preferExtractedMetadata,
  }) {
    return RemoteTrack(
      id: id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      durationMs: durationMs ?? this.durationMs,
      audioUrl: audioUrl,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      lyricsUrl: lyricsUrl,
      format: format ?? this.format,
      bitrateKbps: bitrateKbps,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      sourceLabel: sourceLabel,
      description: description,
      publishedAt: publishedAt,
      preferExtractedMetadata:
          preferExtractedMetadata ?? this.preferExtractedMetadata,
    );
  }

  Duration get duration => Duration(milliseconds: durationMs > 0 ? durationMs : 0);

  String suggestedFileNameWithExtension(String extOverride) {
    const allowed = {'mp3', 'm4a', 'aac', 'flac', 'ogg', 'opus', 'wav', 'webm', 'wma'};
    final cleanedExt = extOverride.toLowerCase().trim().replaceFirst('.', '');
    final ext = allowed.contains(cleanedExt) ? cleanedExt : _extFromUrlOrFormat();
    final base = artist.isNotEmpty && artist != 'Unknown Artist'
        ? '$artist - $title'
        : title;
    final clean = base
        .replaceAll(RegExp(r'[\x00-\x1F<>:"/\\|?*]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r'^\.+|\.+$'), '');
    final trimmed = clean.isEmpty ? 'track_${id.hashCode.abs()}' : clean;
    final capped = trimmed.length > 120 ? trimmed.substring(0, 120).trim() : trimmed;
    return '$capped.$ext';
  }

  String get suggestedFileName => suggestedFileNameWithExtension(_extFromUrlOrFormat());

  String _extFromUrlOrFormat() {
    const allowed = {'mp3', 'm4a', 'aac', 'flac', 'ogg', 'opus', 'wav'};
    final uri = Uri.tryParse(audioUrl);
    final seg = uri?.pathSegments.isNotEmpty == true ? uri!.pathSegments.last : '';
    final dot = seg.lastIndexOf('.');
    if (dot >= 0 && dot < seg.length - 1) {
      final candidate = seg.substring(dot + 1).toLowerCase();
      if (allowed.contains(candidate)) return candidate;
    }
    final fmt = format.toLowerCase().trim();
    if (allowed.contains(fmt)) return fmt;
    return 'mp3';
  }
}

class DownloadTask {
  final String id;
  final RemoteTrack track;
  final DownloadStatus status;
  final double progress;
  final int receivedBytes;
  final int totalBytes;
  final int etaSeconds;
  final String? statusMessage;
  final String? savedPath;
  final String? errorMessage;

  const DownloadTask({
    required this.id,
    required this.track,
    required this.status,
    this.progress = 0,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.etaSeconds = -1,
    this.statusMessage,
    this.savedPath,
    this.errorMessage,
  });

  DownloadTask copyWith({
    RemoteTrack? track,
    DownloadStatus? status,
    double? progress,
    int? receivedBytes,
    int? totalBytes,
    int? etaSeconds,
    String? statusMessage,
    String? savedPath,
    String? errorMessage,
  }) {
    return DownloadTask(
      id: id,
      track: track ?? this.track,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      etaSeconds: etaSeconds ?? this.etaSeconds,
      statusMessage: statusMessage ?? this.statusMessage,
      savedPath: savedPath ?? this.savedPath,
      errorMessage: errorMessage,
    );
  }
}

class RssFeedSource {
  final int id;
  final String title;
  final String url;
  final String? artworkUrl;
  final int addedAtMs;

  const RssFeedSource({
    required this.id,
    required this.title,
    required this.url,
    this.artworkUrl,
    required this.addedAtMs,
  });

  factory RssFeedSource.fromMap(Map<String, Object?> map) {
    return RssFeedSource(
      id: (map['id'] as int?) ?? 0,
      title: (map['title'] as String?) ?? 'RSS Feed',
      url: (map['url'] as String?) ?? '',
      artworkUrl: map['artwork_url'] as String?,
      addedAtMs: (map['added_at_ms'] as int?) ?? 0,
    );
  }
}
