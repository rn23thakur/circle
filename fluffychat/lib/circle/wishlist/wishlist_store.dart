// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/circle/wishlist/wish.dart';
import 'package:matrix/matrix.dart';

/// Where a wishlist is kept. Newest wishes come first.
abstract class WishlistStore {
  bool get canAdd;

  bool canRemove(Wish wish);

  /// Fires when someone else may have changed the list.
  Stream<void> get changes;

  Future<List<Wish>> load();

  Future<void> add(Wish wish);

  Future<void> remove(Wish wish);
}

/// One user's own wishlist, kept in their Matrix profile.
///
/// Synapse lets only the owner write it. With the settings from
/// `scripts/setup-synapse.sh`, only people who share a group can read it.
class PersonalWishlist implements WishlistStore {
  static const String profileKey = 'circle.wishlist';

  final Client client;
  final UserId userId;

  const PersonalWishlist(this.client, this.userId);

  bool get _isOwn => userId == client.userID;

  @override
  bool get canAdd => _isOwn;

  @override
  bool canRemove(Wish wish) => _isOwn;

  @override
  Stream<void> get changes => const Stream.empty();

  Future<List<Map<String, Object?>>> _loadRaw() async {
    try {
      final field = await client.getProfileField(userId, profileKey);
      final items = field[profileKey];
      if (items is! List) return [];
      return items.whereType<Map<String, Object?>>().toList();
    } on MatrixException catch (e) {
      // The user has no wishlist yet
      if (e.errcode == 'M_NOT_FOUND') return [];
      rethrow;
    }
  }

  Future<void> _save(List<Map<String, Object?>> items) =>
      client.setProfileField(userId, profileKey, {profileKey: items});

  @override
  Future<List<Wish>> load() async => (await _loadRaw())
      .map(
        (json) => Wish.fromJson(
          json,
          id: json.tryGet<String>('id') ?? '',
          addedBy: userId,
          addedAt: DateTime.fromMillisecondsSinceEpoch(
            json.tryGet<int>('added_at') ?? 0,
          ),
        ),
      )
      .whereType<Wish>()
      .toList();

  @override
  Future<void> add(Wish wish) async => _save([
    {
      'id': client.generateUniqueTransactionId(),
      'added_at': wish.addedAt.millisecondsSinceEpoch,
      ...wish.toJson(),
    },
    ...await _loadRaw(),
  ]);

  @override
  Future<void> remove(Wish wish) async =>
      _save((await _loadRaw())..removeWhere((json) => json['id'] == wish.id));
}

/// The wishlist a whole group shares. Every wish is one event in the room, so
/// any member can add wishes. This is separate from the members' own lists.
class GroupWishlist implements WishlistStore {
  static const String eventType = 'circle.wishlist.item';
  static const int _maxPages = 20;

  final Room room;

  const GroupWishlist(this.room);

  /// The event type is hidden in encrypted rooms, so wishes can't be found.
  bool get isSupported => !room.encrypted;

  @override
  bool get canAdd => isSupported && room.canSendEvent(eventType);

  @override
  bool canRemove(Wish wish) =>
      wish.addedBy == room.client.userID || room.canRedact;

  @override
  Stream<void> get changes => room.client.onTimelineEvent.stream.where(
    (event) =>
        event.room.id == room.id &&
        {eventType, EventTypes.Redaction}.contains(event.type),
  );

  @override
  Future<List<Wish>> load() async {
    final wishes = <Wish>[];
    String? from;
    for (var page = 0; page < _maxPages; page++) {
      final response = await room.client.getRoomEvents(
        room.id,
        Direction.b,
        from: from,
        limit: 100,
        filter: jsonEncode({
          'types': [eventType],
        }),
      );
      wishes.addAll(
        response.chunk
            .map(
              (event) => Wish.fromJson(
                event.content,
                id: event.eventId,
                addedBy: event.senderId,
                addedAt: event.originServerTs,
              ),
            )
            .whereType<Wish>(),
      );
      from = response.end;
      if (from == null) break;
    }
    return wishes;
  }

  @override
  Future<void> add(Wish wish) => room.client.sendMessage(
    room.id,
    eventType,
    room.client.generateUniqueTransactionId(),
    wish.toJson(),
  );

  @override
  Future<void> remove(Wish wish) => room.redactEvent(EventId(wish.id));
}
