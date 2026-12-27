// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

/// Languages captions can be read in. Speech is recognised in more.
/// The same list is in `circle-backend/captions.py`.
const Map<String, String> captionLanguages = {
  'en-IN': 'English',
  'hi-IN': 'हिन्दी',
  'bn-IN': 'বাংলা',
  'gu-IN': 'ગુજરાતી',
  'kn-IN': 'ಕನ್ನಡ',
  'ml-IN': 'മലയാളം',
  'mr-IN': 'मराठी',
  'od-IN': 'ଓଡ଼ିଆ',
  'pa-IN': 'ਪੰਜਾਬੀ',
  'ta-IN': 'தமிழ்',
  'te-IN': 'తెలుగు',
};

/// The language of the app if captions have it, or else English.
String defaultCaptionLanguage(Locale locale) {
  final code = locale.languageCode == 'or' ? 'od' : locale.languageCode;
  final language = '$code-IN';
  return captionLanguages.containsKey(language) ? language : 'en-IN';
}
