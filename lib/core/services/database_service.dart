import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/app_settings.dart';
import '../models/playlist.dart';
import '../models/remote_track.dart';
import '../models/track.dart';

class SavedPlaybackState {
  final List<String> queuePaths;
  final int currentIndex;
  final int positionMs;
  final bool shuffleEnabled;
  final int repeatMode;

  const SavedPlaybackState({
    required this.queuePaths,
    required this.currentIndex,
    required this.positionMs,
    required this.shuffleEnabled,
    required this.repeatMode,
  });
}

class DatabaseService {
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, 'localtify.db');
    _db = await openDatabase(
      dbPath,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE liked_tracks (
            file_path TEXT PRIMARY KEY,
            liked_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE playlists (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            created_at_ms INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE playlist_tracks (
            playlist_id INTEGER NOT NULL,
            file_path TEXT NOT NULL,
            position INTEGER NOT NULL,
            added_at_ms INTEGER NOT NULL,
            PRIMARY KEY (playlist_id, position),
            FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE TABLE play_stats (
            file_path TEXT PRIMARY KEY,
            play_count INTEGER NOT NULL DEFAULT 0,
            last_played_ms INTEGER NOT NULL DEFAULT 0,
            total_listen_ms INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE rss_feeds (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            url TEXT NOT NULL UNIQUE,
            artwork_url TEXT,
            added_at_ms INTEGER NOT NULL
          )
        ''');
        await _createTagOverridesTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createTagOverridesTable(db);
        }
      },
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
    );
    return _db!;
  }

  static Future<void> _createTagOverridesTable(Database db) {
    return db.execute('''
      CREATE TABLE IF NOT EXISTS track_tag_overrides (
        file_path TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        album TEXT NOT NULL,
        genre TEXT,
        updated_at_ms INTEGER NOT NULL
      )
    ''');
  }

  // --- Track tag overrides (fallback for non-MP3 / read-only MediaStore files) ---

  Future<Map<String, ({String title, String artist, String album, String? genre})>>
      loadTrackTagOverrides() async {
    final db = await database;
    final rows = await db.query('track_tag_overrides');
    return {
      for (final row in rows)
        (row['file_path'] as String): (
          title: (row['title'] as String?) ?? '',
          artist: (row['artist'] as String?) ?? '',
          album: (row['album'] as String?) ?? '',
          genre: row['genre'] as String?,
        ),
    };
  }

  Future<void> saveTrackTagOverride({
    required String filePath,
    required String title,
    required String artist,
    required String album,
    String? genre,
  }) async {
    final db = await database;
    final cleanGenre = genre?.trim();
    await db.insert(
      'track_tag_overrides',
      {
        'file_path': filePath,
        'title': title.trim(),
        'artist': artist.trim(),
        'album': album.trim(),
        'genre': (cleanGenre != null && cleanGenre.isNotEmpty) ? cleanGenre : null,
        'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> removeTrackTagOverride(String filePath) async {
    final db = await database;
    await db.delete(
      'track_tag_overrides',
      where: 'file_path = ?',
      whereArgs: [filePath],
    );
  }

  // --- Settings ---

  Future<AppSettings> loadSettings() async {
    final db = await database;
    final rows = await db.query('settings');
    final map = {
      for (final row in rows)
        (row['key'] as String): (row['value'] as String),
    };
    List<String> extraFolders = const [];
    final rawFolders = map['extra_folders'];
    if (rawFolders != null && rawFolders.isNotEmpty) {
      try {
        extraFolders = (jsonDecode(rawFolders) as List<dynamic>)
            .whereType<String>()
            .toList();
      } catch (_) {}
    }

    return AppSettings(
      isHydrated: true,
      catalogOnboardingDone: map['catalog_onboarding_done'] == '1',
      accent: AccentPreset.fromName(map['accent']),
      catalogBaseUrl:
          map['catalog_base_url'] ?? AppSettings.defaultCatalogBaseUrl,
      catalogSearchPath:
          map['catalog_search_path'] ?? AppSettings.defaultCatalogSearchPath,
      playWhileDownloading: map['play_while_downloading'] != '0',
      includeAllDeviceMusic: map['include_all_music'] == '1',
      extraFolders: extraFolders,
      skipSilence: map['skip_silence'] == '1',
      playbackSpeed: double.tryParse(map['playback_speed'] ?? '') ?? 1.0,
      equalizerEnabled: map['eq_enabled'] == '1',
      equalizerPreset: map['eq_preset'] ?? 'Flat',
      loudnessBoostDb: double.tryParse(map['loudness_boost_db'] ?? '') ?? 0.0,
      sortOrder: LibrarySortOrder.fromName(map['sort_order']),
      libraryGridView: map['library_grid_view'] == '1',
      autoDownloadLyrics: map['auto_download_lyrics'] != '0',
      adBlockEnabled: map['ad_block_enabled'] != '0',
    );
  }

  Future<void> saveSettings(AppSettings settings) async {
    final db = await database;
    final entries = <String, String>{
      'catalog_onboarding_done': settings.catalogOnboardingDone ? '1' : '0',
      'accent': settings.accent.name,
      'catalog_base_url': settings.catalogBaseUrl,
      'catalog_search_path': settings.catalogSearchPath,
      'play_while_downloading': settings.playWhileDownloading ? '1' : '0',
      'include_all_music': settings.includeAllDeviceMusic ? '1' : '0',
      'extra_folders': jsonEncode(settings.extraFolders),
      'skip_silence': settings.skipSilence ? '1' : '0',
      'playback_speed': settings.playbackSpeed.toString(),
      'eq_enabled': settings.equalizerEnabled ? '1' : '0',
      'eq_preset': settings.equalizerPreset,
      'loudness_boost_db': settings.loudnessBoostDb.toString(),
      'sort_order': settings.sortOrder.name,
      'library_grid_view': settings.libraryGridView ? '1' : '0',
      'auto_download_lyrics': settings.autoDownloadLyrics ? '1' : '0',
      'ad_block_enabled': settings.adBlockEnabled ? '1' : '0',
    };
    final batch = db.batch();
    for (final e in entries.entries) {
      batch.insert(
        'settings',
        {'key': e.key, 'value': e.value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> savePlaybackState(SavedPlaybackState state) async {
    final db = await database;
    final payload = jsonEncode({
      'queuePaths': state.queuePaths,
      'currentIndex': state.currentIndex,
      'positionMs': state.positionMs,
      'shuffleEnabled': state.shuffleEnabled,
      'repeatMode': state.repeatMode,
    });
    await db.insert(
      'settings',
      {'key': 'saved_playback_state', 'value': payload},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<SavedPlaybackState?> loadPlaybackState() async {
    final db = await database;
    final rows = await db.query(
      'settings',
      where: 'key = ?',
      whereArgs: ['saved_playback_state'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      final map = jsonDecode(rows.first['value'] as String) as Map<String, dynamic>;
      final queue = (map['queuePaths'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList();
      if (queue.isEmpty) return null;
      return SavedPlaybackState(
        queuePaths: queue,
        currentIndex: (map['currentIndex'] as num?)?.toInt() ?? 0,
        positionMs: (map['positionMs'] as num?)?.toInt() ?? 0,
        shuffleEnabled: map['shuffleEnabled'] as bool? ?? false,
        repeatMode: (map['repeatMode'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  // --- Liked tracks ---

  Future<Set<String>> loadLikedPaths() async {
    final db = await database;
    final rows = await db.query('liked_tracks', orderBy: 'liked_at_ms DESC');
    return rows.map((r) => r['file_path'] as String).toSet();
  }

  Future<void> setLiked(String filePath, bool liked) async {
    final db = await database;
    if (liked) {
      await db.insert(
        'liked_tracks',
        {
          'file_path': filePath,
          'liked_at_ms': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } else {
      await db.delete(
        'liked_tracks',
        where: 'file_path = ?',
        whereArgs: [filePath],
      );
    }
  }

  // --- Playlists ---

  Future<List<UserPlaylist>> loadPlaylists() async {
    final db = await database;
    final rows = await db.query('playlists', orderBy: 'updated_at_ms DESC');
    final tracksRows = await db.query(
      'playlist_tracks',
      orderBy: 'playlist_id ASC, position ASC',
    );
    final grouped = <int, List<String>>{};
    for (final row in tracksRows) {
      final pid = row['playlist_id'] as int;
      grouped.putIfAbsent(pid, () => []).add(row['file_path'] as String);
    }
    return rows.map((row) {
      final id = row['id'] as int;
      return UserPlaylist(
        id: id,
        name: row['name'] as String,
        description: (row['description'] as String?) ?? '',
        createdAtMs: row['created_at_ms'] as int,
        updatedAtMs: row['updated_at_ms'] as int,
        trackPaths: grouped[id] ?? const [],
      );
    }).toList();
  }

  Future<int> createPlaylist(String name, {String description = ''}) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.insert('playlists', {
      'name': name.trim(),
      'description': description.trim(),
      'created_at_ms': now,
      'updated_at_ms': now,
    });
  }

  Future<void> renamePlaylist(int id, String name, {String? description}) async {
    final db = await database;
    final values = <String, Object?>{
      'name': name.trim(),
      'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
    };
    if (description != null) values['description'] = description.trim();
    await db.update('playlists', values, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deletePlaylist(int id) async {
    final db = await database;
    await db.delete('playlists', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> replacePlaylistTracks(int playlistId, List<String> paths) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'playlist_tracks',
        where: 'playlist_id = ?',
        whereArgs: [playlistId],
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      final batch = txn.batch();
      for (var i = 0; i < paths.length; i++) {
        batch.insert('playlist_tracks', {
          'playlist_id': playlistId,
          'file_path': paths[i],
          'position': i,
          'added_at_ms': now,
        });
      }
      await batch.commit(noResult: true);
      await txn.update(
        'playlists',
        {'updated_at_ms': now},
        where: 'id = ?',
        whereArgs: [playlistId],
      );
    });
  }

  Future<void> addTrackToPlaylist(int playlistId, String filePath) async {
    final db = await database;
    final existing = await db.query(
      'playlist_tracks',
      columns: ['position'],
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
      orderBy: 'position DESC',
      limit: 1,
    );
    final nextPos = existing.isEmpty ? 0 : (existing.first['position'] as int) + 1;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('playlist_tracks', {
      'playlist_id': playlistId,
      'file_path': filePath,
      'position': nextPos,
      'added_at_ms': now,
    });
    await db.update(
      'playlists',
      {'updated_at_ms': now},
      where: 'id = ?',
      whereArgs: [playlistId],
    );
  }

  // --- Play stats ---

  Future<Map<String, TrackPlayStat>> loadPlayStats() async {
    final db = await database;
    final rows = await db.query('play_stats');
    return {
      for (final row in rows)
        (row['file_path'] as String): TrackPlayStat.fromMap(row),
    };
  }

  Future<void> recordTrackPlay(String filePath, {int listenMs = 0}) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.rawInsert('''
      INSERT INTO play_stats (file_path, play_count, last_played_ms, total_listen_ms)
      VALUES (?, 1, ?, ?)
      ON CONFLICT(file_path) DO UPDATE SET
        play_count = play_count + 1,
        last_played_ms = excluded.last_played_ms,
        total_listen_ms = total_listen_ms + excluded.total_listen_ms
    ''', [filePath, now, listenMs]);
  }

  Future<void> addListenTime(String filePath, int deltaMs) async {
    if (deltaMs <= 0) return;
    final db = await database;
    await db.rawInsert('''
      INSERT INTO play_stats (file_path, play_count, last_played_ms, total_listen_ms)
      VALUES (?, 0, ?, ?)
      ON CONFLICT(file_path) DO UPDATE SET
        total_listen_ms = total_listen_ms + excluded.total_listen_ms
    ''', [filePath, DateTime.now().millisecondsSinceEpoch, deltaMs]);
  }

  // --- RSS feeds ---

  Future<List<RssFeedSource>> loadRssFeeds() async {
    final db = await database;
    final rows = await db.query('rss_feeds', orderBy: 'added_at_ms DESC');
    return rows.map(RssFeedSource.fromMap).toList();
  }

  Future<void> upsertRssFeed({
    required String title,
    required String url,
    String? artworkUrl,
  }) async {
    final db = await database;
    await db.insert(
      'rss_feeds',
      {
        'title': title.trim().isEmpty ? url : title.trim(),
        'url': url.trim(),
        'artwork_url': artworkUrl,
        'added_at_ms': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteRssFeed(int id) async {
    final db = await database;
    await db.delete('rss_feeds', where: 'id = ?', whereArgs: [id]);
  }

  // --- Cleanup / Backup ---

  Future<void> removeTrackReferences(String filePath) async {
    final db = await database;
    await db.delete('liked_tracks', where: 'file_path = ?', whereArgs: [filePath]);
    await db.delete('play_stats', where: 'file_path = ?', whereArgs: [filePath]);
    await db.delete('playlist_tracks', where: 'file_path = ?', whereArgs: [filePath]);
    await db.delete('track_tag_overrides', where: 'file_path = ?', whereArgs: [filePath]);
  }

  Future<void> mergePlayStat(TrackPlayStat stat) async {
    final db = await database;
    await db.rawInsert('''
      INSERT INTO play_stats (file_path, play_count, last_played_ms, total_listen_ms)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(file_path) DO UPDATE SET
        play_count = MAX(play_count, excluded.play_count),
        last_played_ms = MAX(last_played_ms, excluded.last_played_ms),
        total_listen_ms = MAX(total_listen_ms, excluded.total_listen_ms)
    ''', [stat.filePath, stat.playCount, stat.lastPlayedMs, stat.totalListenMs]);
  }
}
