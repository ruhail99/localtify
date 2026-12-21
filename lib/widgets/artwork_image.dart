import 'dart:io';

import 'package:flutter/material.dart';

class ArtworkImage extends StatelessWidget {
  final String? filePath;
  final String? networkUrl;
  final double size;
  final double borderRadius;
  final IconData fallbackIcon;
  final String? seed;

  const ArtworkImage({
    super.key,
    this.filePath,
    this.networkUrl,
    this.size = 52,
    this.borderRadius = 6,
    this.fallbackIcon = Icons.music_note_rounded,
    this.seed,
  });

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (filePath != null && filePath!.isNotEmpty && File(filePath!).existsSync()) {
      child = Image.file(
        File(filePath!),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 2.5).round().clamp(96, 900),
        errorBuilder: (_, _, _) => _fallback(),
      );
    } else if (networkUrl != null && networkUrl!.startsWith('http')) {
      child = Image.network(
        networkUrl!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(),
      );
    } else {
      child = _fallback();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(width: size, height: size, child: child),
    );
  }

  Widget _fallback() {
    final hash = (seed ?? filePath ?? networkUrl ?? 'localtify').hashCode.abs();
    final hue1 = (hash % 360).toDouble();
    final hue2 = ((hash + 48) % 360).toDouble();
    final c1 = HSLColor.fromAHSL(1, hue1, 0.45, 0.28).toColor();
    final c2 = HSLColor.fromAHSL(1, hue2, 0.55, 0.16).toColor();
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c1, c2],
        ),
      ),
      child: Icon(
        fallbackIcon,
        color: Colors.white70,
        size: (size * 0.44).clamp(16, 84),
      ),
    );
  }
}
