// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/languages/circle_language.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Lets the user choose the language of the app and of incoming messages.
/// Before signing in there is no [client].
Future<void> showLanguageDialog(BuildContext context, {Client? client}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _LanguageDialog(client),
    );

class _LanguageDialog extends StatelessWidget {
  final Client? client;

  const _LanguageDialog(this.client);

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(l10n.language),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: ListenableBuilder(
            listenable: Listenable.merge([
              CircleLanguage.chosen,
              CircleLanguage.translates,
            ]),
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 12,
                  children: [
                    for (final MapEntry(key: code, value: name)
                        in circleLanguages.entries)
                      ChoiceChip(
                        label: Text(
                          name,
                          locale: Locale(code),
                          style: TextStyle(
                            fontSize: 18,
                            color: code == CircleLanguage.current
                                ? colors.surface
                                : colors.onSurface,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                        showCheckmark: false,
                        shape: const StadiumBorder(),
                        backgroundColor: colors.surface,
                        selectedColor: colors.onSurface,
                        side: BorderSide(color: colors.outlineVariant),
                        selected: code == CircleLanguage.current,
                        onSelected: (_) =>
                            CircleLanguage.choose(code, client),
                      ),
                  ],
                ),
                // Translation is a service at the address of the web app
                if (kIsWeb) ...[
                  const SizedBox(height: 24),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.translateMessages),
                    subtitle: Text(l10n.translateMessagesDescription),
                    value: CircleLanguage.translates.value,
                    onChanged: CircleLanguage.setTranslates,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.ok),
        ),
      ],
    );
  }
}
