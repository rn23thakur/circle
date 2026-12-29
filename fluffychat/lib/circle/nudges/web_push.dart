// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/circle/nudges/web_push_stub.dart'
    if (dart.library.js_interop) 'package:fluffychat/circle/nudges/web_push_web.dart'
    as platform;
import 'package:matrix/matrix.dart';

/// Notifications while Circle is closed, see `web/push.js`. Web only.
///
/// The browser's subscription is a pusher on Synapse, which hands every
/// notification to Sygnal, which sends it on to the browser.
abstract final class WebPush {
  static const String _appId = 'app.circle.web';

  static bool isOn(Client client) => platform.isOn(client.deviceID ?? '');

  /// Whether the notification of a message is already shown by the push.
  static bool covers(Client client) => platform.covers(client.deviceID ?? '');

  /// False when the browser or the server doesn't allow it.
  static Future<bool> turnOn(Client client) async {
    final answer = await platform.subscribe(client.deviceID ?? '');
    if (answer.isEmpty) return false;
    final subscription = jsonDecode(answer) as Map<String, Object?>;
    await client.postPusher(
      Pusher(
        pushkey: subscription['p256dh'] as String,
        appId: _appId,
        appDisplayName: 'Circle',
        deviceDisplayName: 'Web browser',
        lang: 'en',
        kind: 'http',
        data: PusherData(
          url: Uri.parse(subscription['gateway'] as String),
          additionalProperties: {
            'endpoint': subscription['endpoint'],
            'auth': subscription['auth'],
            // Without this, reading a chat elsewhere pushes an empty one
            'events_only': true,
          },
        ),
      ),
      append: true,
    );
    return true;
  }

  static Future<void> turnOff(Client client) async {
    final key = await platform.unsubscribe();
    if (key.isEmpty) return;
    await client.deletePusher(PusherId(appId: _appId, pushkey: key));
  }
}
