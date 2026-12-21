import 'package:flutter/material.dart';

enum AccentPreset {
  spotifyGreen('Spotify Green', Color(0xFF1DB954)),
  electricBlue('Electric Blue', Color(0xFF2D9CFF)),
  sunsetCoral('Sunset Coral', Color(0xFFFF5E5B)),
  royalViolet('Royal Violet', Color(0xFF9B6DFF)),
  warmAmber('Warm Amber', Color(0xFFFFB020));

  final String label;
  final Color color;
  const AccentPreset(this.label, this.color);

  static AccentPreset fromName(String? value) {
    return AccentPreset.values.firstWhere(
      (p) => p.name == value,
      orElse: () => AccentPreset.spotifyGreen,
    );
  }
}

enum LibrarySortOrder {
  dateAdded('Date added'),
  title('Title (A–Z)'),
  artist('Artist'),
  album('Album'),
  duration('Duration'),
  mostPlayed('Most played');

  final String label;
  const LibrarySortOrder(this.label);

  static LibrarySortOrder fromName(String? value) {
    return LibrarySortOrder.values.firstWhere(
      (s) => s.name == value,
      orElse: () => LibrarySortOrder.dateAdded,
    );
  }
}

class AppSettings {
  static const defaultCatalogBaseUrl = '';
  static const defaultCatalogSearchPath = '/api/search';

  final bool isHydrated;
  final bool catalogOnboardingDone;
  final AccentPreset accent;
  final String catalogBaseUrl;
  final String catalogSearchPath;
  final bool playWhileDownloading;
  final bool includeAllDeviceMusic;
  final List<String> extraFolders;
  final bool skipSilence;
  final double playbackSpeed;
  final bool equalizerEnabled;
  final String equalizerPreset;
  final double loudnessBoostDb;
  final LibrarySortOrder sortOrder;
  final bool libraryGridView;
  final bool autoDownloadLyrics;
  final bool adBlockEnabled;

  const AppSettings({
    this.isHydrated = false,
    this.catalogOnboardingDone = false,
    this.accent = AccentPreset.spotifyGreen,
    this.catalogBaseUrl = defaultCatalogBaseUrl,
    this.catalogSearchPath = defaultCatalogSearchPath,
    this.playWhileDownloading = true,
    this.includeAllDeviceMusic = false,
    this.extraFolders = const [],
    this.skipSilence = false,
    this.playbackSpeed = 1.0,
    this.equalizerEnabled = false,
    this.equalizerPreset = 'Flat',
    this.loudnessBoostDb = 0.0,
    this.sortOrder = LibrarySortOrder.dateAdded,
    this.libraryGridView = false,
    this.autoDownloadLyrics = true,
    this.adBlockEnabled = true,
  });

  bool get hasCatalogConfigured {
    final trimmed = catalogBaseUrl.trim();
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  String get catalogHostLabel {
    if (!hasCatalogConfigured) return 'Browser';
    final uri = Uri.tryParse(catalogBaseUrl.trim());
    return uri?.host.isNotEmpty == true ? uri!.host : 'Browser';
  }

  String get resolvedSearchEndpoint {
    final base = catalogBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) return '';
    final path = catalogSearchPath.trim().startsWith('/')
        ? catalogSearchPath.trim()
        : '/${catalogSearchPath.trim()}';
    return '$base$path';
  }

  AppSettings copyWith({
    bool? isHydrated,
    bool? catalogOnboardingDone,
    AccentPreset? accent,
    String? catalogBaseUrl,
    String? catalogSearchPath,
    bool? playWhileDownloading,
    bool? includeAllDeviceMusic,
    List<String>? extraFolders,
    bool? skipSilence,
    double? playbackSpeed,
    bool? equalizerEnabled,
    String? equalizerPreset,
    double? loudnessBoostDb,
    LibrarySortOrder? sortOrder,
    bool? libraryGridView,
    bool? autoDownloadLyrics,
    bool? adBlockEnabled,
  }) {
    return AppSettings(
      isHydrated: isHydrated ?? this.isHydrated,
      catalogOnboardingDone:
          catalogOnboardingDone ?? this.catalogOnboardingDone,
      accent: accent ?? this.accent,
      catalogBaseUrl: catalogBaseUrl ?? this.catalogBaseUrl,
      catalogSearchPath: catalogSearchPath ?? this.catalogSearchPath,
      playWhileDownloading: playWhileDownloading ?? this.playWhileDownloading,
      includeAllDeviceMusic: includeAllDeviceMusic ?? this.includeAllDeviceMusic,
      extraFolders: extraFolders ?? this.extraFolders,
      skipSilence: skipSilence ?? this.skipSilence,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      equalizerEnabled: equalizerEnabled ?? this.equalizerEnabled,
      equalizerPreset: equalizerPreset ?? this.equalizerPreset,
      loudnessBoostDb: loudnessBoostDb ?? this.loudnessBoostDb,
      sortOrder: sortOrder ?? this.sortOrder,
      libraryGridView: libraryGridView ?? this.libraryGridView,
      autoDownloadLyrics: autoDownloadLyrics ?? this.autoDownloadLyrics,
      adBlockEnabled: adBlockEnabled ?? this.adBlockEnabled,
    );
  }
}
