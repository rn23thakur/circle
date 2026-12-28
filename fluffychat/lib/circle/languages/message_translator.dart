// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:fluffychat/circle/languages/circle_language.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

/// Letters of the languages that have a script of their own. Hindi and Marathi
/// share one, and Latin letters can be any language, as in "kal milte hain".
final Map<String, RegExp> _ownScripts = {
  'bn': RegExp(r'[\u0980-\u09ff]'),
  'pa': RegExp(r'[\u0a00-\u0a7f]'),
  'gu': RegExp(r'[\u0a80-\u0aff]'),
  'ta': RegExp(r'[\u0b80-\u0bff]'),
  'te': RegExp(r'[\u0c00-\u0c7f]'),
  'kn': RegExp(r'[\u0c80-\u0cff]'),
  'ml': RegExp(r'[\u0d00-\u0d7f]'),
};

final RegExp _letter = RegExp(r'\p{L}', unicode: true);
final RegExp _noWords = RegExp(r'(https?://|www\.|@)\S+');

/// The longest message that `circle-backend/translate.py` takes.
const int _maxLength = 3000;

/// Whether [text] has words that might not be in [language].
bool mayNeedTranslation(String text, String language) {
  if (text.length > _maxLength) return false;
  final letters = _letter
      .allMatches(text.replaceAll(_noWords, ''))
      .map((match) => match[0]!);
  if (letters.length < 2) return false;
  final ownScript = _ownScripts[language];
  return ownScript == null || !letters.every(ownScript.hasMatch);
}

/// Asks `circle-backend/translate.py`, which asks Sarvam. Nothing is stored.
class MessageTranslator {
  static const int _maxRequests = 4;
  static const int _maxRemembered = 1000;
  static const int _maxAttempts = 3;
  static const Duration _pause = Duration(seconds: 20);

  static final MessageTranslator instance = MessageTranslator._();

  MessageTranslator._();

  /// A null value means that the message is in that language already.
  final LinkedHashMap<(String, String), String?> _done = LinkedHashMap();
  final Map<(String, String), Future<String?>> _running = {};
  final Queue<Completer<void>> _waiting = Queue();
  int _requests = 0;

  /// No requests until then, because one has just failed.
  DateTime _pausedUntil = DateTime(0);

  ({UserId user, String token, DateTime expires})? _token;

  /// The language messages are translated to. Null if the user doesn't want it
  /// or hasn't chosen a language yet.
  static String? get language => kIsWeb && CircleLanguage.translates.value
      ? CircleLanguage.chosen.value
      : null;

  static bool isFor(Event event) =>
      event.status.isSynced &&
      !event.redacted &&
      event.senderId != event.room.client.userID &&
      // The point of encryption is that nobody else can read the messages
      event.type == EventTypes.Message &&
      !event.room.encrypted;

  /// The translation if it was made before.
  String? known(String text, String language) => _done[(text, language)];

  /// Null if [text] doesn't need one, or if there is none right now.
  Future<String?> translate(Client client, String text, String language) async {
    final key = (text, language);
    if (_done.containsKey(key)) return _done[key];
    if (!mayNeedTranslation(text, language)) return null;
    final request = _running[key] ??= _request(client, key);
    try {
      return await request;
    } catch (e, s) {
      Logs().w('Unable to translate a message', e, s);
      return null;
    } finally {
      _running.remove(key);
    }
  }

  Future<String?> _request(Client client, (String, String) key) async {
    if (_requests >= _maxRequests) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future; // the one before hands over its place
    } else {
      _requests++;
    }
    try {
      for (var attempt = 1; ; attempt++) {
        final pause = _pausedUntil.difference(DateTime.now());
        if (!pause.isNegative) await Future<void>.delayed(pause);
        // Turned off or changed meanwhile
        if (language != key.$2) return null;
        try {
          final translation = await _post(client, key.$1, key.$2);
          _done[key] = translation;
          if (_done.length > _maxRemembered) _done.remove(_done.keys.first);
          return translation;
        } catch (_) {
          _pausedUntil = DateTime.now().add(_pause);
          if (attempt == _maxAttempts) rethrow;
        }
      }
    } finally {
      if (_waiting.isEmpty) {
        _requests--;
      } else {
        // The newest first, which the user most likely looks at
        _waiting.removeLast().complete();
      }
    }
  }

  Future<String?> _post(Client client, String text, String language) async {
    final response = await http
        .post(
          Uri.base.resolve('/translate'),
          headers: {
            'Authorization': 'Bearer ${await _getToken(client)}',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'text': text, 'language': '$language-IN'}),
        )
        .timeout(const Duration(seconds: 60));
    if (response.statusCode == 401) _token = null;
    if (response.statusCode != 200) {
      throw Exception('Status ${response.statusCode}');
    }
    final json = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    return json['text'] as String?;
  }

  /// Proves who the user is, without giving access to their account.
  Future<String> _getToken(Client client) async {
    final user = client.userID!;
    final old = _token;
    if (old != null &&
        old.user == user &&
        old.expires.isAfter(DateTime.now())) {
      return old.token;
    }
    final token = await client.requestOpenIdToken(user, {});
    _token = (
      user: user,
      token: token.accessToken,
      expires: DateTime.now().add(Duration(seconds: token.expiresIn ~/ 2)),
    );
    return token.accessToken;
  }
}
