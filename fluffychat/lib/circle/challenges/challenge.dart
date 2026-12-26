// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

/// One entry of `challenges/index.json`.
class Challenge {
  final String id;
  final String title;
  final String description;
  final String version;
  final DateTime? starts;
  final DateTime? ends;

  const Challenge({
    required this.id,
    required this.title,
    required this.description,
    required this.version,
    required this.starts,
    required this.ends,
  });

  static final RegExp _validId = RegExp(r'^[a-z0-9][a-z0-9-]*$');

  static bool isValidId(String id) => _validId.hasMatch(id);

  static Challenge? fromJson(Map<String, Object?> json) {
    final id = json.tryGet<String>('id');
    final title = json.tryGet<String>('title');
    if (id == null || title == null || !isValidId(id)) return null;
    return Challenge(
      id: id,
      title: title,
      description: json.tryGet<String>('description') ?? '',
      version: json['version']?.toString() ?? '1',
      starts: DateTime.tryParse(json.tryGet<String>('starts') ?? ''),
      ends: DateTime.tryParse(json.tryGet<String>('ends') ?? ''),
    );
  }

  /// A one-colour PNG, tinted to match the theme.
  String get iconUrl =>
      'challenges/$id/icon.png?v=${Uri.encodeQueryComponent(version)}';

  bool get isOpen {
    final now = DateTime.now();
    if (starts?.isAfter(now) ?? false) return false;
    return ends?.isAfter(now) ?? true;
  }

  /// Loads the challenges which are open right now.
  static Future<List<Challenge>> loadOpen() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final response = await http.get(Uri.parse('challenges/index.json?t=$now'));
    if (response.statusCode != 200) {
      throw Exception('Challenges not available: ${response.statusCode}');
    }
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    if (json is! List) throw const FormatException('Expected a list');
    return json
        .whereType<Map<String, Object?>>()
        .map(Challenge.fromJson)
        .whereType<Challenge>()
        .where((challenge) => challenge.isOpen)
        .toList();
  }

  static Future<Challenge?> loadById(String id) async {
    final challenges = await loadOpen();
    return challenges.where((challenge) => challenge.id == id).firstOrNull;
  }
}
