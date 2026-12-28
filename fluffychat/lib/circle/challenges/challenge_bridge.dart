// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cross_file/cross_file.dart';
import 'package:fluffychat/circle/challenges/challenge.dart';
import 'package:fluffychat/circle/challenges/challenge_message.dart';
import 'package:fluffychat/circle/languages/circle_language.dart';
import 'package:fluffychat/utils/client_download_content_extension.dart';
import 'package:matrix/matrix.dart';
import 'package:record/record.dart';
import 'package:universal_html/html.dart' as html;

/// Connects a challenge screen, running in a sandboxed iframe, to one group.
///
/// The screen never gets the access token. It can only call the methods in
/// [_call], and only sees messages tagged with its own challenge ID.
class ChallengeBridge {
  static const int _historyCount = 250;
  static const int _maxVoiceBytes = 10 * 1024 * 1024;

  final Challenge challenge;
  final Room room;
  final bool darkMode;
  final html.IFrameElement frame;

  /// Which challenge to open, see [ChallengeMessage].
  final String? code;

  /// Lets the user pick a group to share with.
  final Future<Room?> Function() pickGroup;

  final String _token = List.generate(
    16,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  StreamSubscription<html.MessageEvent>? _requestSub;
  StreamSubscription<Event>? _timelineSub;
  AudioRecorder? _recorder;

  ChallengeBridge({
    required this.challenge,
    required this.room,
    required this.darkMode,
    required this.frame,
    required this.code,
    required this.pickGroup,
  });

  UserId get _botId =>
      UserId('@circle-bot:${room.client.userID?.domain ?? ''}');

  void start() {
    _requestSub = html.window.onMessage.listen(_onRequest);
    _timelineSub = room.client.onTimelineEvent.stream.listen((event) {
      if (event.room.id != room.id) return;
      final message = _toMessage(event);
      if (message == null) return;
      _post({'event': 'message', 'data': message});
    });

    final version = Uri.encodeQueryComponent(challenge.version);
    frame.style
      ..border = 'none'
      ..width = '100%'
      ..height = '100%';
    // Without `allow-same-origin` the screen can not read the app's storage.
    frame.setAttribute('sandbox', 'allow-scripts allow-forms');
    frame.setAttribute('allow', 'autoplay *');
    frame.src = 'challenges/${challenge.id}/index.html?v=$version#$_token';
  }

  void dispose() {
    unawaited(_requestSub?.cancel());
    unawaited(_timelineSub?.cancel());
    unawaited(_recorder?.dispose());
  }

  void _post(Map<String, Object?> message) => frame.contentWindow?.postMessage(
    jsonEncode({'circle': _token, ...message}),
    '*',
  );

  Future<void> _onRequest(html.MessageEvent message) async {
    final raw = message.data;
    if (raw is! String || !raw.contains(_token)) return;
    final request = jsonDecode(raw);
    if (request is! Map<String, Object?> || request['circle'] != _token) return;

    final id = request['id'];
    try {
      final result = await _call(
        request.tryGet<String>('method') ?? '',
        request.tryGetMap<String, Object?>('params') ?? {},
      );
      _post({'id': id, 'result': result});
    } catch (e, s) {
      Logs().w('Challenge request failed', e, s);
      _post({'id': id, 'error': e.toString()});
    }
  }

  Future<Object?> _call(String method, Map<String, Object?> params) =>
      switch (method) {
        'getContext' => _getContext(),
        'getHistory' => _getHistory(),
        'send' => _send(params),
        'share' => _share(params),
        'sendVoice' => _sendVoice(params),
        'startRecording' => _startRecording(),
        'stopRecording' => _stopRecording(),
        'getAudio' => _getAudio(params),
        'inviteBot' => _inviteBot(),
        _ => throw Exception('Unknown method: $method'),
      };

  Future<Object?> _getContext() async {
    final client = room.client;
    final profile = await client.fetchOwnProfile();
    final members = await room.requestParticipants();
    return {
      'challenge': {'id': challenge.id, 'title': challenge.title},
      'group': {'id': room.id, 'name': room.getLocalizedDisplayname()},
      'me': {
        'id': client.userID,
        'name': profile.displayName ?? client.userID?.localpart,
      },
      'bot': {
        'id': _botId,
        'inGroup': members.any((member) => member.id == _botId),
        'canInvite': room.canInvite,
      },
      'darkMode': darkMode,
      'code': code,
      'language': CircleLanguage.current,
    };
  }

  /// Oldest message first.
  Future<Object?> _getHistory() async {
    final response = await room.client.getRoomEvents(
      room.id,
      Direction.b,
      limit: _historyCount,
      filter: jsonEncode({
        'types': [challengeKey],
      }),
    );
    return response.chunk.reversed
        .map(
          (event) =>
              Event.fromMatrixEvent(event, room, status: EventStatus.synced),
        )
        .map(_toMessage)
        .whereType<Map<String, Object?>>()
        .toList();
  }

  /// Goes to the challenge screens of this group only, not to the chat.
  Future<Object?> _send(Map<String, Object?> params) async {
    await room.sendEvent({challengeKey: _tag(params)}, type: challengeKey);
    return null;
  }

  /// Posts a message with a button for this challenge in a group of the user's
  /// choice. Returns null if the user cancels.
  Future<Object?> _share(Map<String, Object?> params) async {
    // The iframe would catch the clicks meant for the dialog above it
    frame.style.setProperty('pointer-events', 'none');
    final Room? group;
    try {
      group = await pickGroup();
    } finally {
      frame.style.removeProperty('pointer-events');
    }
    if (group == null) return null;
    await group.sendEvent({
      'msgtype': MessageTypes.Text,
      'body': params.tryGet<String>('text') ?? challenge.title,
      challengeKey: {..._tag(params), 'type': 'share'},
    });
    return {'group': group.getLocalizedDisplayname()};
  }

  /// Browsers block the microphone in sandboxed iframes, so the app records.
  Future<Object?> _startRecording() async {
    if (_recorder != null) throw Exception('Already recording');
    final recorder = _recorder = AudioRecorder();
    try {
      if (!await recorder.hasPermission()) {
        throw Exception('The microphone is blocked');
      }
      await recorder.start(
        RecordConfig(
          encoder: await recorder.isEncoderSupported(AudioEncoder.opus)
              ? AudioEncoder.opus
              : AudioEncoder.aacLc,
          bitRate: 64000,
          numChannels: 1,
        ),
        path: '',
      );
      return null;
    } catch (_) {
      _recorder = null;
      await recorder.dispose();
      rethrow;
    }
  }

  Future<Object?> _stopRecording() async {
    final recorder = _recorder;
    if (recorder == null) throw Exception('Not recording');
    _recorder = null;
    try {
      final path = await recorder.stop();
      if (path == null) throw Exception('Recording failed');
      final bytes = await XFile(path).readAsBytes();
      // Every WebM file starts with these bytes
      final isWebm = bytes.length > 1 && bytes[0] == 0x1A && bytes[1] == 0x45;
      return {
        'base64': base64Encode(bytes),
        'mimeType': isWebm ? 'audio/webm' : 'audio/mp4',
      };
    } finally {
      await recorder.dispose();
    }
  }

  Future<Object?> _sendVoice(Map<String, Object?> params) async {
    final bytes = base64Decode(params.tryGet<String>('base64') ?? '');
    if (bytes.isEmpty) throw Exception('The recording is empty');
    if (bytes.length > _maxVoiceBytes) {
      throw Exception('The recording is too long');
    }
    final mimeType = (params.tryGet<String>('mimeType') ?? 'audio/webm')
        .split(';')
        .first;
    final url = await room.client.uploadContent(
      bytes,
      filename: 'voice_message',
      contentType: mimeType,
    );
    await room.sendEvent({
      challengeKey: _tag(params),
      'url': url.toString(),
      'info': {
        'mimetype': mimeType,
        'size': bytes.length,
        'duration': params.tryGet<num>('durationMs')?.round() ?? 0,
      },
    }, type: challengeKey);
    return null;
  }

  Future<Object?> _getAudio(Map<String, Object?> params) async {
    final eventId = params.tryGet<String>('eventId') ?? '';
    final event = await room.getEventById(EventId(eventId));
    final url = event?.attachmentMxcUrl;
    if (event == null || _toMessage(event) == null || url == null) {
      throw Exception('Audio not found');
    }
    final bytes = await room.client.downloadMxcCached(url);
    final info = event.content.tryGetMap<String, Object?>('info');
    return {
      'base64': base64Encode(bytes),
      'mimeType': info?.tryGet<String>('mimetype') ?? 'audio/mpeg',
    };
  }

  Future<Object?> _inviteBot() async {
    await room.invite(_botId);
    return null;
  }

  Map<String, Object?> _tag(Map<String, Object?> params) => {
    ...?params.tryGetMap<String, Object?>('data'),
    'challenge': challenge.id,
  };

  Map<String, Object?>? _toMessage(Event event) {
    if (event.type != challengeKey || !event.status.isSynced) return null;
    final data = event.challengeData;
    if (data == null || data['challenge'] != challenge.id) return null;
    return {
      'id': event.eventId,
      'sender': event.senderId,
      'fromBot': event.senderId == _botId,
      'time': event.originServerTs.millisecondsSinceEpoch,
      'data': data,
    };
  }
}
