// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/relationship_tree/graph_layout.dart';
import 'package:fluffychat/pages/relationship_tree/relationship_graph.dart';
import 'package:fluffychat/utils/relationships/relationship_catalog.dart';
import 'package:fluffychat/utils/relationships/room_relationships.dart';
import 'package:fluffychat/widgets/relationship_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

const me = '@test:fakeServer.notExisting';
const advait = '@advait:fakeServer.notExisting';
const priya = '@priya:fakeServer.notExisting';

// Room.setState stands in for a sync.
// ignore_for_file: invalid_use_of_internal_member

void main() {
  group('pair key', () {
    test('is the same from either side and never starts with @', () {
      expect(
        relationshipStateKey(me, advait),
        relationshipStateKey(advait, me),
      );
      expect(relationshipStateKey(me, advait), startsWith('rel:'));
    });
  });

  group('suggestions', () {
    final labels = relationshipCatalog.map((t) => t.label);

    test('put prefix matches first and stop at five', () {
      expect(suggestRelationships('da', labels).take(2), ['dad', 'daughter']);
      expect(suggestRelationships('a', labels), hasLength(5));
      expect(suggestRelationships(' ', labels), isEmpty);
    });
  });

  group('room state', () {
    late Client client;
    late Room room;

    Room roomWith({required int myLevel}) {
      final room = Room(
        id: RoomId('!tree:fakeServer.notExisting'),
        client: client,
      );
      room.setState(
        StrippedStateEvent(
          type: EventTypes.RoomPowerLevels,
          senderId: UserId(me),
          stateKey: '',
          content: {
            'users': {me: myLevel},
            'events': {relationshipEventType: 0},
          },
        ),
      );
      return room;
    }

    void addEdge(Map<String, Object?> content, String a, String b) =>
        room.setState(
          StrippedStateEvent(
            type: relationshipEventType,
            senderId: UserId(me),
            stateKey: relationshipStateKey(a, b),
            content: content,
          ),
        );

    setUp(() async {
      client = await prepareTestClient(loggedIn: true);
      room = roomWith(myLevel: 0);
    });

    tearDown(() => client.dispose());

    test('reads relationships and ignores removed ones', () {
      addEdge(
        {'from': me, 'to': advait, 'type_id': 'dad', 'label': 'dad'},
        me,
        advait,
      );
      addEdge({}, me, priya);

      expect(room.relationships, hasLength(1));
      final edge = room.relationshipBetween(advait, me)!;
      expect(edge.from, me);
      expect(edge.type.generation, 1);
      expect(room.relationshipBetween(me, priya), isNull);
    });

    test('the two people involved can edit, others cannot', () {
      expect(room.canEditRelationship(me, advait), isTrue);
      expect(room.canEditRelationship(advait, priya), isFalse);
    });

    test('admins can edit any pair', () {
      room = roomWith(myLevel: 100);
      expect(room.canEditRelationship(advait, priya), isTrue);
    });
  });

  group('layout', () {
    test('puts parents above children and partners in one row', () {
      final at = layoutRelationshipGraph([
        (from: 'aryan', to: 'advait', generation: 1),
        (from: 'aryan', to: 'priya', generation: 0),
        (from: 'ramesh', to: 'aryan', generation: 1),
      ]);
      expect(at['ramesh']!.y, lessThan(at['aryan']!.y));
      expect(at['aryan']!.y, at['priya']!.y);
      expect(at['aryan']!.y, lessThan(at['advait']!.y));
    });

    test('seats a friend next to the person they are linked to', () {
      final at = layoutRelationshipGraph([
        (from: 'dad', to: 'advait', generation: 1),
        (from: 'mom', to: 'meera', generation: 1),
        (from: 'dad', to: 'mom', generation: 0),
        (from: 'advait', to: 'meera', generation: 0),
        (from: 'kabir', to: 'advait', generation: 0),
      ]);
      expect((at['kabir']!.x - at['advait']!.x).abs(), columnSpacing);
    });

    test('survives a cycle', () {
      final at = layoutRelationshipGraph([
        (from: 'a', to: 'b', generation: 1),
        (from: 'b', to: 'c', generation: 1),
        (from: 'c', to: 'a', generation: 1),
      ]);
      expect(at, hasLength(3));
    });

    test('keeps unconnected families apart', () {
      final at = layoutRelationshipGraph([
        (from: 'a', to: 'b', generation: 0),
        (from: 'c', to: 'd', generation: 0),
      ]);
      expect(at.values.toSet(), hasLength(4));
    });
  });

  group('widgets', () {
    // Translations are loaded lazily, which needs real async in widget tests.
    setUpAll(() => L10n.delegate.load(const Locale('en')));

    Widget app(Widget home) => MaterialApp(
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: Scaffold(body: home),
    );

    testWidgets('dialog suggests as you type and fills the choice', (
      tester,
    ) async {
      final client = (await tester.runAsync(
        () => prepareTestClient(loggedIn: true),
      ))!;
      final room = Room(
        id: RoomId('!tree:fakeServer.notExisting'),
        client: client,
      );
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showRelationshipDialog(context, room, [
                RelationshipDraft(from: me, to: advait),
              ]),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('You'), findsOneWidget);
      expect(find.text('are'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'bes');
      await tester.pumpAndSettle();
      await tester.tap(find.text('best friend'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'best friend'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'gym buddy');
      await tester.pumpAndSettle();
      expect(find.text('Add "gym buddy"'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.swap_horiz_outlined));
      await tester.pumpAndSettle();
      expect(find.text('is'), findsOneWidget);
      expect(find.text('you'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      await tester.runAsync(client.dispose);
      // Let the client's last timers fire.
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('graph animates in and reports taps', (tester) async {
      String? tapped;
      await tester.pumpWidget(
        app(
          RelationshipGraph(
            people: const [
              GraphPerson(id: 'a', name: 'Aryan', isMe: true),
              GraphPerson(id: 'b', name: 'Advait', invited: true),
              GraphPerson(id: 'c', name: 'Kabir'),
            ],
            links: const [
              GraphLink(from: 'a', to: 'b', label: 'dad of', generation: 1),
              GraphLink(from: 'b', to: 'c', label: 'friend', mutual: true),
            ],
            onTapPerson: (id) => tapped = id,
            onTapLink: (_) {},
          ),
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      await tester.tapAt(
        tester.getCenter(find.text('Kabir')) - const Offset(0, 40),
      );
      expect(tapped, 'c');
      // The graph never settles, so take it down before the test ends.
      await tester.pumpWidget(const SizedBox());
    });
  });
}
