// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:matrix/matrix.dart';

/// Anything people want to be reminded of: a birthday, an anniversary, a trip.
/// `circle-backend/events.py` reads the same fields.
class CircleEvent {
  static const int maxTitleLength = 100;
  static const int maxDescriptionLength = 500;

  final String id;
  final String title;
  final String description;

  /// For yearly events, the first time it happened.
  final DateTime date;
  final bool yearly;

  /// The birthday of [owner]. The bot words its message for that.
  final bool birthday;
  final UserId owner;

  /// People who were added to the event. Those who accepted can change it too.
  /// The bot keeps track of the answers.
  final Set<UserId> withPeople;
  final Set<UserId> accepted;
  final Set<UserId> declined;

  /// Who is told on the day, once everyone in [withPeople] accepted.
  final Set<RoomId> groups;
  final Set<UserId> people;

  /// Set for the event of a whole group, which only its admins can change.
  final RoomId? group;

  const CircleEvent({
    required this.id,
    required this.title,
    required this.description,
    required this.date,
    required this.yearly,
    required this.birthday,
    required this.owner,
    this.withPeople = const {},
    this.accepted = const {},
    this.declined = const {},
    this.groups = const {},
    this.people = const {},
    this.group,
  });

  /// Returns null when [json] is not an event, e.g. because it was removed.
  static CircleEvent? fromJson(
    String id,
    Map<String, Object?> json, {
    required UserId fallbackOwner,
    RoomId? group,
  }) {
    final title = json.tryGet<String>('title')?.trim() ?? '';
    final day = json.tryGet<int>('day');
    final month = json.tryGet<int>('month');
    final year = json.tryGet<int>('year');
    if (title.isEmpty || day == null || month == null || year == null) {
      return null;
    }
    final date = DateTime(year, month, day);
    // DateTime turns 31 April into 1 May
    if (date.day != day || date.month != month) return null;
    final owner = json.tryGet<String>('owner');
    return CircleEvent(
      id: id,
      title: title,
      description: json.tryGet<String>('description')?.trim() ?? '',
      date: date,
      yearly: json.tryGet<bool>('yearly') ?? false,
      birthday: json.tryGet<bool>('birthday') ?? false,
      owner: owner == null ? fallbackOwner : UserId(owner),
      withPeople: _strings(json['with']).map(UserId.new).toSet(),
      accepted: _strings(json['accepted']).map(UserId.new).toSet(),
      declined: _strings(json['declined']).map(UserId.new).toSet(),
      groups: _strings(json['groups']).map(RoomId.new).toSet(),
      people: _strings(json['people']).map(UserId.new).toSet(),
      group: group,
    );
  }

  static Iterable<String> _strings(Object? list) =>
      list is List ? list.whereType<String>() : const [];

  Map<String, Object?> toJson() => {
    'title': title,
    'description': description,
    'day': date.day,
    'month': date.month,
    'year': date.year,
    'yearly': yearly,
    if (group == null) ...{
      'birthday': birthday,
      'owner': owner,
      'with': withPeople.toList(),
      'accepted': accepted.toList(),
      'declined': declined.toList(),
      'groups': groups.toList(),
      'people': people.toList(),
    },
  };

  /// Identifies the event among all others. Two groups may use the same [id].
  String get key => group == null ? id : '$group|$id';

  /// Whether [userId] was added and still has to accept.
  bool isInvitationFor(UserId userId) =>
      withPeople.contains(userId) && !accepted.contains(userId);

  Set<UserId> get waitingFor =>
      withPeople.difference(accepted).difference(declined);

  /// Birthdays are only on their owner's own list.
  String localizedTitle(L10n l10n) => birthday ? l10n.yourBirthday : title;

  /// The next time it happens, which can be today. Null when it is over.
  DateTime? next(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    if (!date.isBefore(today)) return date;
    if (!yearly) return null;
    final thisYear = _inYear(now.year);
    return thisYear.isBefore(today) ? _inYear(now.year + 1) : thisYear;
  }

  /// 29 February counts as the 28th in other years.
  DateTime _inYear(int year) {
    final lastDay = DateTime(year, date.month + 1, 0).day;
    return DateTime(
      year,
      date.month,
      date.day > lastDay ? lastDay : date.day,
    );
  }

  /// Whole days between two dates. In UTC, where every day has 24 hours.
  static int daysBetween(DateTime from, DateTime to) => DateTime.utc(
    to.year,
    to.month,
    to.day,
  ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
}
