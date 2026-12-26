// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// A relationship read as "`from` is `label` of `to`".
class RelationshipType {
  final String id;
  final String label;

  /// Rows that `to` sits below `from` in the tree: a dad is 1 above his child.
  final int generation;

  /// Reads the same both ways, so it needs no arrow.
  final bool mutual;

  const RelationshipType(
    this.id,
    this.label, {
    this.generation = 0,
    this.mutual = false,
  });
}

/// Ids are stored in room state, so never rename them.
const relationshipCatalog = <RelationshipType>[
  RelationshipType('dad', 'dad', generation: 1),
  RelationshipType('mom', 'mom', generation: 1),
  RelationshipType('son', 'son', generation: -1),
  RelationshipType('daughter', 'daughter', generation: -1),
  RelationshipType('brother', 'brother'),
  RelationshipType('sister', 'sister'),
  RelationshipType('grandparent', 'grandparent', generation: 2),
  RelationshipType('grandchild', 'grandchild', generation: -2),
  RelationshipType('uncle', 'uncle', generation: 1),
  RelationshipType('aunt', 'aunt', generation: 1),
  RelationshipType('nephew', 'nephew', generation: -1),
  RelationshipType('niece', 'niece', generation: -1),
  RelationshipType('cousin', 'cousin', mutual: true),
  RelationshipType('chacha', 'chacha', generation: 1),
  RelationshipType('chachi', 'chachi', generation: 1),
  RelationshipType('mama', 'mama', generation: 1),
  RelationshipType('mami', 'mami', generation: 1),
  RelationshipType('bua', 'bua', generation: 1),
  RelationshipType('masi', 'masi', generation: 1),
  RelationshipType('nana', 'nana', generation: 2),
  RelationshipType('nani', 'nani', generation: 2),
  RelationshipType('dada', 'dada', generation: 2),
  RelationshipType('dadi', 'dadi', generation: 2),
  RelationshipType('bhabhi', 'bhabhi'),
  RelationshipType('jija', 'jija'),
  RelationshipType('husband', 'husband'),
  RelationshipType('wife', 'wife'),
  RelationshipType('partner', 'partner', mutual: true),
  RelationshipType('boyfriend', 'boyfriend'),
  RelationshipType('girlfriend', 'girlfriend'),
  RelationshipType('fiance', 'fiancé'),
  RelationshipType('fiancee', 'fiancée'),
  RelationshipType('friend', 'friend', mutual: true),
  RelationshipType('best_friend', 'best friend', mutual: true),
  RelationshipType('homie', 'homie', mutual: true),
  RelationshipType('roommate', 'roommate', mutual: true),
  RelationshipType('colleague', 'colleague', mutual: true),
];

/// Up to [limit] labels containing [query], those starting with it first.
List<String> suggestRelationships(
  String query,
  Iterable<String> labels, {
  int limit = 5,
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return [];
  final hits = labels.where((l) => l.toLowerCase().contains(q)).toList();
  return [
    ...hits.where((l) => l.toLowerCase().startsWith(q)),
    ...hits.where((l) => !l.toLowerCase().startsWith(q)),
  ].take(limit).toList();
}
