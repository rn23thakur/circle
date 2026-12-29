// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/events/event_store.dart';
import 'package:matrix/matrix.dart';

/// Whether the user wants nudges to keep in touch (docs/nudges.md).
///
/// It is room state in their private chat with the Circle bot, which reads it
/// (`circle-backend/nudges.py`).
class NudgeStore {
  static const String eventType = 'circle.nudges';

  final Client client;

  const NudgeStore(this.client);

  Map<String, Object?>? get _setting =>
      EventStore(client).botChat?.getState(eventType)?.content;

  bool get enabled => _setting?['enabled'] == true;

  String? get language => _setting?['language'] as String?;

  Future<void> save({required bool enabled, required String language}) async {
    final chat = await EventStore(client).createBotChat();
    await client.setRoomStateWithKey(chat.id, eventType, '', {
      'enabled': enabled,
      'language': language,
    });
  }

  /// The bot can only see how people talk in groups it is in.
  Future<void> inviteBotToGroups() async {
    final botId = UserId('@circle-bot:${client.userID?.domain ?? ''}');
    for (final group in client.rooms.toList()) {
      if (group.membership != Membership.join ||
          group.isSpace ||
          group.isDirectChat ||
          group.encrypted ||
          EventStore.isChat(group) ||
          !group.canInvite) {
        continue;
      }
      try {
        final members = await group.requestParticipants([
          Membership.join,
          Membership.invite,
        ]);
        if (!members.any((member) => member.id == botId)) {
          await group.invite(botId);
        }
      } catch (e, s) {
        // One group must not keep the others out
        Logs().w('Unable to invite the Circle bot', e, s);
      }
    }
  }
}
