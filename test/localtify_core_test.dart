import 'package:flutter_test/flutter_test.dart';
import 'package:localtify/core/models/app_settings.dart';
import 'package:localtify/core/models/lyrics.dart';
import 'package:localtify/core/models/playlist.dart';
import 'package:localtify/core/models/remote_track.dart';
import 'package:localtify/core/models/track.dart';
import 'package:localtify/core/services/catalog_service.dart';
import 'package:localtify/core/services/cover_art_service.dart';
import 'package:localtify/core/services/lyrics_service.dart';
import 'package:localtify/core/services/m3u_service.dart';
import 'package:localtify/core/services/media_store_service.dart';
import 'package:localtify/core/services/yt_dlp_service.dart';
import 'package:localtify/core/services/zip_backup_service.dart';
import 'package:localtify/core/utils/duplicate_detector.dart';
import 'package:localtify/core/utils/formatters.dart';

void main() {
  group('LyricsDocument.parse', () {
    test('parses synced LRC timestamps and finds active line', () {
      const raw = '''
[ar:Example Artist]
[ti:Night Drive]
[00:05.50]First line
[00:12.00]Second line
[01:02.250]Third line
''';
      final doc = LyricsDocument.parse(raw);
      expect(doc.isSynced, isTrue);
      expect(doc.lines.length, 3);
      expect(doc.lines[0].text, 'First line');
      expect(doc.activeIndexAt(const Duration(seconds: 3)), -1);
      expect(doc.activeIndexAt(const Duration(seconds: 6)), 0);
      expect(doc.activeIndexAt(const Duration(seconds: 12)), 1);
      expect(doc.activeIndexAt(const Duration(minutes: 1, seconds: 5)), 2);
    });

    test('falls back to plain lyrics when no timestamps exist', () {
      final doc = LyricsDocument.parse('Line one\nLine two\n');
      expect(doc.isSynced, isFalse);
      expect(doc.lines.length, 2);
      expect(doc.activeIndexAt(const Duration(seconds: 10)), -1);
    });
  });

  group('ZipBackupService.safeZipEntryPath', () {
    test('rejects traversal, absolute, and drive-letter paths', () {
      expect(ZipBackupService.safeZipEntryPath('../evil.mp3'), isNull);
      expect(ZipBackupService.safeZipEntryPath('audio/../../evil.mp3'), isNull);
      expect(ZipBackupService.safeZipEntryPath('/etc/passwd'), isNull);
      expect(ZipBackupService.safeZipEntryPath(r'C:\Windows\song.mp3'), isNull);
      expect(ZipBackupService.safeZipEntryPath('audio/song.mp3\x00.txt'), isNull);
    });

    test('allows and normalizes clean nested paths', () {
      expect(
        ZipBackupService.safeZipEntryPath(r'audio\Synthwave\Track 01.mp3'),
        'audio/Synthwave/Track 01.mp3',
      );
      expect(
        ZipBackupService.safeZipEntryPath('localtify_backup.json'),
        'localtify_backup.json',
      );
    });
  });

  group('CatalogService.parseRssXml', () {
    test('parses audio enclosures and ignores non-audio items', () {
      const xml = '''
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>Example Audio</title>
    <itunes:image href="https://example.com/cover.jpg" />
    <item>
      <guid>ep-1</guid>
      <title>Episode One</title>
      <itunes:author>Host</itunes:author>
      <itunes:duration>03:45</itunes:duration>
      <enclosure url="https://example.com/audio/ep1.mp3" length="4500000" type="audio/mpeg" />
    </item>
    <item>
      <guid>not-audio</guid>
      <title>PDF Notes</title>
      <enclosure url="https://example.com/notes.pdf" length="12000" type="application/pdf" />
    </item>
  </channel>
</rss>
''';
      final parsed = CatalogService.parseRssXml(
        xml,
        feedUrl: 'https://example.com/feed.xml',
      );
      expect(parsed.title, 'Example Audio');
      expect(parsed.episodes.length, 1);
      final ep = parsed.episodes.first;
      expect(ep.title, 'Episode One');
      expect(ep.artist, 'Host');
      expect(ep.durationMs, const Duration(minutes: 3, seconds: 45).inMilliseconds);
      expect(ep.fileSizeBytes, 4500000);
      expect(ep.suggestedFileName, 'Host - Episode One.mp3');
    });
  });

  group('Formatters & M3U8', () {
    test('formats durations, bytes, bitrates, and validates URLs', () {
      expect(formatDuration(const Duration(minutes: 3, seconds: 5)), '3:05');
      expect(formatDuration(const Duration(hours: 1, minutes: 2, seconds: 9)), '1:02:09');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBitrate(320000), '320 kbps');
      expect(isValidHttpUrl('https://example.com/api/search'), isTrue);
      expect(isValidHttpUrl('file:///etc/passwd'), isFalse);
      expect(sanitizeFileName('Bad:/\\Name?*Track.mp3'), 'Name__Track.mp3');
      expect(sanitizeFileName('Bad:Name?*Track.mp3'), 'Bad_Name__Track.mp3');
      expect(sanitizeRelativeSubpath('../Albums/./Chill/'), 'Albums/Chill');
    });

    test('round-trips M3U8 playlist export and import', () {
      const track = LocalTrack(
        id: 't1',
        title: 'Midnight',
        artist: 'Artist A',
        album: 'Singles',
        durationMs: 185000,
        filePath: '/storage/emulated/0/Music/Localtify/Midnight.mp3',
        contentUri: 'file:///storage/emulated/0/Music/Localtify/Midnight.mp3',
        fileName: 'Midnight.mp3',
        folderPath: '/storage/emulated/0/Music/Localtify',
        folderName: 'Localtify',
        fileSizeBytes: 5000000,
        dateAddedMs: 1000,
        dateModifiedMs: 1000,
      );
      const playlist = UserPlaylist(
        id: 1,
        name: 'Night Vibes',
        createdAtMs: 1000,
        updatedAtMs: 1000,
        trackPaths: ['/storage/emulated/0/Music/Localtify/Midnight.mp3'],
      );
      final m3u = M3uService(MediaStoreService());
      final content = m3u.buildM3u8Content(
        playlist,
        {track.filePath: track},
        baseMusicDir: '/storage/emulated/0/Music/Localtify',
      );
      expect(content, contains('#EXTM3U'));
      expect(content, contains('#PLAYLIST:Night Vibes'));
      expect(content, contains('../Midnight.mp3'));

      final parsed = m3u.parseM3uPaths(
        content,
        [track],
        playlistFileDir: '/storage/emulated/0/Music/Localtify/Playlists',
      );
      expect(parsed, [track.filePath]);
    });
  });

  group('RemoteTrack filename generation', () {
    test('uses clean extension from URL and strips illegal chars', () {
      const track = RemoteTrack(
        id: '1',
        title: 'Rain/Echo: Live?',
        artist: 'Artist*',
        audioUrl: 'https://example.com/media/rain.flac?dl=1',
      );
      expect(track.suggestedFileName, 'Artist_ - Rain_Echo_ Live_.flac');
    });
  });

  group('yt-dlp helpers & models', () {
    test('detects direct audio URLs vs webpage URLs', () {
      expect(isDirectAudioUrl('https://example.com/media/track.mp3?dl=1'), isTrue);
      expect(isDirectAudioUrl('https://example.com/audio/song.flac'), isTrue);
      expect(isDirectAudioUrl('https://www.youtube.com/watch?v=abc123'), isFalse);
      expect(isDirectAudioUrl('https://soundcloud.com/artist/track'), isFalse);
      expect(isDirectAudioUrl('file:///storage/song.mp3'), isFalse);
    });

    test('overrides output extension cleanly for converted yt-dlp files', () {
      const track = RemoteTrack(
        id: 'yt1',
        title: 'Live Session',
        artist: 'Artist',
        audioUrl: 'https://www.youtube.com/watch?v=abc123',
      );
      expect(track.suggestedFileNameWithExtension('mp3'), 'Artist - Live Session.mp3');
      expect(track.suggestedFileNameWithExtension('.m4a'), 'Artist - Live Session.m4a');
    });

    test('parses yt-dlp progress and download result maps', () {
      final event = YtDlpProgressEvent.fromMap({
        'taskId': 't1',
        'progress': 42.5,
        'etaSeconds': 12,
        'line': '[download] 42.5% of 5.00MiB',
      });
      expect(event.taskId, 't1');
      expect(event.progress, 42.5);
      expect(event.etaSeconds, 12);

      final result = YtDlpDownloadResult.fromMap({
        'filePath': '/tmp/track.mp3',
        'fileSizeBytes': 123456,
        'ext': 'MP3',
        'title': 'Song Name',
        'artist': 'Artist Name',
        'durationMs': 180000,
        'artworkUrl': 'https://example.com/thumb.jpg',
      });
      expect(result.ext, 'mp3');
      expect(result.title, 'Song Name');
      expect(result.artist, 'Artist Name');
      expect(result.durationMs, 180000);
    });
  });

  group('CoverArtService helpers', () {
    test('cleans noisy video title tags before searching cover art', () {
      expect(
        CoverArtService.cleanSearchTitle(
          'Midnight Drive (Official Music Video) [HD] feat. Guest',
        ),
        'Midnight Drive',
      );
      expect(
        CoverArtService.cleanSearchTitle('Echoes [Lyrics]'),
        'Echoes',
      );
    });

    test('upgrades iTunes thumbnail URL and picks best matching track', () {
      expect(
        CoverArtService.upgradeItunesArtworkUrl(
          'https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg',
        ),
        'https://is1-ssl.mzstatic.com/image/thumb/600x600bb.jpg',
      );

      final picked = CoverArtService.pickBestItunesArtwork(
        title: 'Midnight City',
        artist: 'M83',
        results: [
          {
            'trackName': 'Unrelated Song',
            'artistName': 'Other',
            'collectionName': 'Random',
            'artworkUrl100': 'https://example.com/wrong/100x100bb.jpg',
          },
          {
            'trackName': 'Midnight City',
            'artistName': 'M83',
            'collectionName': 'Hurry Up',
            'artworkUrl100': 'https://example.com/right/100x100bb.jpg',
          },
        ],
      );
      expect(picked, 'https://example.com/right/600x600bb.jpg');

      final noMatch = CoverArtService.pickBestItunesArtwork(
        title: 'Completely Different Title',
        artist: 'Nobody',
        results: [
          {
            'trackName': 'Midnight City',
            'artistName': 'M83',
            'collectionName': 'Hurry Up',
            'artworkUrl100': 'https://example.com/right/100x100bb.jpg',
          },
        ],
      );
      expect(noMatch, isNull);
    });
  });

  group('splitArtistNames', () {
    test('splits multi-artist collaborations and strips YouTube Topic suffix', () {
      expect(
        splitArtistNames('Ankit Tiwari, Arijit Singh feat. Shreya Ghoshal'),
        ['Ankit Tiwari', 'Arijit Singh', 'Shreya Ghoshal'],
      );
      expect(
        splitArtistNames('Pritam & KK - Topic'),
        ['Pritam', 'KK'],
      );
      expect(
        splitArtistNames('Artist A; artist a / Artist B'),
        ['Artist A', 'Artist B'],
      );
      expect(splitArtistNames('<unknown>'), ['Unknown Artist']);
    });
  });

  group('AppSettings catalog onboarding', () {
    test('defaults to unconfigured URL and play-while-downloading enabled', () {
      const s = AppSettings();
      expect(s.hasCatalogConfigured, isFalse);
      expect(s.resolvedSearchEndpoint, isEmpty);
      expect(s.catalogOnboardingDone, isFalse);
      expect(s.playWhileDownloading, isTrue);

      final configured = s.copyWith(
        catalogBaseUrl: 'https://example.com/',
        catalogOnboardingDone: true,
      );
      expect(configured.hasCatalogConfigured, isTrue);
      expect(configured.catalogHostLabel, 'example.com');
      expect(configured.resolvedSearchEndpoint, 'https://example.com/api/search');
    });
  });

  group('LRCLIB lyrics helpers', () {
    test('prefers synced lyrics, ignores instrumental, and filters duration mismatch', () {
      final best = LyricsService.pickBestLrcLibMatch(
        title: 'Midnight City',
        artist: 'M83',
        durationMs: 243000,
        results: [
          {
            'trackName': 'Midnight City',
            'artistName': 'M83',
            'duration': 244,
            'instrumental': true,
            'plainLyrics': 'Should be ignored',
          },
          {
            'trackName': 'Midnight City',
            'artistName': 'M83',
            'duration': 243,
            'plainLyrics': 'Waiting in a car',
          },
          {
            'trackName': 'Midnight City',
            'artistName': 'M83',
            'duration': 244,
            'syncedLyrics': '[00:10.00]Waiting in a car',
          },
          {
            'trackName': 'Midnight City',
            'artistName': 'M83',
            'duration': 420,
            'syncedLyrics': '[00:10.00]Wrong extended remix',
          },
        ],
      );
      expect(best, isNotNull);
      expect(best!.synced, isTrue);
      expect(best.text, contains('Waiting in a car'));
    });
  });

  group('YtDlpPlaylistResult', () {
    test('parses valid entries and drops blank URLs', () {
      final res = YtDlpPlaylistResult.fromMap({
        'title': 'Roadtrip Mix',
        'truncated': true,
        'entries': [
          {
            'url': 'https://www.youtube.com/watch?v=abc12345678',
            'title': 'Song One',
            'artist': 'Artist One',
            'durationMs': 210000,
          },
          {
            'url': '',
            'title': 'Broken',
          },
        ],
      });
      expect(res.title, 'Roadtrip Mix');
      expect(res.truncated, isTrue);
      expect(res.entries.length, 1);
      expect(res.entries.first.title, 'Song One');
      expect(res.entries.first.durationMs, 210000);
    });
  });

  group('Duplicate detector', () {
    test('groups normalized duplicates and recommends highest quality copy', () {
      const low = LocalTrack(
        id: '1',
        title: 'Starlight (Official Video)',
        artist: 'Muse - Topic',
        album: 'Downloads',
        durationMs: 240000,
        filePath: '/music/low.mp3',
        contentUri: 'file:///music/low.mp3',
        fileName: 'low.mp3',
        folderPath: '/music',
        folderName: 'music',
        fileSizeBytes: 3800000,
        dateAddedMs: 1000,
        dateModifiedMs: 1000,
        bitrate: 128000,
      );
      const high = LocalTrack(
        id: '2',
        title: 'Starlight',
        artist: 'Muse',
        album: 'Black Holes',
        durationMs: 241000,
        filePath: '/music/high.mp3',
        contentUri: 'file:///music/high.mp3',
        fileName: 'high.mp3',
        folderPath: '/music',
        folderName: 'music',
        fileSizeBytes: 9600000,
        dateAddedMs: 2000,
        dateModifiedMs: 2000,
        bitrate: 320000,
        artworkPath: '/cache/art.jpg',
      );
      const unique = LocalTrack(
        id: '3',
        title: 'Different Track',
        artist: 'Other Artist',
        album: 'Other',
        durationMs: 180000,
        filePath: '/music/other.mp3',
        contentUri: 'file:///music/other.mp3',
        fileName: 'other.mp3',
        folderPath: '/music',
        folderName: 'music',
        fileSizeBytes: 5000000,
        dateAddedMs: 3000,
        dateModifiedMs: 3000,
        bitrate: 256000,
        artworkPath: '/cache/other.jpg',
      );

      final groups = findDuplicateGroups([low, high, unique]);
      expect(groups.length, 1);
      expect(groups.first.recommendedKeepPath, '/music/high.mp3');
      expect(groups.first.extras.map((t) => t.filePath), ['/music/low.mp3']);

      final issues = findMissingMetadataTracks([low, high, unique]);
      expect(issues.map((t) => t.filePath), ['/music/low.mp3']);
      expect(hasNoisyVideoTags(low.title), isTrue);
      expect(hasNoisyVideoTags(high.title), isFalse);
    });
  });
}
