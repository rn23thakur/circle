// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/captions/caption_engine_stub.dart'
    if (dart.library.js_interop) 'package:fluffychat/circle/captions/caption_engine_web.dart'
    as platform;
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

/// Turns the user's own speech into text, see `web/captions.js`.
abstract class CaptionEngine {
  /// Null where captions don't work, which is everywhere but the web app.
  /// [onMessage] gets JSON from `circle-backend/captions.py`.
  static CaptionEngine? create(
    String token,
    void Function(String message) onMessage,
  ) => platform.createCaptionEngine(token, onMessage);

  /// A JSON list of the languages to translate to.
  void setLanguages(String languages);

  /// The microphone to listen to, or null to stop.
  void setTrack(rtc.MediaStreamTrack? track);

  void close();
}
