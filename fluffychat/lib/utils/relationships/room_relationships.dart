// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/relationships/relationship_catalog.dart';
import 'package:matrix/matrix.dart';

const relationshipEventType = 'local.circle.relationship';
const relationshipTypeEventType = 'local.circle.relationship_type';
const maxRelationshipLabelLength = 40;

class Relationship {
  final String from;
  final String to;
  final String typeId;
  final String label;

  const Relationship({
    required this.from,
    required this.to,
    required this.typeId,
    required this.label,
  });

  RelationshipType get type => relationshipCatalog.firstWhere(
    (t) => t.id == typeId,
    orElse: () => RelationshipType(typeId, label),
  );

  bool involves(String userId) => from == userId || to == userId;
}

/// One key per pair, so there is one relationship between two people. It must
/// not start with "@": the server reserves such keys for that user.
String relationshipStateKey(String a, String b) =>
    a.compareTo(b) < 0 ? 'rel:$a|$b' : 'rel:$b|$a';

extension RoomRelationships on Room {
  bool get supportsRelationships => !isDirectChat && !isSpace;

  List<Relationship> get relationships => [
    for (final event in (states[relationshipEventType] ?? {}).values)
      if (event.content case {
        'from': final String from,
        'to': final String to,
        'type_id': final String typeId,
        'label': final String label,
      })
        Relationship(from: from, to: to, typeId: typeId, label: label),
  ];

  Relationship? relationshipBetween(String a, String b) {
    final key = relationshipStateKey(a, b);
    return relationships
        .where((r) => relationshipStateKey(r.from, r.to) == key)
        .firstOrNull;
  }

  /// Built-in labels followed by the ones this group added.
  List<String> get relationshipLabels => {
    ...relationshipCatalog.map((t) => t.label),
    for (final event in (states[relationshipTypeEventType] ?? {}).values)
      if (event.content case {'label': final String label}) label,
  }.toList();

  /// The two people involved and group admins. Only the app enforces this.
  bool canEditRelationship(String a, String b) =>
      supportsRelationships &&
      canChangeStateEvent(relationshipEventType) &&
      (a == client.userID || b == client.userID || ownPowerLevel.level >= 100);

  Future<void> setRelationship(String from, String to, String input) async {
    final label = input.trim();
    var type = relationshipCatalog
        .where((t) => t.label.toLowerCase() == label.toLowerCase())
        .firstOrNull;
    if (type == null) {
      type = RelationshipType('custom:${label.toLowerCase()}', label);
      if (!relationshipLabels.contains(label) &&
          canChangeStateEvent(relationshipTypeEventType)) {
        await client.setRoomStateWithKey(
          id,
          relationshipTypeEventType,
          type.id,
          {'label': label},
        );
      }
    }
    await client.setRoomStateWithKey(
      id,
      relationshipEventType,
      relationshipStateKey(from, to),
      {'from': from, 'to': to, 'type_id': type.id, 'label': type.label},
    );
  }

  Future<void> removeRelationship(String a, String b) =>
      client.setRoomStateWithKey(
        id,
        relationshipEventType,
        relationshipStateKey(a, b),
        {},
      );

  bool get membersCanAddRelationships {
    final content = getState(EventTypes.RoomPowerLevels)?.content ?? {};
    final events = content.tryGetMap<String, Object?>('events') ?? {};
    final needed =
        events.tryGet<int>(relationshipEventType) ??
        content.tryGet<int>('state_default') ??
        50;
    return needed <= (content.tryGet<int>('users_default') ?? 0);
  }

  Future<void> allowMembersToAddRelationships() async {
    final content = Map<String, Object?>.from(
      getState(EventTypes.RoomPowerLevels)?.content ?? {},
    );
    final level = content.tryGet<int>('users_default') ?? 0;
    content['events'] = {
      ...content.tryGetMap<String, Object?>('events') ?? {},
      relationshipEventType: level,
      relationshipTypeEventType: level,
    };
    await client.setRoomStateWithKey(
      id,
      EventTypes.RoomPowerLevels,
      '',
      content,
    );
  }
}
