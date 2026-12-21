# Localtify Remote Catalog API

On first launch (or anytime in **Settings → Catalog Source**), Localtify asks for the base URL of your music catalog website. It connects using standard, documented HTTP(S) endpoints — no page scraping or video-site extraction.

## 1. Search Endpoint (JSON)

Default URL:
```http
GET https://example.com/api/search?q=<query>&limit=25
```
*(You can change the base URL and search path in **Settings → Catalog Source**.)*

Accepted response formats:

### Array response
```json
[
  {
    "id": "track-001",
    "title": "Evening Rain",
    "artist": "Artist Name",
    "album": "Singles",
    "durationMs": 214000,
    "audioUrl": "https://example.com/media/evening-rain.mp3",
    "artworkUrl": "https://example.com/media/evening-rain.jpg",
    "lyricsUrl": "https://example.com/media/evening-rain.lrc",
    "format": "mp3",
    "bitrate": 320,
    "fileSizeBytes": 8560123
  }
]
```

### Wrapped response
```json
{
  "results": [ /* same track objects as above */ ]
}
```
(`tracks`, `items`, and `data` keys are also supported.)

### Optional field aliases supported
- `audioUrl` / `downloadUrl` / `url` / `streamUrl` (relative URLs like `/media/song.mp3` are resolved against your base URL)
- `artworkUrl` / `coverUrl` / `thumbnail` / `image`
- `lyricsUrl` / `lrcUrl`
- `durationMs` or `duration` / `durationSeconds` (seconds)
- `fileSizeBytes` / `size`

When the user taps **Download**, Localtify uses embedded `yt-dlp` (with FFmpeg) to download the audio as MP3 with embedded metadata & cover art into `/storage/emulated/0/Music/Localtify/`. When **Play while downloading** is enabled and `audioUrl` points directly to a supported audio file, playback streams immediately while downloading. If `lyricsUrl` is provided, it also downloads the matching `.lrc` file alongside the track.

## 2. Optional Catalog / Featured Feed

If the query is empty, Localtify requests the same search path without `q` so your server can return featured or recently added tracks.

## 3. RSS / Podcast Feed

In the **Discover → RSS Feeds** tab, you can add any standard RSS 2.0 XML feed URL (for example `https://example.com/feed.xml`) with `<enclosure url="..." type="audio/mpeg" />` items.

## 4. URL (yt-dlp)

In the **Discover → URL (yt-dlp)** tab, you can paste any URL supported by `yt-dlp` (YouTube, SoundCloud, Bandcamp, or direct `.mp3`/`.m4a`/`.flac`/`.ogg`/`.opus`/`.wav` links) to download audio straight into `Music/Localtify/`.
