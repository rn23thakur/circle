// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/circle/captions/caption.dart';
import 'package:fluffychat/circle/captions/caption_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:matrix/matrix.dart';

/// Live captions in one call.
///
/// The user only turns them on. That tells the others in which language this
/// user reads. Their apps then turn their own speech into text, translate it
/// and send it here, without anyone having to do something.
class LiveCaptions extends ChangeNotifier {
  static const String _topic = 'circle.captions';

  /// Requests are repeated, so that people who join later get them too, and
  /// end by themselves when someone leaves.
  static const Duration _repeat = Duration(seconds: 4);
  static const Duration _requestEnds = Duration(seconds: 11);
  static const Duration _captionEnds = Duration(seconds: 8);
  static const int _maxCaptions = 3;

  lk.Room? _room;
  String? _token;
  void Function()? _cancelData;
  Timer? _timer;
  CaptionEngine? _engine;

  /// The language each reader wants, by LiveKit identity.
  final Map<String, ({String language, DateTime at})> _readers = {};
  List<Caption> _captions = [];
  DateTime? _failedAt;
  String? _language;

  /// The language the user reads, or null while captions are off.
  String? get language => _language;

  List<Caption> get captions => _captions;

  /// Someone reads what this user says.
  bool get isRead => _readers.isNotEmpty;

  bool get isUnavailable => _failedAt != null;

  void attach(lk.Room room, String token) {
    detach();
    _room = room;
    _token = token;
    final cancel = room.events.on<lk.DataReceivedEvent>(_onData);
    _cancelData = () => cancel();
    // For example when the microphone is turned on or off
    room.addListener(_updateEngine);
    _timer = Timer.periodic(_repeat, (_) => _onTimer());
    if (_language != null) _sendRequest();
  }

  void detach() {
    _cancelData?.call();
    _cancelData = null;
    _room?.removeListener(_updateEngine);
    _room = null;
    _timer?.cancel();
    _engine?.close();
    _engine = null;
    _readers.clear();
    _captions = [];
  }

  @override
  void dispose() {
    detach();
    super.dispose();
  }

  /// Turns captions on in [language], or off with null.
  void read(String? language) {
    _language = language;
    if (language == null) _captions = [];
    _failedAt = null;
    _sendRequest();
    notifyListeners();
  }

  void _send(Map<String, Object?> message) {
    final sent = _room?.localParticipant?.publishData(
      utf8.encode(jsonEncode(message)),
      reliable: true,
      topic: _topic,
    );
    if (sent == null) return;
    unawaited(
      sent.catchError((Object e) {
        Logs().w('Unable to send captions', e);
      }),
    );
  }

  void _sendRequest() => _send({'read': _language ?? ''});

  void _onTimer() {
    if (_language != null) _sendRequest();
    final now = DateTime.now();
    final readers = _readers.length;
    _readers.removeWhere((_, it) => now.difference(it.at) > _requestEnds);
    final captions = _captions
        .where((it) => now.difference(it.updatedAt) < _captionEnds)
        .toList();
    final failedAt = _failedAt;
    final failureEnds =
        failedAt != null && now.difference(failedAt) > _requestEnds;
    if (failureEnds) _failedAt = null;
    if (readers != _readers.length) _updateEngine();
    if (readers != _readers.length ||
        captions.length != _captions.length ||
        failureEnds) {
      _captions = captions;
      notifyListeners();
    }
  }

  void _onData(lk.DataReceivedEvent event) {
    if (event.topic != _topic) return;
    final sender = event.participant?.identity;
    if (sender == null || !sender.contains(':')) return;
    final Object? message;
    try {
      message = jsonDecode(utf8.decode(event.data));
    } on FormatException {
      return;
    }
    if (message is! Map<String, Object?>) return;

    final language = message.tryGet<String>('read');
    if (language != null) {
      if (language.isEmpty) {
        _readers.remove(sender);
      } else {
        _readers[sender] = (language: language, at: DateTime.now());
      }
      _updateEngine();
    } else if (_language == null) {
      return;
    } else if (message.containsKey('error')) {
      _failedAt = DateTime.now();
    } else {
      final caption = Caption.fromJson(
        message,
        speaker: sender,
        now: DateTime.now(),
      );
      if (caption == null) return;
      _failedAt = null;
      _add(caption);
    }
    notifyListeners();
  }

  /// A caption comes several times and grows, but keeps its place.
  void _add(Caption caption) {
    final captions = [..._captions];
    final index = captions.indexWhere(
      (it) => it.id == caption.id && it.speaker == caption.speaker,
    );
    if (index == -1) {
      captions.add(caption);
    } else {
      captions[index] = caption;
    }
    _captions = captions.length > _maxCaptions
        ? captions.sublist(captions.length - _maxCaptions)
        : captions;
  }

  /// Listens to the microphone while it is on and someone reads.
  void _updateEngine() {
    final token = _token;
    final participant = _room?.localParticipant;
    if (token == null || participant == null) return;
    if (_readers.isEmpty && _engine == null) return;

    final engine = _engine ??= CaptionEngine.create(token, _onOwnCaption);
    if (engine == null) return;
    final languages = {for (final it in _readers.values) it.language}.toList()
      ..sort();
    engine.setLanguages(jsonEncode(languages));

    rtc.MediaStreamTrack? microphone;
    if (_readers.isNotEmpty && participant.isMicrophoneEnabled()) {
      microphone = participant
          .getTrackPublicationBySource(lk.TrackSource.microphone)
          ?.track
          ?.mediaStreamTrack;
    }
    engine.setTrack(microphone);
  }

  void _onOwnCaption(String message) {
    if (_room == null || _readers.isEmpty) return;
    final caption = jsonDecode(message);
    if (caption is Map<String, Object?>) _send(caption);
  }
}
