// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/circle/service_token.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

/// Digits of any language, and what people write between them.
final RegExp _numberLetters = RegExp(
  r'^[\p{Nd}\s+().\u2010-\u2013\u202a\u202c-]+$',
  unicode: true,
);
final RegExp _digit = RegExp(r'\p{Nd}', unicode: true);

/// Whether someone searches for a phone number instead of a name.
/// `circle-backend/phones.py` decides if it is a complete one.
bool looksLikePhoneNumber(String text) {
  if (!_numberLetters.hasMatch(text)) return false;
  // Some countries have short ones, but then the country code is needed
  final isInternational = text.trimLeft().startsWith('+');
  return _digit.allMatches(text).length >= (isInternational ? 8 : 10);
}

/// Why a number can't be saved or looked up.
enum PhoneNumberProblem implements Exception { invalid, taken, slowDown }

/// Lets people find each other by phone number. The numbers are not verified.
abstract final class PhoneNumbers {
  /// The user's own number. Null if there is none, or until it is loaded.
  static final ValueNotifier<String?> own = ValueNotifier(null);

  /// The service has the same address as the web app.
  static bool get isAvailable => kIsWeb;

  static Future<Map<String, Object?>> _ask(
    Client client,
    String action, {
    String? number,
    Profile? profile,
  }) async {
    final response = await http
        .post(
          Uri.base.resolve('/phone'),
          headers: {
            'Authorization': 'Bearer ${await getServiceToken(client)}',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'do': action,
            'number': ?number,
            'name': ?profile?.displayName,
            'avatar': ?profile?.avatarUrl?.toString(),
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) forgetServiceToken();
    if (response.statusCode != 200) {
      throw Exception('Phone numbers: status ${response.statusCode}');
    }
    final json =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, Object?>;
    switch (json['error']) {
      case 'invalid':
        throw PhoneNumberProblem.invalid;
      case 'taken':
        throw PhoneNumberProblem.taken;
      case 'slow-down':
        throw PhoneNumberProblem.slowDown;
    }
    return json;
  }

  /// Loads the user's own number, and tells the service their current name and
  /// picture, which people who look them up get to see.
  static Future<String?> loadOwn(Client client) async {
    final json = await _ask(
      client,
      'mine',
      profile: await client.fetchOwnProfile(),
    );
    return own.value = json['number'] as String?;
  }

  static Future<void> save(Client client, String number) async {
    final json = await _ask(
      client,
      'set',
      number: number,
      profile: await client.fetchOwnProfile(),
    );
    own.value = json['number'] as String?;
  }

  static Future<void> remove(Client client) async {
    await _ask(client, 'remove');
    own.value = null;
  }

  /// Null if nobody has this number, or if it isn't complete yet.
  static Future<Profile?> find(Client client, String number) async {
    final json = await _ask(client, 'find', number: number);
    final person = json['person'];
    return person is Map<String, Object?> ? Profile.fromJson(person) : null;
  }
}

/// Finds people by name, or by their complete phone number.
Future<List<Profile>> searchPeople(
  Client client,
  String text, {
  int? limit,
}) async {
  if (PhoneNumbers.isAvailable && looksLikePhoneNumber(text)) {
    final person = await PhoneNumbers.find(client, text);
    return [?person];
  }
  final response = await client.searchUserDirectory(text, limit: limit);
  return response.results;
}
