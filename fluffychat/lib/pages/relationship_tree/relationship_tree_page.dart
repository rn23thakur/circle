// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/relationship_tree/relationship_graph.dart';
import 'package:fluffychat/utils/relationships/room_relationships.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/relationship_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class RelationshipTreePage extends StatefulWidget {
  final String roomId;

  const RelationshipTreePage({required this.roomId, super.key});

  @override
  State<RelationshipTreePage> createState() => _RelationshipTreePageState();
}

class _RelationshipTreePageState extends State<RelationshipTreePage> {
  Room? _room;
  Future<void>? _loading;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading != null) return;
    _room = Matrix.of(context).client.getRoomById(RoomId(widget.roomId));
    _loading = _load();
  }

  Future<void> _load() async {
    final room = _room;
    if (room == null) return;
    await room.postLoad();
    await room.requestParticipants();
  }

  List<User> get _members => _room!
      .getParticipants()
      .where(
        (u) =>
            u.membership == Membership.join ||
            u.membership == Membership.invite,
      )
      .toList();

  /// Edits the saved relationship, or starts a new one involving [userId].
  Future<void> _add([String? userId]) async {
    final room = _room!;
    final me = room.client.userID!;
    final ids = _members.map<String>((u) => u.id).toList();
    final other = userId ?? ids.where((id) => id != me).firstOrNull;
    if (other == null) return;
    if (userId != null && userId != me) {
      return askRelationships(context, room, [userId]);
    }
    final second = other == me
        ? ids.where((id) => id != me).firstOrNull
        : other;
    if (second == null) return;
    await showRelationshipDialog(context, room, [
      RelationshipDraft(from: me, to: second),
    ], people: ids);
  }

  Future<void> _edit(GraphLink link) async {
    final room = _room!;
    if (!room.canEditRelationship(link.from, link.to)) return;
    await showRelationshipDialog(
      context,
      room,
      [RelationshipDraft(from: link.from, to: link.to, label: link.label)],
      canRemove: true,
      skipLabel: L10n.of(context).cancel,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final room = _room;
    if (room == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(l10n.youAreNoLongerParticipatingInThisChat)),
      );
    }
    return FutureBuilder(
      future: _loading,
      builder: (context, loading) => StreamBuilder(
        stream: room.client.onRoomState.stream.where(
          (update) => update.roomId == room.id,
        ),
        builder: (context, _) {
          final members = {for (final u in _members) u.id as String: u};
          final links = [
            for (final r in room.relationships)
              if (members.containsKey(r.from) && members.containsKey(r.to))
                GraphLink(
                  from: r.from,
                  to: r.to,
                  label: r.type.mutual ? r.label : '${r.label} of',
                  generation: r.type.generation,
                  mutual: r.type.mutual,
                ),
          ];
          final canWrite = room.canChangeStateEvent(relationshipEventType);
          final adminNotice =
              !room.membersCanAddRelationships &&
              room.canChangeStateEvent(EventTypes.RoomPowerLevels);
          return Scaffold(
            appBar: AppBar(
              title: Text(l10n.relationshipTree),
              actions: [
                if (canWrite)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.add),
                      label: Text(l10n.add),
                      onPressed: _add,
                    ),
                  ),
              ],
            ),
            body: Column(
              children: [
                Expanded(
                  child: loading.connectionState != ConnectionState.done
                      ? const Center(
                          child: CircularProgressIndicator.adaptive(),
                        )
                      : links.isEmpty
                      ? Center(child: Text(l10n.noRelationshipsYet))
                      : RelationshipGraph(
                          people: [
                            for (final u in members.values)
                              GraphPerson(
                                id: u.id,
                                name: u.calcDisplayname(),
                                avatar: u.avatarUrl,
                                isMe: u.id == room.client.userID,
                                invited: u.membership == Membership.invite,
                              ),
                          ],
                          links: links,
                          onTapPerson: (id) {
                            if (canWrite) _add(id);
                          },
                          onTapLink: (link) => _edit(
                            // The label carries " of"; save without it.
                            GraphLink(
                              from: link.from,
                              to: link.to,
                              label: room
                                  .relationshipBetween(link.from, link.to)!
                                  .label,
                            ),
                          ),
                        ),
                ),
                if (adminNotice)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      children: [
                        Text(l10n.onlyAdminsCanAdd),
                        TextButton(
                          onPressed: () => showFutureLoadingDialog(
                            context: context,
                            future: room.allowMembersToAddRelationships,
                          ),
                          child: Text(l10n.letEveryone),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
