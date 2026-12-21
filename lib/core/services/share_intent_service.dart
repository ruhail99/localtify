import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

class ShareIntentService {
  static const _channel = MethodChannel('com.localtify/share');

  final StreamController<String> _controller =
      StreamController<String>.broadcast();
  bool _initialized = false;

  Stream<String> get sharedUrls => _controller.stream;

  void ensureListening() {
    if (!Platform.isAndroid || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedUrl') {
        final args = call.arguments;
        if (args is Map) {
          final url = (args['url'] as String?)?.trim() ?? '';
          if (url.isNotEmpty) {
            _controller.add(url);
          }
        }
      }
    });
  }

  Future<String?> getInitialSharedUrl() async {
    if (!Platform.isAndroid) return null;
    try {
      final url = await _channel.invokeMethod<String>('getInitialSharedUrl');
      final trimmed = url?.trim();
      return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    if (_initialized) {
      _channel.setMethodCallHandler(null);
    }
    _controller.close();
  }
}
