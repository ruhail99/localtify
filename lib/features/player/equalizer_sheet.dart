import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/providers/core_providers.dart';
import 'localtify_audio_handler.dart';

Future<void> showEqualizerSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _EqualizerSheet(),
  );
}

class _EqualizerSheet extends ConsumerWidget {
  const _EqualizerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final accent = settings.accent.color;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Audio & Equalizer',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                  ),
                ),
                Switch(
                  value: settings.equalizerEnabled,
                  activeThumbColor: accent,
                  onChanged: (v) => notifier.setEqualizer(enabled: v),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              'EQ Preset',
              style: TextStyle(color: kTextSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in kEqPresets)
                  ChoiceChip(
                    label: Text(preset.name),
                    selected: settings.equalizerPreset == preset.name,
                    selectedColor: accent,
                    onSelected: (_) => notifier.setEqualizer(
                      enabled: true,
                      preset: preset.name,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Loudness Boost'),
                Text(
                  '+${settings.loudnessBoostDb.toStringAsFixed(1)} dB',
                  style: TextStyle(color: accent, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            Slider(
              value: settings.loudnessBoostDb,
              min: 0,
              max: 12,
              divisions: 24,
              activeColor: accent,
              onChanged: notifier.setLoudnessBoostDb,
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Playback Speed'),
                Text(
                  '${settings.playbackSpeed.toStringAsFixed(2)}×',
                  style: TextStyle(color: accent, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            Slider(
              value: settings.playbackSpeed,
              min: 0.5,
              max: 2.0,
              divisions: 15,
              activeColor: accent,
              onChanged: notifier.setPlaybackSpeed,
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final s in const [0.75, 1.0, 1.25, 1.5, 2.0])
                  ActionChip(
                    label: Text('$s×'),
                    onPressed: () => notifier.setPlaybackSpeed(s),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: settings.skipSilence,
              activeThumbColor: accent,
              onChanged: notifier.setSkipSilence,
              title: const Text('Skip silence'),
              subtitle: const Text(
                'Great for podcasts and voice recordings',
                style: TextStyle(color: kTextSecondary, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
