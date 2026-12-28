// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/circle/events/event_store.dart';
import 'package:fluffychat/circle/vault/vault_document.dart';
import 'package:matrix/matrix.dart';

/// Where the documents of a vault are kept. Newest documents come first.
abstract class VaultStore {
  /// Null for the user's own vault.
  Room? get group;

  bool get canAdd;

  bool canRemove(VaultDocument document);

  /// Fires when the vault may have changed somewhere else.
  Stream<void> get changes;

  Future<List<VaultDocument>> load();

  Future<void> add(VaultDocument document);

  /// Changes the name and the folder.
  Future<void> edit(VaultDocument document);

  Future<void> remove(VaultDocument document);
}

/// The user's own documents. The list is in their Matrix account data, which
/// Synapse shows to nobody else.
class PersonalVault implements VaultStore {
  static const String dataType = 'circle.vault';

  final Client client;

  const PersonalVault(this.client);

  @override
  Room? get group => null;

  @override
  bool get canAdd => true;

  @override
  bool canRemove(VaultDocument document) => true;

  @override
  Stream<void> get changes => client.onSync.stream.where(
    (sync) => sync.accountData?.any((data) => data.type == dataType) ?? false,
  );

  Future<List<Map<String, Object?>>> _loadRaw() async {
    try {
      final data = await client.getAccountData(client.userID!, dataType);
      final documents = data['documents'];
      if (documents is! List) return [];
      return documents.whereType<Map<String, Object?>>().toList();
    } on MatrixException catch (e) {
      // Nothing was saved yet
      if (e.errcode == 'M_NOT_FOUND') return [];
      rethrow;
    }
  }

  Future<void> _save(List<Map<String, Object?>> documents) => client
      .setAccountData(client.userID!, dataType, {'documents': documents});

  @override
  Future<List<VaultDocument>> load() async => (await _loadRaw())
      .map(
        (json) => VaultDocument.fromJson(
          json,
          id: json.tryGet<String>('id') ?? '',
          addedBy: client.userID!,
          addedAt: DateTime.fromMillisecondsSinceEpoch(
            json.tryGet<int>('added_at') ?? 0,
          ),
        ),
      )
      .whereType<VaultDocument>()
      .toList();

  @override
  Future<void> add(VaultDocument document) async => _save([
    {
      'id': client.generateUniqueTransactionId(),
      'added_at': document.addedAt.millisecondsSinceEpoch,
      ...document.toJson(),
    },
    ...await _loadRaw(),
  ]);

  @override
  Future<void> edit(VaultDocument document) async => _save([
    for (final json in await _loadRaw())
      json['id'] == document.id ? {...json, ...document.toJson()} : json,
  ]);

  @override
  Future<void> remove(VaultDocument document) async => _save(
    (await _loadRaw())..removeWhere((json) => json['id'] == document.id),
  );
}

/// The documents a whole group shares. Every document is one event in the
/// group, which the chat doesn't show. Any member can add documents and put
/// them into another folder.
class GroupVault implements VaultStore {
  static const String documentType = 'circle.vault.document';
  static const String editType = 'circle.vault.edit';
  static const int _maxPages = 20;

  @override
  final Room group;

  const GroupVault(this.group);

  /// The event types are hidden in encrypted groups, so nothing can be found.
  static bool isSupported(Room room) =>
      room.membership == Membership.join &&
      !room.isSpace &&
      !room.isDirectChat &&
      !room.encrypted &&
      !EventStore.isChat(room);

  static List<GroupVault> allOf(Client client) =>
      client.rooms.where(isSupported).map(GroupVault.new).toList();

  @override
  bool get canAdd => group.canSendEvent(documentType);

  @override
  bool canRemove(VaultDocument document) =>
      document.addedBy == group.client.userID || group.canRedact;

  @override
  Stream<void> get changes => group.client.onTimelineEvent.stream.where(
    (event) =>
        event.room.id == group.id &&
        {documentType, editType, EventTypes.Redaction}.contains(event.type),
  );

  @override
  Future<List<VaultDocument>> load() async {
    final events = <MatrixEvent>[];
    String? from;
    for (var page = 0; page < _maxPages; page++) {
      final response = await group.client.getRoomEvents(
        group.id,
        Direction.b,
        from: from,
        limit: 100,
        filter: jsonEncode({
          'types': [documentType, editType],
        }),
      );
      events.addAll(response.chunk);
      from = response.end;
      if (from == null) break;
    }
    return readDocuments(events, group.id);
  }

  /// Reads documents from events which are sorted from new to old.
  static List<VaultDocument> readDocuments(
    List<MatrixEvent> events,
    RoomId group,
  ) {
    final edits = <String, Map<String, Object?>>{};
    final documents = <VaultDocument>[];
    for (final event in events) {
      if (event.type == editType) {
        final id = event.content.tryGet<String>('document');
        // Only the newest one counts
        if (id != null) edits.putIfAbsent(id, () => event.content);
      } else if (event.type == documentType) {
        final document = VaultDocument.fromJson(
          event.content,
          id: event.eventId,
          addedBy: event.senderId,
          addedAt: event.originServerTs,
          group: group,
        );
        if (document == null) continue;
        final edit = edits[document.id];
        final name = VaultDocument.cleanName(
          edit?.tryGet<String>('name') ?? '',
        );
        documents.add(
          edit == null
              ? document
              : document.copyWith(
                  name: name.isEmpty ? null : name,
                  folder: VaultFolder.parse(edit['folder']),
                ),
        );
      }
    }
    return documents;
  }

  Future<void> _send(String type, Map<String, Object?> content) =>
      group.client.sendMessage(
        group.id,
        type,
        group.client.generateUniqueTransactionId(),
        content,
      );

  @override
  Future<void> add(VaultDocument document) =>
      _send(documentType, document.toJson());

  @override
  Future<void> edit(VaultDocument document) => _send(editType, {
    'document': document.id,
    'name': document.name,
    'folder': document.folder.name,
  });

  @override
  Future<void> remove(VaultDocument document) =>
      group.redactEvent(EventId(document.id));
}
