// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/events/circle_event.dart';
import 'package:fluffychat/circle/events/event_dialog.dart';
import 'package:fluffychat/circle/events/event_store.dart';
import 'package:fluffychat/circle/widgets/tile_grid.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/stream_extension.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Upcoming events of the user and their groups, the next one first.
class EventsPage extends StatelessWidget {
  const EventsPage({super.key});

  String _subtitle(
    BuildContext context,
    EventStore store,
    CircleEvent event,
    DateTime next,
  ) {
    final l10n = L10n.of(context);
    final now = DateTime.now();
    final locale = Localizations.localeOf(context).languageCode;
    final date = next.year == now.year
        ? DateFormat.MMMMd(locale).format(next)
        : DateFormat.yMMMMd(locale).format(next);
    final when = switch (CircleEvent.daysBetween(now, next)) {
      0 => l10n.today,
      1 => l10n.tomorrow,
      final days => l10n.inDays(days),
    };
    final note = _note(l10n, store, event);
    return note == null ? '$date · $when' : '$date · $when\n$note';
  }

  /// What the user should know besides the date.
  String? _note(L10n l10n, EventStore store, CircleEvent event) {
    final group = event.group;
    if (group != null) {
      return store.client
          .getRoomById(group)
          ?.getLocalizedDisplayname(MatrixLocals(l10n));
    }
    if (event.isInvitationFor(store.client.userID!)) {
      return l10n.invitedBy(store.nameOf(event.owner));
    }
    String names(Set<UserId> ids) => ids.map(store.nameOf).join(', ');
    if (event.declined.isNotEmpty) {
      return l10n.declinedBy(names(event.declined));
    }
    final waitingFor = event.waitingFor;
    return waitingFor.isEmpty ? null : l10n.waitingFor(names(waitingFor));
  }

  IconData _icon(CircleEvent event, UserId me) {
    if (event.birthday) return Icons.cake_outlined;
    if (event.group != null) return Icons.groups_outlined;
    if (event.isInvitationFor(me)) return Icons.mail_outlined;
    return event.withPeople.isEmpty
        ? Icons.event_outlined
        : Icons.group_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final client = Matrix.of(context).client;
    return Scaffold(
      appBar: AppBar(
        leading: Center(
          child: BackButton(
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/rooms'),
          ),
        ),
        title: Text(l10n.events),
      ),
      body: MaxWidthBody(
        withScrolling: false,
        child: StreamBuilder(
          stream: client.onSync.stream
              .where((sync) => sync.hasRoomUpdate)
              .rateLimit(const Duration(seconds: 1)),
          builder: (context, _) {
            final now = DateTime.now();
            final store = EventStore(client);
            final me = client.userID!;
            final events = store.events;
            final upcoming = [
              for (final event in events)
                if (event.next(now) case final DateTime next)
                  (event: event, next: next),
            ];
            // Invitations first, because someone waits for an answer
            upcoming.sort((a, b) {
              final aWaits = a.event.isInvitationFor(me);
              if (aWaits != b.event.isInvitationFor(me)) return aWaits ? -1 : 1;
              return a.next.compareTo(b.next);
            });
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => context.go('/rooms/events/new'),
                        icon: const Icon(Icons.add_outlined),
                        label: Text(l10n.addEvent),
                      ),
                      if (store.ownGroups.isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: () =>
                              context.go('/rooms/events/new?group=true'),
                          icon: const Icon(Icons.groups_outlined),
                          label: Text(l10n.addGroupEvent),
                        ),
                      if (!events.any((event) => event.birthday))
                        OutlinedButton.icon(
                          onPressed: () =>
                              context.go('/rooms/events/new?birthday=true'),
                          icon: const Icon(Icons.cake_outlined),
                          label: Text(l10n.addYourBirthday),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: upcoming.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              l10n.noEventsYet,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : TileGrid(
                          itemCount: upcoming.length,
                          itemBuilder: (context, i) {
                            final (:event, :next) = upcoming[i];
                            return TileCard(
                              leading: CircleAvatar(
                                child: Icon(_icon(event, me)),
                              ),
                              title: event.localizedTitle(l10n),
                              subtitle: _subtitle(context, store, event, next),
                              onTap: () => store.canChange(event)
                                  ? context.go(
                                      '/rooms/events/${Uri.encodeComponent(event.key)}',
                                    )
                                  : showEventDialog(context, store, event),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
