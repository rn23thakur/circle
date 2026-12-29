// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/events/circle_event.dart';
import 'package:matrix/matrix.dart';

/// A person or group that can be chosen in the event form.
typedef EventContact = ({String id, String name, Uri? avatar});

/// Who the user can add to an event or have reminded.
typedef EventContacts = ({
  List<EventContact> people,
  List<EventContact> groups,
});

/// The user's events, and those of their groups.
///
/// The user's own are kept as room state in their private chat with the Circle
/// bot, so nobody else can read them. The bot gives a copy to the people who
/// were added. Events of a group are kept in the group, where the server lets
/// only admins change them. The bot tells everyone on the day.
class EventStore {
  static const String eventType = 'circle.event';
  static const String _roomType = 'circle.events';

  final Client client;

  const EventStore(this.client);

  UserId get _botId => UserId('@circle-bot:${client.userID?.domain ?? ''}');

  List<Room> get _chats => client.rooms
      .where(
        (room) =>
            room.membership == Membership.join && isChat(room),
      )
      .toList();

  /// The private chat with the bot, which isn't a group.
  static bool isChat(Room room) =>
      room.getState(EventTypes.RoomCreate)?.content.tryGet<String>('type') ==
      _roomType;

  Map<String, StrippedStateEvent> _statesOf(Room chat) =>
      chat.states[eventType] ?? {};

  List<CircleEvent> get events => [
    for (final chat in _chats)
      for (final MapEntry(key: id, value: state) in _statesOf(chat).entries)
        ?CircleEvent.fromJson(
          id,
          state.content,
          fallbackOwner: client.userID!,
        ),
    for (final group in _groups)
      for (final MapEntry(key: id, value: state) in _statesOf(group).entries)
        ?CircleEvent.fromJson(
          id,
          state.content,
          fallbackOwner: UserId(state.senderId),
          group: group.id,
        ),
  ];

  List<Room> get _groups => client.rooms
      .where(
        (room) =>
            room.membership == Membership.join &&
            !room.isSpace &&
            !room.isDirectChat &&
            !isChat(room),
      )
      .toList();

  /// Groups in which the user may set events.
  List<Room> get ownGroups => _groups
      .where((group) => group.canChangeStateEvent(eventType))
      .toList();

  bool canChange(CircleEvent event) {
    final groupId = event.group;
    return groupId == null
        ? !event.isInvitationFor(client.userID!)
        : client.getRoomById(groupId)?.canChangeStateEvent(eventType) ?? false;
  }

  /// The name of anyone the user shares a room with.
  String nameOf(UserId userId) =>
      client.rooms
          .where(
            (room) => room.getState(EventTypes.RoomMember, userId) != null,
          )
          .firstOrNull
          ?.unsafeGetUserFromMemoryOrFallback(userId)
          .calcDisplayname() ??
      userId.localpart;

  /// The bot makes this chat for people who were added to an event before they
  /// had one, so there is no need to ask about its invitation.
  Future<void> acceptChat() async {
    final invites = client.rooms.where(
      (room) =>
          room.membership == Membership.invite &&
          room.getState(EventTypes.RoomMember, client.userID!)?.senderId ==
              _botId,
    );
    for (final chat in invites.toList()) {
      await chat.join();
    }
  }

  /// The private chat with the bot, if there is one already.
  Room? get botChat => _chats.firstOrNull;

  Future<Room> createBotChat() async => botChat ?? await _createChat();

  Future<Room> _createChat() async {
    final roomId = await client.createRoom(
      invite: [_botId],
      isDirect: true,
      // Lets the bot write to the chat as well
      preset: CreateRoomPreset.trustedPrivateChat,
      creationContent: {'type': _roomType},
    );
    var chat = client.getRoomById(roomId);
    if (chat == null || chat.membership != Membership.join) {
      await client.waitForRoomInSync(roomId, join: true);
      chat = client.getRoomById(roomId);
    }
    await chat!.addToDirectChat(_botId);
    return chat;
  }

  /// People the user has a chat or a group with.
  Future<EventContacts> loadContacts(
    String Function(Room group) nameOfGroup,
  ) async {
    final people = <UserId, EventContact>{};
    final groups = <EventContact>[];
    // A copy, because a sync can change the list while we wait
    for (final room in client.rooms.toList()) {
      if (room.membership != Membership.join || room.isSpace) continue;
      final members = await room.requestParticipants([
        Membership.join,
        Membership.invite,
      ]);
      for (final member in members) {
        if (member.id == client.userID || member.id == _botId) continue;
        people[member.id] = (
          id: member.id,
          name: member.calcDisplayname(),
          avatar: member.avatarUrl,
        );
      }
      if (room.isDirectChat) continue;
      // Only the bot can send reminders to a group
      if (room.canInvite || members.any((member) => member.id == _botId)) {
        groups.add((
          id: room.id,
          name: nameOfGroup(room),
          avatar: room.avatar,
        ));
      }
    }
    int byName(EventContact a, EventContact b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return (
      people: people.values.toList()..sort(byName),
      groups: groups..sort(byName),
    );
  }

  Future<void> save(CircleEvent event) async {
    for (final groupId in {...event.groups, ?event.group}) {
      final group = client.getRoomById(groupId);
      if (group == null) continue;
      final members = await group.requestParticipants([
        Membership.join,
        Membership.invite,
      ]);
      if (!members.any((member) => member.id == _botId)) {
        await group.invite(_botId);
      }
    }
    await _write(event, event.toJson());
  }

  /// Removes it for everyone who was added to it.
  Future<void> remove(CircleEvent event) => _write(event, {});

  /// Answers an invitation. The bot tells the owner.
  Future<void> answer(CircleEvent event, {required bool accept}) => _write(
    event,
    accept
        ? {
            ...event.toJson(),
            'accepted': [...event.accepted, client.userID!],
          }
        : {},
  );

  Future<void> _write(CircleEvent event, Map<String, Object?> content) async {
    final id = event.id;
    final group = event.group;
    if (group != null) {
      await client.setRoomStateWithKey(group, eventType, id, content);
      return;
    }
    final chats = _chats;
    final chat =
        chats.where((chat) => _statesOf(chat).containsKey(id)).firstOrNull ??
        chats.firstOrNull ??
        await _createChat();
    await client.setRoomStateWithKey(chat.id, eventType, id, content);
  }
}
