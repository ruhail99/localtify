import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Fast pure-Dart dominant color extractor using a 24x24 downsampled frame.
class ColorExtractor {
  static final _cache = <String, Color>{};

  static Future<Color?> dominantColorFromFile(String? artworkPath) async {
    if (artworkPath == null || artworkPath.isEmpty) return null;
    if (_cache.containsKey(artworkPath)) return _cache[artworkPath];

    try {
      final file = File(artworkPath);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 24,
        targetHeight: 24,
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      if (byteData == null) return null;

      var bestScore = -1.0;
      Color? bestColor;
      double sumR = 0, sumG = 0, sumB = 0;
      var count = 0;

      for (var i = 0; i < byteData.lengthInBytes; i += 4) {
        final r = byteData.getUint8(i);
        final g = byteData.getUint8(i + 1);
        final b = byteData.getUint8(i + 2);
        final a = byteData.getUint8(i + 3);
        if (a < 200) continue;

        final c = Color.fromARGB(255, r, g, b);
        final hsl = HSLColor.fromColor(c);
        sumR += r;
        sumG += g;
        sumB += b;
        count++;

        // Prefer rich mid-tone colors (Spotify-style backdrop tint).
        if (hsl.lightness > 0.14 && hsl.lightness < 0.78) {
          final score = hsl.saturation * (1.0 - (hsl.lightness - 0.45).abs());
          if (score > bestScore) {
            bestScore = score;
            bestColor = hsl
                .withLightness(hsl.lightness.clamp(0.24, 0.46))
                .withSaturation(hsl.saturation.clamp(0.28, 0.78))
                .toColor();
          }
        }
      }

      Color result;
      if (bestColor != null) {
        result = bestColor;
      } else if (count > 0) {
        final avg = Color.fromARGB(
          255,
          (sumR / count).round(),
          (sumG / count).round(),
          (sumB / count).round(),
        );
        final hsl = HSLColor.fromColor(avg);
        result = hsl
            .withLightness(hsl.lightness.clamp(0.2, 0.4))
            .withSaturation(hsl.saturation.clamp(0.15, 0.5))
            .toColor();
      } else {
        return null;
      }

      _cache[artworkPath] = result;
      return result;
    } catch (_) {
      return null;
    }
  }
}
