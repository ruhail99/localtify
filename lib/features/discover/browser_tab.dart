import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/providers/core_providers.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/catalog_setup_dialog.dart';

class BrowserTab extends ConsumerStatefulWidget {
  final ValueChanged<String> onSendUrlToYtDlp;
  final bool isChromeHidden;
  final ValueChanged<bool>? onChromeHiddenChanged;

  const BrowserTab({
    super.key,
    required this.onSendUrlToYtDlp,
    this.isChromeHidden = false,
    this.onChromeHiddenChanged,
  });

  @override
  ConsumerState<BrowserTab> createState() => _BrowserTabState();
}

class _BrowserTabState extends ConsumerState<BrowserTab>
    with AutomaticKeepAliveClientMixin {
  static const _viewType = 'com.localtify/browser_view';

  final _addressCtrl = TextEditingController();
  final _addressFocus = FocusNode();
  MethodChannel? _channel;

  String _currentUrl = '';
  String _lastConfiguredUrl = '';
  double _progress = 0;
  bool _loading = false;
  bool _canGoBack = false;
  bool _canGoForward = false;
  int _blockedCount = 0;
  bool _showScrollToTop = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _addressFocus.addListener(_handleFocusChange);
    final initial = ref.read(settingsProvider).catalogBaseUrl.trim();
    if (isValidHttpUrl(initial)) {
      _lastConfiguredUrl = initial;
      _currentUrl = initial;
      _addressCtrl.text = initial;
      _loading = true;
      _progress = 0.05;
    }
  }

  @override
  void dispose() {
    _addressFocus.removeListener(_handleFocusChange);
    _channel?.setMethodCallHandler(null);
    _addressCtrl.dispose();
    _addressFocus.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (_addressFocus.hasFocus && widget.isChromeHidden) {
      widget.onChromeHiddenChanged?.call(false);
    }
  }

  void _onPlatformViewCreated(int viewId) {
    final channel = MethodChannel('${_viewType}_$viewId');
    _channel?.setMethodCallHandler(null);
    _channel = channel;
    channel.setMethodCallHandler(_handleNativeCall);
  }

  Future<void> _handleNativeCall(MethodCall call) async {
    if (!mounted) return;
    final args = call.arguments is Map ? call.arguments as Map : const {};
    switch (call.method) {
      case 'onPageStarted':
        setState(() {
          _loading = true;
          _showScrollToTop = false;
          _applyNavArgs(args);
        });
        widget.onChromeHiddenChanged?.call(false);
      case 'onPageFinished':
        setState(() {
          _loading = false;
          _progress = 1.0;
          _applyNavArgs(args);
        });
      case 'onUrlChanged':
        setState(() {
          _applyNavArgs(args);
        });
      case 'onProgressChanged':
        final raw = (args['progress'] as num?)?.toInt() ?? 0;
        setState(() {
          _progress = (raw / 100.0).clamp(0.0, 1.0);
          _loading = raw < 100;
        });
      case 'onBlockedCountChanged':
        final count = (args['count'] as num?)?.toInt() ?? 0;
        if (count != _blockedCount) {
          setState(() => _blockedCount = count);
        }
      case 'onChromeVisibilityChanged':
        final hidden = args['hidden'] == true;
        final showTop = args['showScrollToTop'] == true;
        if (showTop != _showScrollToTop) {
          setState(() => _showScrollToTop = showTop);
        }
        if (!_addressFocus.hasFocus && isValidHttpUrl(_currentUrl)) {
          widget.onChromeHiddenChanged?.call(hidden);
        }
    }
  }

  void _applyNavArgs(Map<dynamic, dynamic> args) {
    final url = args['url'] as String?;
    if (url != null && url.isNotEmpty && url != 'about:blank') {
      _currentUrl = url;
      if (!_addressFocus.hasFocus) {
        _addressCtrl.text = url;
      }
    }
    if (args['canGoBack'] is bool) {
      _canGoBack = args['canGoBack'] as bool;
    }
    if (args['canGoForward'] is bool) {
      _canGoForward = args['canGoForward'] as bool;
    }
  }

  void _loadUrl(String raw) {
    var candidate = raw.trim();
    if (candidate.isEmpty) return;
    if (!candidate.startsWith('http://') && !candidate.startsWith('https://')) {
      candidate = 'https://$candidate';
    }
    if (!isValidHttpUrl(candidate)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid website URL')),
      );
      return;
    }
    _addressFocus.unfocus();
    final hadChannel = _channel != null;
    setState(() {
      _currentUrl = candidate;
      _addressCtrl.text = candidate;
      _loading = true;
      _progress = 0.05;
      _blockedCount = 0;
      _showScrollToTop = false;
    });
    widget.onChromeHiddenChanged?.call(false);
    if (hadChannel) {
      _channel?.invokeMethod<bool>('loadUrl', {'url': candidate});
    }
  }

  Future<void> _scrollToTopAndReveal() async {
    widget.onChromeHiddenChanged?.call(false);
    setState(() => _showScrollToTop = false);
    await _channel?.invokeMethod<bool>('scrollToTop');
  }

  Future<void> _sendCurrentUrl() async {
    var url = _currentUrl;
    try {
      final fresh = await _channel?.invokeMethod<String>('getCurrentUrl');
      if (fresh != null && isValidHttpUrl(fresh)) {
        url = fresh;
      }
    } catch (_) {}
    if (!isValidHttpUrl(url)) return;
    widget.onChromeHiddenChanged?.call(false);
    widget.onSendUrlToYtDlp(url);
  }

  Future<void> _toggleAdBlock(bool currentlyEnabled) async {
    final next = !currentlyEnabled;
    await ref.read(settingsProvider.notifier).setAdBlockEnabled(next);
    await _channel?.invokeMethod<bool>('setAdBlockEnabled', {'enabled': next});
    if (!mounted) return;
    if (!next) {
      setState(() => _blockedCount = 0);
    }
    final hasUrl = isValidHttpUrl(_currentUrl);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(next ? 'Ad blocker enabled' : 'Ad blocker disabled'),
          action: hasUrl
              ? SnackBarAction(
                  label: 'Reload',
                  onPressed: () => _channel?.invokeMethod<bool>('reload'),
                )
              : null,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final settings = ref.watch(settingsProvider);
    final accent = settings.accent.color;
    final adBlockEnabled = settings.adBlockEnabled;
    final fabFg = ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
        ? Colors.white
        : Colors.black;

    ref.listen<String>(
      settingsProvider.select((s) => s.catalogBaseUrl.trim()),
      (_, next) {
        if (next != _lastConfiguredUrl) {
          _lastConfiguredUrl = next;
          if (isValidHttpUrl(next)) {
            _loadUrl(next);
          } else if (mounted) {
            _channel?.setMethodCallHandler(null);
            _channel = null;
            setState(() {
              _currentUrl = '';
              _addressCtrl.clear();
              _loading = false;
              _canGoBack = false;
              _canGoForward = false;
              _blockedCount = 0;
              _showScrollToTop = false;
            });
            widget.onChromeHiddenChanged?.call(false);
          }
        }
      },
    );

    ref.listen<bool>(
      settingsProvider.select((s) => s.adBlockEnabled),
      (_, next) {
        _channel?.invokeMethod<bool>('setAdBlockEnabled', {'enabled': next});
      },
    );

    final hasUrl = isValidHttpUrl(_currentUrl);
    final hideBar = hasUrl && widget.isChromeHidden;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Column(
      children: [
        // Collapsible compact browser navigation bar
        ClipRect(
          child: AnimatedAlign(
            alignment: Alignment.topCenter,
            heightFactor: hideBar ? 0.0 : 1.0,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: Container(
              color: kSurface,
              padding: const EdgeInsets.fromLTRB(2, 6, 4, 6),
              child: Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back_rounded, size: 20),
                    onPressed: _canGoBack
                        ? () => _channel?.invokeMethod<bool>('goBack')
                        : null,
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Forward',
                    icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                    onPressed: _canGoForward
                        ? () => _channel?.invokeMethod<bool>('goForward')
                        : null,
                  ),
                  Expanded(
                    child: SizedBox(
                      height: 38,
                      child: TextField(
                        controller: _addressCtrl,
                        focusNode: _addressFocus,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.go,
                        style: const TextStyle(fontSize: 13),
                        onSubmitted: _loadUrl,
                        decoration: InputDecoration(
                          hintText: 'Browse website URL...',
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 0,
                          ),
                          filled: true,
                          fillColor: kSurfaceElevated,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: adBlockEnabled
                        ? (_blockedCount > 0
                            ? 'Ad blocker ON ($_blockedCount blocked)'
                            : 'Ad blocker ON')
                        : 'Ad blocker OFF',
                    onPressed: () => _toggleAdBlock(adBlockEnabled),
                    icon: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(
                          adBlockEnabled
                              ? Icons.shield_rounded
                              : Icons.shield_outlined,
                          size: 20,
                          color: adBlockEnabled ? accent : kTextMuted,
                        ),
                        if (adBlockEnabled && _blockedCount > 0)
                          Positioned(
                            right: -6,
                            top: -5,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3.5,
                                vertical: 0.5,
                              ),
                              decoration: BoxDecoration(
                                color: accent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _blockedCount > 99 ? '99+' : '$_blockedCount',
                                style: TextStyle(
                                  color: fabFg,
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w800,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: _loading ? 'Stop' : 'Reload',
                    icon: Icon(
                      _loading ? Icons.close_rounded : Icons.refresh_rounded,
                      size: 20,
                    ),
                    onPressed: !hasUrl
                        ? null
                        : () {
                            if (_loading) {
                              _channel?.invokeMethod<bool>('stopLoading');
                              setState(() => _loading = false);
                            } else {
                              _channel?.invokeMethod<bool>('reload');
                            }
                          },
                  ),
                  if (settings.hasCatalogConfigured)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Home',
                      icon: const Icon(Icons.home_outlined, size: 20),
                      onPressed: () => _loadUrl(settings.catalogBaseUrl),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (_loading)
          LinearProgressIndicator(
            value: _progress > 0 && _progress < 1 ? _progress : null,
            minHeight: 2.5,
            color: accent,
            backgroundColor: Colors.transparent,
          ),
        Expanded(
          child: hasUrl
              ? Stack(
                  children: [
                    if (Platform.isAndroid)
                      AndroidView(
                        viewType: _viewType,
                        creationParams: <String, dynamic>{
                          'initialUrl': _currentUrl,
                          'adBlockEnabled': adBlockEnabled,
                          'backgroundColor': kBackground.toARGB32(),
                        },
                        creationParamsCodec: const StandardMessageCodec(),
                        onPlatformViewCreated: _onPlatformViewCreated,
                        gestureRecognizers: const {
                          Factory<OneSequenceGestureRecognizer>(
                            EagerGestureRecognizer.new,
                          ),
                        },
                      )
                    else
                      const Center(
                        child: Text(
                          'In-app browser is available on Android.',
                          style: TextStyle(color: kTextSecondary),
                        ),
                      ),
                    Positioned(
                      right: 16,
                      bottom: 16 + bottomInset,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (_showScrollToTop || hideBar)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: FloatingActionButton.small(
                                heroTag: 'browser_scroll_top_fab',
                                tooltip: 'Back to top & show bars',
                                backgroundColor:
                                    kSurfaceElevated.withValues(alpha: 0.92),
                                foregroundColor: kTextPrimary,
                                onPressed: _scrollToTopAndReveal,
                                child: const Icon(
                                  Icons.keyboard_arrow_up_rounded,
                                ),
                              ),
                            ),
                          FloatingActionButton.extended(
                            heroTag: 'browser_send_ytdlp_fab',
                            backgroundColor: accent,
                            foregroundColor: fabFg,
                            onPressed: _sendCurrentUrl,
                            icon: const Icon(Icons.download_rounded),
                            label: const Text(
                              'Copy to yt-dlp',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : Center(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(28, 28, 28, 28 + bottomInset),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.language_rounded,
                          size: 56,
                          color: accent.withValues(alpha: 0.8),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Browse any site to grab links',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Type a URL above or set a default website. Tap the floating download button on any page to copy its link straight into yt-dlp.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: kTextSecondary, fontSize: 13),
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: () => showCatalogSetupDialog(context, ref),
                          icon: const Icon(Icons.link_rounded),
                          label: const Text('Set default website'),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
