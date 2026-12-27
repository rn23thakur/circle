// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/events/circle_event.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

const ram = UserId('@ram:circle.local');

CircleEvent? parse(Map<String, Object?> json) => CircleEvent.fromJson(
  'e1',
  {'title': 'Our anniversary', 'day': 27, 'month': 12, 'year': 2023, ...json},
  fallbackOwner: ram,
);

void main() {
  test('finds the next time of a yearly event', () {
    final event = parse({'yearly': true})!;
    expect(event.next(DateTime(2026, 12, 27, 23)), DateTime(2026, 12, 27));
    expect(event.next(DateTime(2026, 12, 28)), DateTime(2027, 12, 27));
  });

  test('other events are over after their date', () {
    final event = parse({})!;
    expect(event.next(DateTime(2023, 12, 27, 23)), DateTime(2023, 12, 27));
    expect(event.next(DateTime(2023, 12, 28)), null);
  });

  test('moves 29 February to the 28th in other years', () {
    final event = parse({'yearly': true, 'day': 29, 'month': 2, 'year': 2024})!;
    expect(event.next(DateTime(2027)), DateTime(2027, 2, 28));
    expect(event.next(DateTime(2028)), DateTime(2028, 2, 29));
  });

  test('ignores removed events and dates that do not exist', () {
    expect(CircleEvent.fromJson('e1', {}, fallbackOwner: ram), null);
    expect(parse({'day': 31, 'month': 4}), null);
  });

  test('knows who still has to accept', () {
    const shyam = UserId('@shyam:circle.local');
    const priya = UserId('@priya:circle.local');
    final event = parse({
      'with': [shyam, priya],
      'accepted': [priya],
    })!;
    expect(event.waitingFor, {shyam});
    expect(event.isInvitationFor(shyam), true);
    expect(event.isInvitationFor(priya), false);
    expect(event.isInvitationFor(ram), false);
  });

  test('survives a round trip', () {
    final event = parse({
      'birthday': true,
      'with': ['@shyam:circle.local'],
      'groups': ['!family'],
    })!;
    expect(parse(event.toJson())!.toJson(), event.toJson());
    expect(event.owner, ram);
  });
}
