# Localtify

A local-first, Spotify-inspired Android music player built with **Flutter** and **Kotlin**. Localtify plays audio files straight from a plain folder on your phone (`Music/Localtify/`), keeps everything accessible to any file explorer, and bundles an on-device `yt-dlp` + `ffmpeg` downloader, an ad-blocking in-app browser, synced lyrics, and library maintenance tools — with no accounts or cloud lock-in.

## Features

### Playback & Spotify-Inspired UI
- **Plain folder library** — scans `Music/Localtify/` (plus optional extra folders or all device music) and supports MP3, M4A, AAC, FLAC, OGG, OPUS, WAV, and more.
- **Modern dark UI** — Home (filter pills, quick-access grid, artist mixes, circular artists), Search (category tiles, browse by artist, genres), Your Library (Songs, Playlists, Artists, Albums, Folders), artwork-tinted Now Playing screen, and Mini Player.
- **Multi-artist categorization** — automatically splits collaborations (`,`, `;`, `/`, `&`, `x`, `feat./ft.`) and strips `- Topic` suffixes so songs appear under each artist.
- **Audio & playback controls** — 5-band equalizer presets, loudness boost, playback speed, skip silence, shuffle/repeat, queue persistence, sleep timer, and lock-screen / media capsule notifications.
- **Clean background lifecycle** — stops playback, saves queue position, dismisses notifications, and closes cleanly when swiped away from Recents.

### Downloader & In-App Browser
- **On-device `yt-dlp` + `ffmpeg` downloader** — extracts audio to MP3 with embedded metadata and cover art (falls back to thumbnail/iTunes artwork lookup), serialized download queue, retry support, and in-app `yt-dlp` updates.
- **Live download notifications** — shows real-time percentage, ETA, playlist progress (e.g. `2/5`), completion summary, and a **Cancel** button right in the notification shade.
- **Optional playlist/album downloading** — inspects playlist URLs and lets you choose which tracks to queue (up to 100 entries).
- **Share-to-Localtify** — share any link from YouTube, Chrome, or other apps directly into Localtify's `yt-dlp` tab.
- **Ad-blocking WebView browser** — native Android `WebView` with a bundled host-based ad blocker (toggle + live blocked counter), popup blocking, fullscreen scroll with a pinned top URL bar, scroll-to-top button, and a floating **Copy to yt-dlp** button.

### Lyrics, Tags & Library Maintenance
- **Synced `.lrc` lyrics** — live inline lyric preview on Now Playing, seekable full lyrics sheet, manual `.lrc` import/edit, and automatic/on-demand fetching from **LRCLIB**.
- **Built-in tag editor** — edits Title, Artist, Album, and Genre directly in MP3 ID3v2.3/v2.4 frames (Unicode-safe and preserves embedded artwork), with a SQLite override fallback for non-MP3 or read-only files and a one-tap noisy tag cleaner (`(Official Video)`, `[Lyrics]`, etc.).
- **Batch cover art & lyrics fetch** — backfill missing artwork and `.lrc` lyrics across your entire library with live progress and cancel support.
- **Duplicate detector & cleanup** — finds duplicate tracks (by exact size/duration or normalized title + artist), recommends the best copy to keep (bitrate, art, size, plays), and lists tracks missing tags or artwork.
- **Playlists, stats & backups** — Liked Songs, custom playlists, `.m3u8` import/export, play counts & listen time stats, and full ZIP export/import backups.

## Tech Stack
- **Flutter / Dart** (`riverpod`, `just_audio`, `audio_service`, `sqflite`, `dio`)
- **Native Android / Kotlin** (`MediaStore`, `MediaMetadataRetriever`, custom ID3v2 writer, native `WebView` `PlatformView`, `NotificationCompat`, `youtubedl-android` + `ffmpeg`)
- **Targets:** Android 7.0+ (`minSdk 24`, `targetSdk 36`), ARM builds (`arm64-v8a`, `armeabi-v7a`)

## Build (ARM Release APK)
```bash
flutter pub get
flutter build apk --release --target-platform android-arm,android-arm64
```

## Disclaimer
Localtify is intended for managing and playing audio you own or have permission to download. Please respect copyright laws and the terms of service of any website you use.

## License
Copyright © 2026 Saiyed Ruhail Ali.

Licensed under the **GNU General Public License v3.0 (GPL-3.0)** — see [LICENSE](LICENSE) for the full text. This matches the GPL-3.0 license of the bundled [`youtubedl-android`](https://github.com/junkfood02/youtubedl-android) library.
