// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/challenges/challenge.dart';
import 'package:fluffychat/circle/languages/translated_message.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The event type of everything that happens on challenge screens, and the
/// content field with its data.
const String challengeKey = 'circle.challenge';

extension ChallengeEvent on Event {
  Map<String, Object?>? get challengeData =>
      content.tryGetMap<String, Object?>(challengeKey);

  /// A chat message that invites the group to a challenge: sent by the bot for
  /// a new one, or by a member who shared one.
  bool get isChallengeInvite =>
      type == EventTypes.Message &&
      !redacted &&
      {'release', 'share'}.contains(challengeData?['type']);

  bool get isChallengeActivity =>
      type == challengeKey ||
      (type == EventTypes.Message &&
          challengeData != null &&
          !isChallengeInvite);
}

/// An invitation to a challenge in the chat, with a button that opens it.
class ChallengeMessage extends StatelessWidget {
  final Event event;
  final Color textColor;

  const ChallengeMessage(this.event, {required this.textColor, super.key});

  /// Anyone can write these messages, so check what goes into the link.
  String? get _link {
    final data = event.challengeData;
    final id = data?.tryGet<String>('challenge');
    if (id == null || !Challenge.isValidId(id)) return null;
    final code = data?.tryGet<String>('code');
    final query = code == null
        ? ''
        : '?code=${Uri.encodeQueryComponent(code)}';
    return '/rooms/challenges/$id/${event.room.id}$query';
  }

  @override
  Widget build(BuildContext context) => TranslatedMessage(
    event,
    textColor: textColor,
    builder: (translation) => _build(context, translation ?? event.body),
  );

  Widget _build(BuildContext context, String text) {
    final link = _link;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(
            text,
            style: TextStyle(
              color: textColor,
              fontSize: AppConfig.messageFontSize,
            ),
          ),
          // Challenge screens are web pages
          if (kIsWeb && link != null)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: textColor,
                iconColor: textColor,
                side: BorderSide(color: textColor),
              ),
              onPressed: () => context.go(link),
              icon: const Icon(Icons.emoji_events_outlined),
              label: Text(L10n.of(context).tryChallenge),
            ),
        ],
      ),
    );
  }
}
