// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

/// Something one person said.
class Caption {
  static const int _maxLength = 1000;

  final String id;

  /// The speaker's LiveKit identity, `@user:server:DEVICE`.
  final String speaker;
  final String text;
  final String language;
  final Map<String, String> translations;
  final DateTime updatedAt;

  const Caption({
    required this.id,
    required this.speaker,
    required this.text,
    required this.language,
    required this.translations,
    required this.updatedAt,
  });

  /// Others in the call send these, so nothing is certain to be there.
  static Caption? fromJson(
    Map<String, Object?> json, {
    required String speaker,
    required DateTime now,
  }) {
    final id = json.tryGet<String>('id');
    final text = json.tryGet<String>('text')?.trim() ?? '';
    if (id == null || text.isEmpty || text.length > _maxLength) return null;
    return Caption(
      id: id,
      speaker: speaker,
      text: text,
      language: json.tryGet<String>('language') ?? '',
      translations: {
        ...?json.tryGetMap<String, Object?>('translations'),
      }.map((key, value) => MapEntry(key, value is String ? value : '')),
      updatedAt: now,
    );
  }

  /// Null when it was said in [language], or isn't translated (yet).
  String? translationTo(String language) {
    final translation = translations[language] ?? '';
    return language == this.language || translation.isEmpty
        ? null
        : translation;
  }

  UserId get userId => UserId(speaker.substring(0, speaker.lastIndexOf(':')));
}
