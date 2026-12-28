// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The languages of the app, the challenges and the message translation.
/// The same list is in `circle-backend/challenges/game.py`.
const Map<String, String> circleLanguages = {
  'en': 'English',
  'hi': 'हिन्दी',
  'mr': 'मराठी',
  'bn': 'বাংলা',
  'pa': 'ਪੰਜਾਬੀ',
  'gu': 'ગુજરાતી',
  'ta': 'தமிழ்',
  'te': 'తెలుగు',
  'kn': 'ಕನ್ನಡ',
  'ml': 'മലയാളം',
};

/// The language the user reads Circle in. It is stored on this device, and in
/// their Matrix account data so that their other devices have it too.
abstract final class CircleLanguage {
  static const String dataType = 'circle.language';

  static final ValueNotifier<String?> _chosen = ValueNotifier(
    _valid(AppSettings.circleLanguage.value),
  );

  /// Null until the user has chosen one.
  static ValueListenable<String?> get chosen => _chosen;

  static final ValueNotifier<bool> _translates = ValueNotifier(
    AppSettings.translateMessages.value,
  );

  /// Whether messages in other languages are translated.
  static ValueListenable<bool> get translates => _translates;

  static Future<void> setTranslates(bool value) async {
    _translates.value = value;
    await AppSettings.translateMessages.setItem(value);
  }

  /// The language of the app. Null for the one of the device.
  static Locale? get locale {
    final code = _chosen.value;
    return code == null ? null : Locale(code);
  }

  /// The chosen one, or that of the device if Circle has it, or English.
  static String get current =>
      _chosen.value ??
      _valid(PlatformDispatcher.instance.locale.languageCode) ??
      'en';

  static String? _valid(Object? code) =>
      circleLanguages.containsKey(code) ? code as String : null;

  static Future<void> _apply(String code) async {
    _chosen.value = code;
    await AppSettings.circleLanguage.setItem(code);
  }

  /// Without a [client], the choice goes to the next account that signs in.
  static Future<void> choose(String code, Client? client) async {
    await _apply(code);
    await AppSettings.circleLanguageUnsaved.setItem(true);
    if (client != null && client.isLogged()) await _save(client);
  }

  static Future<void> _save(Client client) async {
    final code = _chosen.value;
    if (code == null) return;
    try {
      await client.setAccountData(client.userID!, dataType, {'language': code});
      await AppSettings.circleLanguageUnsaved.setItem(false);
    } catch (e, s) {
      // It stays marked as unsaved, so the next start tries again
      Logs().w('Unable to save the language', e, s);
    }
  }

  /// Follows the account. Returns what stops that again.
  static Future<void> Function() follow(Client client) {
    Future<void> load() async {
      await client.accountDataLoading;
      if (client.prevBatch == null) await client.onSync.stream.first;
      if (AppSettings.circleLanguageUnsaved.value) return _save(client);
      final code = _valid(client.accountData[dataType]?.content['language']);
      if (code != null) await _apply(code);
    }

    load().catchError(
      (Object e, StackTrace s) => Logs().w('Unable to load the language', e, s),
    );
    final sub = client.onSync.stream.listen((sync) {
      final data = sync.accountData
          ?.where((data) => data.type == dataType)
          .lastOrNull;
      final code = _valid(data?.content['language']);
      // While a new choice is on its way, the account still has the old one
      if (code == null || AppSettings.circleLanguageUnsaved.value) return;
      if (code != _chosen.value) _apply(code);
    });
    return sub.cancel;
  }
}
