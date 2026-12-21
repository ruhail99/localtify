import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/models/remote_track.dart';
import '../../core/providers/core_providers.dart';
import '../../core/providers/download_providers.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/artwork_image.dart';
import '../settings/settings_screen.dart';
import 'browser_tab.dart';

class DiscoverScreen extends ConsumerStatefulWidget {
  final bool isFullscreen;
  final ValueChanged<bool>? onFullscreenChanged;

  const DiscoverScreen({
    super.key,
    this.isFullscreen = false,
    this.onFullscreenChanged,
  });

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this);
  final _directUrlCtrl = TextEditingController();
  final _directTitleCtrl = TextEditingController();
  final _directArtistCtrl = TextEditingController();
  final _rssUrlCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_handleTabChanged);
  }

  @override
  void dispose() {
    _tabs.removeListener(_handleTabChanged);
    _tabs.dispose();
    _directUrlCtrl.dispose();
    _directTitleCtrl.dispose();
    _directArtistCtrl.dispose();
    _rssUrlCtrl.dispose();
    super.dispose();
  }

  void _handleTabChanged() {
    if (_tabs.index != 0 && widget.isFullscreen) {
      widget.onFullscreenChanged?.call(false);
    }
  }

  void _setBrowserFullscreen(bool hidden) {
    final next = hidden && _tabs.index == 0;
    if (next != widget.isFullscreen) {
      widget.onFullscreenChanged?.call(next);
    }
  }

  void _sendUrlToYtDlp(String url) {
    _directUrlCtrl.text = url;
    _directTitleCtrl.clear();
    _directArtistCtrl.clear();
    widget.onFullscreenChanged?.call(false);
    _tabs.animateTo(1);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Link copied to yt-dlp tab')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final downloads = ref.watch(downloadsProvider);
    final activeCount = downloads
        .where(
          (d) =>
              d.status == DownloadStatus.downloading ||
              d.status == DownloadStatus.saving,
        )
        .length;
    final host = settings.catalogHostLabel;
    final topInset = MediaQuery.paddingOf(context).top;
    final hideChrome = widget.isFullscreen;

    return Scaffold(
      body: Column(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            height: topInset,
            color: hideChrome ? kBackground : kSurface,
          ),
          ClipRect(
            child: AnimatedAlign(
              alignment: Alignment.topCenter,
              heightFactor: hideChrome ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: Container(
                color: kSurface,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: kToolbarHeight,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 16, right: 4),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Discover & Import',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Settings',
                              icon: const Icon(Icons.tune_rounded),
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => const SettingsScreen(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TabBar(
                        controller: _tabs,
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        indicatorColor: settings.accent.color,
                        labelColor: settings.accent.color,
                        unselectedLabelColor: kTextSecondary,
                        tabs: [
                          Tab(text: host),
                          const Tab(text: 'yt-dlp'),
                          const Tab(text: 'RSS'),
                          Tab(
                            text: activeCount > 0
                                ? 'Queue ($activeCount)'
                                : 'Queue',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                BrowserTab(
                  onSendUrlToYtDlp: _sendUrlToYtDlp,
                  isChromeHidden: hideChrome,
                  onChromeHiddenChanged: _setBrowserFullscreen,
                ),
                _buildDirectUrlTab(settings.accent.color),
                _buildRssTab(settings.accent.color),
                _buildDownloadsQueueTab(settings.accent.color, downloads),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDirectUrlTab(Color accent) {
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottomPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Download URL via yt-dlp',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          const Text(
            'Paste any URL supported by yt-dlp (YouTube, SoundCloud, Bandcamp, direct audio links, etc.). Audio is extracted as MP3 with metadata & cover art into Music/Localtify/.',
            style: TextStyle(color: kTextSecondary, fontSize: 13),
          ),
          const SizedBox(height: 16),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _directUrlCtrl,
            builder: (_, value, _) => TextField(
              controller: _directUrlCtrl,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: 'Media or audio URL (https://...)',
                hintText: 'https://www.youtube.com/watch?v=... or .mp3 link',
                prefixIcon: const Icon(Icons.link_rounded),
                suffixIcon: value.text.isEmpty
                    ? IconButton(
                        tooltip: 'Paste URL',
                        icon: const Icon(Icons.content_paste_rounded),
                        onPressed: () async {
                          final data = await Clipboard.getData('text/plain');
                          final pasted = data?.text?.trim() ?? '';
                          if (pasted.isNotEmpty) {
                            _directUrlCtrl.text = pasted;
                          }
                        },
                      )
                    : IconButton(
                        tooltip: 'Clear URL',
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () => _directUrlCtrl.clear(),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _directTitleCtrl,
            decoration: const InputDecoration(
              labelText: 'Title (optional)',
              hintText: 'Auto-detected by yt-dlp if empty',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _directArtistCtrl,
            decoration: const InputDecoration(
              labelText: 'Artist (optional)',
              hintText: 'Auto-detected by yt-dlp if empty',
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: const Icon(Icons.download_rounded),
              label: const Text('Download with yt-dlp'),
              onPressed: () {
                final url = _directUrlCtrl.text.trim();
                if (!isValidHttpUrl(url)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Enter a valid http:// or https:// URL'),
                    ),
                  );
                  return;
                }
                final uri = Uri.parse(url);
                final fileSeg = uri.pathSegments.isNotEmpty
                    ? uri.pathSegments.last
                    : '';
                final userTitle = _directTitleCtrl.text.trim();
                final userArtist = _directArtistCtrl.text.trim();
                final fallbackTitle = isDirectAudioUrl(url)
                    ? fileSeg.replaceAll(RegExp(r'\.[^.]+$'), '')
                    : uri.host;
                final ext = extensionOfFile(fileSeg);
                final track = RemoteTrack(
                  id: url.hashCode.abs().toString(),
                  title: userTitle.isNotEmpty
                      ? userTitle
                      : (fallbackTitle.isEmpty ? 'Downloaded Track' : fallbackTitle),
                  artist: userArtist.isNotEmpty ? userArtist : uri.host,
                  album: 'yt-dlp Downloads',
                  audioUrl: url,
                  format: supportedAudioExtensions.contains(ext)
                      ? ext.toUpperCase()
                      : 'MP3',
                  sourceLabel: uri.host,
                  preferExtractedMetadata: userTitle.isEmpty && userArtist.isEmpty,
                );
                ref.read(downloadsProvider.notifier).enqueue(track);
                _directUrlCtrl.clear();
                _directTitleCtrl.clear();
                _directArtistCtrl.clear();
                _tabs.animateTo(3);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRssTab(Color accent) {
    final feedsAsync = ref.watch(rssFeedsProvider);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _rssUrlCtrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    hintText: 'https://example.com/feed.xml',
                    prefixIcon: Icon(Icons.rss_feed_rounded),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                ),
                onPressed: () async {
                  final url = _rssUrlCtrl.text.trim();
                  if (!isValidHttpUrl(url)) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Enter a valid RSS feed URL')),
                    );
                    return;
                  }
                  try {
                    await ref.read(rssFeedsProvider.notifier).addFeed(url);
                    _rssUrlCtrl.clear();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('RSS feed added')),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Failed to add RSS feed: $e')),
                      );
                    }
                  }
                },
                child: const Text('Add'),
              ),
            ],
          ),
        ),
        Expanded(
          child: feedsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (feeds) {
              if (feeds.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'Add any podcast or audio RSS XML feed to browse and download episodes straight into Music/Localtify/.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kTextSecondary),
                    ),
                  ),
                );
              }
              return ListView.builder(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom + 24,
                ),
                itemCount: feeds.length,
                itemBuilder: (_, i) {
                  final feed = feeds[i];
                  return ListTile(
                    leading: ArtworkImage(
                      networkUrl: feed.artworkUrl,
                      size: 48,
                      fallbackIcon: Icons.rss_feed_rounded,
                      seed: feed.title,
                    ),
                    title: Text(feed.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(feed.url, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () =>
                          ref.read(rssFeedsProvider.notifier).removeFeed(feed.id),
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => _RssEpisodesScreen(feed: feed),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildDownloadsQueueTab(Color accent, List<DownloadTask> downloads) {
    if (downloads.isEmpty) {
      return const Center(
        child: Text(
          'No downloads yet.',
          style: TextStyle(color: kTextSecondary),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
          child: Row(
            children: [
              Text(
                '${downloads.length} items',
                style: const TextStyle(color: kTextSecondary),
              ),
              const Spacer(),
              TextButton(
                onPressed: () =>
                    ref.read(downloadsProvider.notifier).clearFinished(),
                child: const Text('Clear finished'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 24,
            ),
            itemCount: downloads.length,
            itemBuilder: (_, i) {
              final task = downloads[i];
              final statusLabel = switch (task.status) {
                DownloadStatus.queued => 'Queued',
                DownloadStatus.downloading => task.progress > 0
                    ? '${(task.progress * 100).round()}%'
                        '${task.etaSeconds > 0 ? ' • ETA ${formatDuration(Duration(seconds: task.etaSeconds))}' : ''}'
                    : (task.statusMessage ?? 'Downloading via yt-dlp...'),
                DownloadStatus.saving => 'Saving to Music/Localtify/...',
                DownloadStatus.completed => 'Saved to Music/Localtify/',
                DownloadStatus.failed => task.errorMessage ?? 'Failed',
                DownloadStatus.cancelled => 'Cancelled',
              };

              return ListTile(
                leading: ArtworkImage(
                  networkUrl: task.track.artworkUrl,
                  size: 46,
                  seed: task.track.title,
                ),
                title: Text(
                  task.track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      statusLabel,
                      maxLines: task.status == DownloadStatus.failed ? 3 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: task.status == DownloadStatus.failed
                            ? Colors.redAccent
                            : kTextSecondary,
                      ),
                    ),
                    if (task.status == DownloadStatus.downloading ||
                        task.status == DownloadStatus.saving)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: LinearProgressIndicator(
                          value: task.progress > 0 ? task.progress : null,
                          color: accent,
                        ),
                      ),
                  ],
                ),
                trailing: task.status == DownloadStatus.downloading ||
                        task.status == DownloadStatus.queued
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () =>
                            ref.read(downloadsProvider.notifier).cancel(task.id),
                      )
                    : Icon(
                        task.status == DownloadStatus.completed
                            ? Icons.check_circle_rounded
                            : task.status == DownloadStatus.cancelled
                                ? Icons.cancel_outlined
                                : Icons.error_outline_rounded,
                        color: task.status == DownloadStatus.completed
                            ? accent
                            : task.status == DownloadStatus.cancelled
                                ? kTextMuted
                                : Colors.redAccent,
                      ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _RemoteTrackTile extends StatelessWidget {
  final RemoteTrack track;
  final VoidCallback onPreview;
  final VoidCallback onDownload;

  const _RemoteTrackTile({
    required this.track,
    required this.onPreview,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    final badges = [
      track.format,
      if (track.bitrateKbps > 0) '${track.bitrateKbps} kbps',
      if (track.durationMs > 0) formatDuration(track.duration),
      if (track.fileSizeBytes > 0) formatBytes(track.fileSizeBytes),
    ].join(' • ');

    return ListTile(
      leading: ArtworkImage(
        networkUrl: track.artworkUrl,
        size: 50,
        seed: track.title + track.artist,
      ),
      title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${track.artist}\n$badges',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, color: kTextSecondary),
      ),
      isThreeLine: true,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Preview stream',
            icon: const Icon(Icons.play_circle_outline_rounded),
            onPressed: onPreview,
          ),
          IconButton(
            tooltip: 'Play & download to Music/Localtify/',
            icon: const Icon(Icons.download_rounded),
            onPressed: onDownload,
          ),
        ],
      ),
    );
  }
}

class _RssEpisodesScreen extends ConsumerWidget {
  final RssFeedSource feed;
  const _RssEpisodesScreen({required this.feed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(feed.title)),
      body: FutureBuilder(
        future: ref.read(catalogServiceProvider).fetchRssFeed(feed.url),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Error loading feed: ${snapshot.error}'),
              ),
            );
          }
          final episodes = snapshot.data?.episodes ?? const <RemoteTrack>[];
          if (episodes.isEmpty) {
            return const Center(child: Text('No audio episodes in this feed.'));
          }
          return ListView.builder(
            itemCount: episodes.length,
            itemBuilder: (_, i) => _RemoteTrackTile(
              track: episodes[i],
              onPreview: () =>
                  ref.read(audioHandlerProvider).playPreview(episodes[i]),
              onDownload: () {
                ref.read(downloadsProvider.notifier).enqueue(episodes[i]);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Downloading "${episodes[i].title}"')),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
