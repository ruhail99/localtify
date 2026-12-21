import 'dart:io';

class LocalTrack {
  final String id;
  final int? mediaStoreId;
  final String title;
  final String artist;
  final String album;
  final String? genre;
  final int durationMs;
  final String filePath;
  final String contentUri;
  final String fileName;
  final String folderPath;
  final String folderName;
  final int fileSizeBytes;
  final int dateAddedMs;
  final int dateModifiedMs;
  final String? mimeType;
  final int bitrate;
  final int sampleRate;
  final int trackNumber;
  final int year;
  final String? artworkPath;

  const LocalTrack({
    required this.id,
    this.mediaStoreId,
    required this.title,
    required this.artist,
    required this.album,
    this.genre,
    required this.durationMs,
    required this.filePath,
    required this.contentUri,
    required this.fileName,
    required this.folderPath,
    required this.folderName,
    required this.fileSizeBytes,
    required this.dateAddedMs,
    required this.dateModifiedMs,
    this.mimeType,
    this.bitrate = 0,
    this.sampleRate = 0,
    this.trackNumber = 0,
    this.year = 0,
    this.artworkPath,
  });

  Duration get duration => Duration(milliseconds: durationMs > 0 ? durationMs : 0);

  String get formatLabel {
    final dot = fileName.lastIndexOf('.');
    if (dot >= 0 && dot < fileName.length - 1) {
      return fileName.substring(dot + 1).toUpperCase();
    }
    return 'MP3';
  }

  String get playbackUri {
    if (filePath.isNotEmpty && File(filePath).existsSync()) {
      return Uri.file(filePath).toString();
    }
    return contentUri;
  }

  LocalTrack copyWith({
    String? title,
    String? artist,
    String? album,
    String? genre,
    int? durationMs,
    String? artworkPath,
  }) {
    return LocalTrack(
      id: id,
      mediaStoreId: mediaStoreId,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      genre: genre ?? this.genre,
      durationMs: durationMs ?? this.durationMs,
      filePath: filePath,
      contentUri: contentUri,
      fileName: fileName,
      folderPath: folderPath,
      folderName: folderName,
      fileSizeBytes: fileSizeBytes,
      dateAddedMs: dateAddedMs,
      dateModifiedMs: dateModifiedMs,
      mimeType: mimeType,
      bitrate: bitrate,
      sampleRate: sampleRate,
      trackNumber: trackNumber,
      year: year,
      artworkPath: artworkPath ?? this.artworkPath,
    );
  }

  factory LocalTrack.fromMap(Map<Object?, Object?> map) {
    int readInt(String key) {
      final v = map[key];
      if (v is int) return v;
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v) ?? 0;
      return 0;
    }

    String readStr(String key, [String fallback = '']) {
      final v = map[key];
      if (v is String && v.isNotEmpty) return v;
      return fallback;
    }

    return LocalTrack(
      id: readStr('id'),
      mediaStoreId: map['mediaStoreId'] is int
          ? map['mediaStoreId'] as int
          : (map['mediaStoreId'] is num ? (map['mediaStoreId'] as num).toInt() : null),
      title: readStr('title', 'Untitled'),
      artist: readStr('artist', 'Unknown Artist'),
      album: readStr('album', 'Localtify'),
      genre: map['genre'] is String ? map['genre'] as String : null,
      durationMs: readInt('durationMs'),
      filePath: readStr('filePath'),
      contentUri: readStr('contentUri'),
      fileName: readStr('fileName', 'track.mp3'),
      folderPath: readStr('folderPath'),
      folderName: readStr('folderName', 'Localtify'),
      fileSizeBytes: readInt('fileSizeBytes'),
      dateAddedMs: readInt('dateAddedMs'),
      dateModifiedMs: readInt('dateModifiedMs'),
      mimeType: map['mimeType'] is String ? map['mimeType'] as String : null,
      bitrate: readInt('bitrate'),
      sampleRate: readInt('sampleRate'),
      trackNumber: readInt('trackNumber'),
      year: readInt('year'),
      artworkPath: map['artworkPath'] is String ? map['artworkPath'] as String : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is LocalTrack && other.id == id);

  @override
  int get hashCode => id.hashCode;
}

class TrackPlayStat {
  final String filePath;
  final int playCount;
  final int lastPlayedMs;
  final int totalListenMs;

  const TrackPlayStat({
    required this.filePath,
    required this.playCount,
    required this.lastPlayedMs,
    required this.totalListenMs,
  });

  factory TrackPlayStat.fromMap(Map<String, Object?> map) {
    return TrackPlayStat(
      filePath: (map['file_path'] as String?) ?? '',
      playCount: (map['play_count'] as int?) ?? 0,
      lastPlayedMs: (map['last_played_ms'] as int?) ?? 0,
      totalListenMs: (map['total_listen_ms'] as int?) ?? 0,
    );
  }

  Map<String, Object?> toJson() => {
        'filePath': filePath,
        'playCount': playCount,
        'lastPlayedMs': lastPlayedMs,
        'totalListenMs': totalListenMs,
      };
}
