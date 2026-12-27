// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:js_interop';

// Comes with flutter_webrtc, which doesn't export the browser's own track
// ignore: depend_on_referenced_packages
import 'package:dart_webrtc/dart_webrtc.dart' show MediaStreamTrackWeb;
import 'package:fluffychat/circle/captions/caption_engine.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

@JS('circleCaptions')
external _JsCaptions _create(String token, JSFunction onMessage);

extension type _JsCaptions(JSObject _) implements JSObject {
  external void setLanguages(String languages);
  external JSAny? setTrack(JSObject? track);
  external void close();
}

CaptionEngine? createCaptionEngine(
  String token,
  void Function(String message) onMessage,
) => _WebCaptionEngine(
  _create(token, ((JSString message) => onMessage(message.toDart)).toJS),
);

class _WebCaptionEngine implements CaptionEngine {
  final _JsCaptions _captions;

  const _WebCaptionEngine(this._captions);

  @override
  void setLanguages(String languages) => _captions.setLanguages(languages);

  @override
  void setTrack(rtc.MediaStreamTrack? track) =>
      _captions.setTrack(track is MediaStreamTrackWeb ? track.jsTrack : null);

  @override
  void close() => _captions.close();
}
