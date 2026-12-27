// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/captions/caption.dart';
import 'package:fluffychat/circle/captions/caption_languages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Caption? parse(Map<String, Object?> json) => Caption.fromJson(
  json,
  speaker: '@ram:circle.local:ABC',
  now: DateTime(2026),
);

void main() {
  test('shows a translation only when there is one', () {
    final caption = parse({
      'id': 'a-0',
      'text': 'कल मिलते हैं',
      'language': 'hi-IN',
      'translations': {'en-IN': 'See you tomorrow', 'ta-IN': 5},
    })!;
    expect(caption.translationTo('en-IN'), 'See you tomorrow');
    expect(caption.translationTo('hi-IN'), null);
    expect(caption.translationTo('ta-IN'), null);
    expect(caption.userId, '@ram:circle.local');
  });

  test('ignores broken captions', () {
    expect(parse({'text': 'Hi'}), null);
    expect(parse({'id': 'a-0', 'text': ' '}), null);
    expect(parse({'id': 'a-0', 'text': 'x' * 2000}), null);
  });

  test('starts with the language of the app', () {
    expect(defaultCaptionLanguage(const Locale('ta')), 'ta-IN');
    expect(defaultCaptionLanguage(const Locale('or')), 'od-IN');
    expect(defaultCaptionLanguage(const Locale('de')), 'en-IN');
  });
}
