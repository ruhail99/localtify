import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/theme.dart';
import '../core/models/app_settings.dart';
import '../core/providers/core_providers.dart';
import '../core/utils/formatters.dart';

Future<void> showCatalogSetupDialog(
  BuildContext context,
  WidgetRef ref, {
  bool isFirstLaunch = false,
}) async {
  final settings = ref.read(settingsProvider);
  final baseCtrl = TextEditingController(text: settings.catalogBaseUrl);
  String? errorText;

  await showDialog<void>(
    context: context,
    barrierDismissible: !isFirstLaunch,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(
          isFirstLaunch ? 'Welcome to Localtify' : 'Default Browser URL',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isFirstLaunch
                    ? 'Enter a music website URL to open in the built-in browser and grab links for yt-dlp. You can skip this and use Localtify purely as an offline MP3 player (or change it later in Settings).'
                    : 'Set the home website URL opened in the Discover browser tab.',
                style: const TextStyle(color: kTextSecondary, fontSize: 13),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: baseCtrl,
                autofocus: isFirstLaunch,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: 'Website URL',
                  hintText: 'https://example.com',
                  errorText: errorText,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              if (isFirstLaunch) {
                await ref.read(settingsProvider.notifier).skipCatalogOnboarding();
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(isFirstLaunch ? 'Skip for now' : 'Cancel'),
          ),
          if (!isFirstLaunch && settings.catalogBaseUrl.isNotEmpty)
            TextButton(
              onPressed: () async {
                await ref.read(settingsProvider.notifier).setCatalogSource(
                      baseUrl: '',
                      searchPath: AppSettings.defaultCatalogSearchPath,
                    );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Clear'),
            ),
          FilledButton(
            onPressed: () async {
              var rawUrl = baseCtrl.text.trim();
              if (rawUrl.isNotEmpty &&
                  !rawUrl.startsWith('http://') &&
                  !rawUrl.startsWith('https://')) {
                rawUrl = 'https://$rawUrl';
              }
              if (!isValidHttpUrl(rawUrl)) {
                setState(() {
                  errorText = 'Enter a valid website URL (e.g. https://example.com)';
                });
                return;
              }
              await ref.read(settingsProvider.notifier).setCatalogSource(
                    baseUrl: rawUrl,
                    searchPath: settings.catalogSearchPath,
                  );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );

  baseCtrl.dispose();
}
