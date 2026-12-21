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
  late final TabController _tabs = TabController(length: 3, vsync: this);
  final _directUrlCtrl = TextEditingController();
  final _directTitleCtrl = TextEditingController();
  final _directArtistCtrl = TextEditingController();
  bool _playlistMode = false;
  bool _loadingPlaylist = false;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_handleTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final shared = ref.read(pendingSharedUrlProvider);
      if (shared != null && shared.isNotEmpty) {
        _consumeSharedUrl(shared);
      }
    });
  }

  @override
  void dispose() {
    _tabs.removeListener(_handleTabChanged);
    _tabs.dispose();
    _directUrlCtrl.dispose();
    _directTitleCtrl.dispose();
    _directArtistCtrl.dispose();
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

  void _consumeSharedUrl(String url) {
    ref.read(pendingSharedUrlProvider.notifier).clear();
    _directUrlCtrl.text = url;
    _directTitleCtrl.clear();
    _directArtistCtrl.clear();
    widget.onFullscreenChanged?.call(false);
    _tabs.animateTo(1);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Shared link ready in yt-dlp'),
          action: SnackBarAction(
            label: 'Download',
            onPressed: _submitDirectOrPlaylist,
          ),
        ),
      );
  }

  Future<void> _submitDirectOrPlaylist() async {
    final url = _directUrlCtrl.text.trim();
    if (!isValidHttpUrl(url)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid http:// or https:// URL')),
      );
      return;
    }

    if (_playlistMode) {
      await _loadAndPickPlaylist(url);
      return;
    }

    final uri = Uri.parse(url);
    final fileSeg = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : '';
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
      format: supportedAudioExtensions.contains(ext) ? ext.toUpperCase() : 'MP3',
      sourceLabel: uri.host,
      preferExtractedMetadata: userTitle.isEmpty && userArtist.isEmpty,
    );
    ref.read(downloadsProvider.notifier).enqueue(track);
    _directUrlCtrl.clear();
    _directTitleCtrl.clear();
    _directArtistCtrl.clear();
    _tabs.animateTo(2);
  }

  Future<void> _loadAndPickPlaylist(String url) async {
    if (_loadingPlaylist) return;
    setState(() => _loadingPlaylist = true);
    try {
      final playlist =
          await ref.read(ytDlpServiceProvider).extractPlaylist(url: url);
      if (!mounted) return;
      if (playlist.entries.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No playable items found in playlist.')),
        );
        return;
      }

      final selected = Set<int>.from(
        List<int>.generate(playlist.entries.length, (i) => i),
      );
      final confirmed = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheetState) {
            final accent = ref.read(settingsProvider).accent.color;
            return FractionallySizedBox(
              heightFactor: 0.82,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                playlist.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                '${playlist.entries.length} tracks${playlist.truncated ? ' (capped at 100)' : ''}',
                                style: const TextStyle(
                                  color: kTextSecondary,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            setSheetState(() {
                              if (selected.length == playlist.entries.length) {
                                selected.clear();
                              } else {
                                selected.addAll(
                                  List<int>.generate(
                                    playlist.entries.length,
                                    (i) => i,
                                  ),
                                );
                              }
                            });
                          },
                          child: Text(
                            selected.length == playlist.entries.length
                                ? 'None'
                                : 'All',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(),
                  Expanded(
                    child: ListView.builder(
                      itemCount: playlist.entries.length,
                      itemBuilder: (_, i) {
                        final entry = playlist.entries[i];
                        return CheckboxListTile(
                          dense: true,
                          value: selected.contains(i),
                          activeColor: accent,
                          onChanged: (checked) {
                            setSheetState(() {
                              if (checked == true) {
                                selected.add(i);
                              } else {
                                selected.remove(i);
                              }
                            });
                          },
                          title: Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            [
                              if (entry.artist.isNotEmpty) entry.artist,
                              if (entry.durationMs > 0)
                                formatDuration(
                                  Duration(milliseconds: entry.durationMs),
                                ),
                            ].join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: kTextSecondary,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: selected.isEmpty
                              ? null
                              : () => Navigator.pop(ctx, true),
                          icon: const Icon(Icons.download_rounded),
                          label: Text(
                            'Queue ${selected.length} track${selected.length == 1 ? '' : 's'}',
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );

      if (confirmed != true || selected.isEmpty || !mounted) return;
      final indices = selected.toList()..sort();
      final tracks = [
        for (final i in indices)
          RemoteTrack(
            id: playlist.entries[i].url.hashCode.abs().toString(),
            title: playlist.entries[i].title,
            artist: playlist.entries[i].artist.isNotEmpty
                ? playlist.entries[i].artist
                : Uri.parse(url).host,
            album: playlist.title,
            audioUrl: playlist.entries[i].url,
            durationMs: playlist.entries[i].durationMs,
            artworkUrl: playlist.entries[i].thumbnailUrl,
            format: 'MP3',
            sourceLabel: playlist.title,
            preferExtractedMetadata: true,
          ),
      ];
      ref
          .read(downloadsProvider.notifier)
          .enqueueAll(tracks, playWhileDownloading: false);
      _directUrlCtrl.clear();
      _directTitleCtrl.clear();
      _directArtistCtrl.clear();
      _tabs.animateTo(2);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Playlist error: ${e.toString().replaceFirst('FormatException: ', '')}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _loadingPlaylist = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(pendingSharedUrlProvider, (_, next) {
      if (next != null && next.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _consumeSharedUrl(next);
        });
      }
    });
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
          Container(
            height: topInset,
            color: kSurface,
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
          if (!_playlistMode) ...[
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
            const SizedBox(height: 12),
          ],
          Container(
            decoration: BoxDecoration(
              color: kSurfaceElevated,
              borderRadius: BorderRadius.circular(10),
            ),
            child: SwitchListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              secondary: const Icon(Icons.playlist_add_check_rounded, size: 22),
              title: const Text(
                'Download full playlist / album',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Inspect playlist URL and pick tracks to queue',
                style: TextStyle(fontSize: 11.5, color: kTextSecondary),
              ),
              value: _playlistMode,
              onChanged: (v) => setState(() => _playlistMode = v),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: _loadingPlaylist
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.black,
                      ),
                    )
                  : Icon(
                      _playlistMode
                          ? Icons.playlist_play_rounded
                          : Icons.download_rounded,
                    ),
              label: Text(
                _loadingPlaylist
                    ? 'Reading playlist...'
                    : _playlistMode
                        ? 'Load playlist & pick tracks'
                        : 'Download with yt-dlp',
              ),
              onPressed: _loadingPlaylist ? null : _submitDirectOrPlaylist,
            ),
          ),
        ],
      ),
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
                    : (task.status == DownloadStatus.failed ||
                            task.status == DownloadStatus.cancelled)
                        ? IconButton(
                            tooltip: 'Retry download',
                            icon: const Icon(
                              Icons.refresh_rounded,
                              color: Colors.redAccent,
                            ),
                            onPressed: () =>
                                ref.read(downloadsProvider.notifier).retry(task),
                          )
                        : Icon(
                            Icons.check_circle_rounded,
                            color: accent,
                          ),
              );
            },
          ),
        ),
      ],
    );
  }
}
