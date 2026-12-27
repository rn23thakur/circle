// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/captions/caption.dart';
import 'package:fluffychat/circle/captions/caption_languages.dart';
import 'package:fluffychat/circle/captions/live_captions.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

const String _languageKey = 'circle.caption_language';

/// Turns captions on in the language used last time.
class CaptionButton extends StatelessWidget {
  final LiveCaptions captions;
  final ButtonStyle style;
  final ButtonStyle activeStyle;

  const CaptionButton({
    required this.captions,
    required this.style,
    required this.activeStyle,
    super.key,
  });

  void _toggle(BuildContext context) {
    if (captions.language != null) return captions.read(null);
    final saved = AppSettings.store.getString(_languageKey);
    captions.read(
      captionLanguages.containsKey(saved)
          ? saved
          : defaultCaptionLanguage(Localizations.localeOf(context)),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: captions,
    builder: (context, _) {
      final isOn = captions.language != null;
      return IconButton(
        tooltip: isOn
            ? L10n.of(context).turnOffCaptions
            : L10n.of(context).turnOnCaptions,
        style: isOn ? activeStyle : style,
        onPressed: () => _toggle(context),
        icon: Icon(
          isOn ? Icons.closed_caption : Icons.closed_caption_outlined,
        ),
      );
    },
  );
}

/// What others say, above the buttons of the call.
class CaptionView extends StatelessWidget {
  final LiveCaptions captions;
  final Room room;

  const CaptionView({required this.captions, required this.room, super.key});

  void _setLanguage(String language) {
    AppSettings.store.setString(_languageKey, language);
    captions.read(language);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: captions,
    builder: (context, _) {
      final l10n = L10n.of(context);
      final theme = Theme.of(context);
      final language = captions.language;
      if (language == null && !captions.isRead) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Material(
            color: theme.colorScheme.surface.withAlpha(230),
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  if (language != null) ...[
                    _LanguageMenu(language: language, onSelected: _setLanguage),
                    if (captions.isUnavailable)
                      Text(l10n.captionsUnavailable)
                    else if (captions.captions.isEmpty)
                      Text(
                        l10n.captionsWaiting,
                        style: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    for (final caption in captions.captions)
                      _CaptionLine(
                        caption: caption,
                        language: language,
                        name: room
                            .unsafeGetUserFromMemoryOrFallback(caption.userId)
                            .calcDisplayname(),
                      ),
                  ],
                  if (captions.isRead)
                    Text(
                      l10n.captionsNotice,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _LanguageMenu extends StatelessWidget {
  final String language;
  final void Function(String language) onSelected;

  const _LanguageMenu({required this.language, required this.onSelected});

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: L10n.of(context).captionLanguage,
    initialValue: language,
    onSelected: onSelected,
    itemBuilder: (context) => [
      for (final MapEntry(key: code, value: name) in captionLanguages.entries)
        PopupMenuItem(value: code, child: Text(name)),
    ],
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        const Icon(Icons.translate_outlined, size: 18),
        Text(captionLanguages[language] ?? language),
        const Icon(Icons.arrow_drop_down_outlined, size: 18),
      ],
    ),
  );
}

class _CaptionLine extends StatelessWidget {
  final Caption caption;
  final String language;
  final String name;

  const _CaptionLine({
    required this.caption,
    required this.language,
    required this.name,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final translation = caption.translationTo(language);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: theme.textTheme.labelMedium?.copyWith(color: muted),
        ),
        Text(
          translation ?? caption.text,
          style: theme.textTheme.titleMedium,
        ),
        if (translation != null)
          Text(
            caption.text,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
      ],
    );
  }
}
