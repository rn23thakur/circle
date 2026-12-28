// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/circle/languages/circle_language.dart';
import 'package:fluffychat/circle/languages/message_translator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Only messages with words are translated', () {
    expect(mayNeedTranslation('Hello', 'hi'), isTrue);
    expect(mayNeedTranslation('👍 12:30', 'hi'), isFalse);
    expect(mayNeedTranslation('https://example.com/hello', 'hi'), isFalse);
    expect(mayNeedTranslation('@priya:circle.local', 'hi'), isFalse);
    expect(mayNeedTranslation('a' * 3001, 'hi'), isFalse);
  });

  test('A script that only one language has needs no request', () {
    expect(mayNeedTranslation('வணக்கம்!', 'ta'), isFalse);
    expect(mayNeedTranslation('வணக்கம் bro', 'ta'), isTrue);
    expect(mayNeedTranslation('வணக்கம்', 'te'), isTrue);
    // Could be Marathi, or Hindi in Latin letters
    expect(mayNeedTranslation('नमस्कार', 'hi'), isTrue);
    expect(mayNeedTranslation('kal milte hain', 'en'), isTrue);
  });

  test('Every language has a file with texts', () {
    for (final code in circleLanguages.keys) {
      final file = File('lib/l10n/intl_$code.arb');
      expect((jsonDecode(file.readAsStringSync()) as Map)['@@locale'], code);
    }
  });
}
