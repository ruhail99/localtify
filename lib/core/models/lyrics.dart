class LyricLine {
  final Duration? timestamp;
  final String text;

  const LyricLine({this.timestamp, required this.text});

  bool get isSynced => timestamp != null;
}

class LyricsDocument {
  final List<LyricLine> lines;
  final bool isSynced;
  final String rawText;
  final String? sourcePath;

  const LyricsDocument({
    required this.lines,
    required this.isSynced,
    required this.rawText,
    this.sourcePath,
  });

  bool get isEmpty => lines.isEmpty;

  int activeIndexAt(Duration position) {
    if (!isSynced || lines.isEmpty) return -1;
    var active = -1;
    for (var i = 0; i < lines.length; i++) {
      final ts = lines[i].timestamp;
      if (ts != null && position >= ts) {
        active = i;
      } else if (ts != null && position < ts) {
        break;
      }
    }
    return active;
  }

  static final _timeTagRegex = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');
  static final _metaTagRegex = RegExp(r'^\[(ar|ti|al|by|offset|length|re|ve):.*\]$', caseSensitive: false);

  static LyricsDocument parse(String raw, {String? sourcePath}) {
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final synced = <LyricLine>[];
    final plain = <LyricLine>[];

    for (final rawLine in normalized.split('\n')) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;
      if (_metaTagRegex.hasMatch(trimmed)) continue;

      final matches = _timeTagRegex.allMatches(trimmed).toList();
      if (matches.isNotEmpty) {
        final lyricText = trimmed.replaceAll(_timeTagRegex, '').trim();
        for (final match in matches) {
          final minutes = int.tryParse(match.group(1) ?? '0') ?? 0;
          final seconds = int.tryParse(match.group(2) ?? '0') ?? 0;
          final fracRaw = match.group(3) ?? '0';
          final millis = fracRaw.length == 1
              ? (int.tryParse(fracRaw) ?? 0) * 100
              : fracRaw.length == 2
                  ? (int.tryParse(fracRaw) ?? 0) * 10
                  : (int.tryParse(fracRaw) ?? 0);
          synced.add(
            LyricLine(
              timestamp: Duration(
                minutes: minutes,
                seconds: seconds,
                milliseconds: millis,
              ),
              text: lyricText.isEmpty ? '♪' : lyricText,
            ),
          );
        }
      } else {
        plain.add(LyricLine(text: trimmed));
      }
    }

    if (synced.isNotEmpty) {
      synced.sort(
        (a, b) => (a.timestamp ?? Duration.zero).compareTo(b.timestamp ?? Duration.zero),
      );
      return LyricsDocument(
        lines: synced,
        isSynced: true,
        rawText: normalized,
        sourcePath: sourcePath,
      );
    }

    return LyricsDocument(
      lines: plain,
      isSynced: false,
      rawText: normalized,
      sourcePath: sourcePath,
    );
  }
}
