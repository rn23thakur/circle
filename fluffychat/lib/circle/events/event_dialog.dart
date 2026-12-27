// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/events/circle_event.dart';
import 'package:fluffychat/circle/events/event_store.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Shows an event the user can't change: that of a group, or an invitation,
/// which they can accept or decline here.
Future<void> showEventDialog(
  BuildContext context,
  EventStore store,
  CircleEvent event,
) async {
  final accept = await showDialog<bool>(
    context: context,
    builder: (_) => _EventDialog(store: store, event: event),
  );
  if (accept == null || !context.mounted) return;
  await showFutureLoadingDialog(
    context: context,
    future: () => store.answer(event, accept: accept),
  );
}

class _EventDialog extends StatelessWidget {
  final EventStore store;
  final CircleEvent event;

  const _EventDialog({required this.store, required this.event});

  String _groupName(BuildContext context, RoomId id) =>
      store.client
          .getRoomById(id)
          ?.getLocalizedDisplayname(MatrixLocals(L10n.of(context))) ??
      L10n.of(context).anotherGroup;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final isInvitation = event.isInvitationFor(store.client.userID!);
    final group = event.group;
    final told = [
      for (final id in event.groups) _groupName(context, id),
      for (final id in event.people) store.nameOf(id),
    ];
    return AlertDialog(
      title: Text(event.localizedTitle(l10n)),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              _Line(
                icon: Icons.event_outlined,
                text: DateFormat.yMMMMd(
                  Localizations.localeOf(context).languageCode,
                ).format(event.date),
              ),
              if (event.yearly)
                _Line(icon: Icons.repeat_outlined, text: l10n.everyYear),
              _Line(
                icon: group == null
                    ? Icons.person_outlined
                    : Icons.group_outlined,
                text: group == null
                    ? l10n.invitedBy(store.nameOf(event.owner))
                    : _groupName(context, group),
              ),
              if (told.isNotEmpty)
                _Line(
                  icon: Icons.campaign_outlined,
                  text: l10n.willBeNotified(told.join(', ')),
                ),
              if (event.description.isNotEmpty)
                _Line(icon: Icons.notes_outlined, text: event.description),
            ],
          ),
        ),
      ),
      actions: isInvitation
          ? [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l10n.decline),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l10n.accept),
              ),
            ]
          : [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.close),
              ),
            ],
    );
  }
}

class _Line extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Line({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 16,
    children: [
      Icon(icon),
      Expanded(child: Text(text)),
    ],
  );
}
