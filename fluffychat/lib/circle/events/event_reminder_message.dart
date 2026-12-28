// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/events/circle_event.dart';
import 'package:fluffychat/circle/events/event_dialog.dart';
import 'package:fluffychat/circle/events/event_store.dart';
import 'package:fluffychat/circle/languages/translated_message.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/stream_extension.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

extension ReminderEvent on Event {
  /// A message from the bot about someone's event.
  bool get isEventReminder =>
      type == EventTypes.Message &&
      !redacted &&
      content['circle.reminder'] is Map;
}

class EventReminderMessage extends StatelessWidget {
  final Event event;
  final Color textColor;

  const EventReminderMessage(this.event, {required this.textColor, super.key});

  /// The invitation this message is about, until it is answered.
  CircleEvent? _invitation(EventStore store) {
    final id = event.content
        .tryGetMap<String, Object?>('circle.reminder')
        ?.tryGet<String>('invitation');
    if (id == null) return null;
    return store.events
        .where(
          (it) => it.key == id && it.isInvitationFor(store.client.userID!),
        )
        .firstOrNull;
  }

  @override
  Widget build(BuildContext context) => TranslatedMessage(
    event,
    textColor: textColor,
    builder: (translation) => _build(context, translation ?? event.body),
  );

  Widget _build(BuildContext context, String text) {
    final client = event.room.client;
    final store = EventStore(client);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Icon(Icons.event_outlined, color: textColor, size: 28),
              Flexible(
                child: Text(
                  text,
                  style: TextStyle(
                    color: textColor,
                    fontSize: AppConfig.messageFontSize,
                  ),
                ),
              ),
            ],
          ),
          StreamBuilder(
            stream: client.onSync.stream
                .where((sync) => sync.hasRoomUpdate)
                .rateLimit(const Duration(seconds: 1)),
            builder: (context, _) {
              final invitation = _invitation(store);
              if (invitation == null) return const SizedBox.shrink();
              return OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: textColor,
                  iconColor: textColor,
                  side: BorderSide(color: textColor),
                ),
                onPressed: () => showEventDialog(context, store, invitation),
                icon: const Icon(Icons.mail_outlined),
                label: Text(L10n.of(context).viewInvitation),
              );
            },
          ),
        ],
      ),
    );
  }
}
