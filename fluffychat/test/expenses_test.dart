// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/circle/expenses/ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

const a = '@a:x';
const b = '@b:x';
const c = '@c:x';

var _count = 0;

MatrixEvent event(String type, String sender, Map<String, Object?> content) {
  _count++;
  return MatrixEvent(
    type: type,
    content: content,
    senderId: UserId(sender),
    eventId: EventId('\$$_count'),
    originServerTs: DateTime(2026).add(Duration(minutes: _count)),
  );
}

void main() {
  test('equal shares lose no paise', () {
    final shares = equalShares(10000, [a, b, c]);
    expect(shares.values, [3334, 3333, 3333]);
    expect(equalShares(100, []), isEmpty);
  });

  test('settling up uses the fewest payments', () {
    // Taking the biggest debts first would need four payments here
    final transfers = settleUp({
      'a': 500,
      'b': 400,
      'c': -300,
      'd': -300,
      'e': -300,
    });
    expect(transfers, hasLength(4));
    // Two separate pairs and a three: 7 people, 4 payments
    expect(
      settleUp({
        'a': 700,
        'b': -700,
        'c': 200,
        'd': -200,
        'e': 900,
        'f': -400,
        'g': -500,
      }),
      hasLength(4),
    );
  });

  test('payments always clear every balance', () {
    final random = Random(1);
    for (var round = 0; round < 200; round++) {
      final people = 2 + random.nextInt(round % 10 == 0 ? 24 : 9);
      final balances = <String, int>{};
      var sum = 0;
      for (var i = 1; i < people; i++) {
        sum += balances['$i'] = random.nextInt(2001) - 1000;
      }
      balances['0'] = -sum;
      final transfers = settleUp(balances);
      expect(transfers.length, lessThan(people));
      for (final t in transfers) {
        expect(t.amount, isPositive);
        balances[t.from] = balances[t.from]! + t.amount;
        balances[t.to] = balances[t.to]! - t.amount;
      }
      expect(balances.values, everyElement(0));
    }
  });

  test('builds ledgers and leaves out what does not add up', () {
    final start = event(ledgerType, a, {
      'name': 'Goa',
      'members': [a, b, c],
    });
    Map<String, Object?> expense(Object paid, Object split) => {
      'ledger': start.eventId,
      'what': 'Dinner',
      'paid': paid,
      'split': split,
    };
    Map<String, Object?> payment(String from, String to, int amount) => {
      'ledger': start.eventId,
      'from': from,
      'to': to,
      'amount': amount,
    };

    final ledger = buildLedgers(
      [
        // Newest first, as the server sends them
        event(paymentType, c, payment(b, a, 100)), // not c's to say
        event(paymentType, b, payment(b, a, 100)),
        event(expenseType, a, expense({a: 300}, {a: 100, b: 100})), // short
        event(expenseType, '@stranger:x', expense({a: 2}, {a: 2})),
        event(expenseType, a, expense({a: 2}, {'@stranger:x': 2})),
        event(expenseType, a, expense('nonsense', {a: 2})),
        event(expenseType, a, expense({a: 300}, {a: 100, b: 100, c: 100})),
        start,
      ].reversed.toList()..shuffle(),
    ).single;

    expect(ledger.expenses, hasLength(1));
    expect(ledger.payments, hasLength(1));
    expect(ledger.total, 300);
    expect(ledger.balances, {a: 100, b: 0, c: -100});
    expect(settleUp(ledger.balances), [(from: c, to: a, amount: 100)]);
  });

  test('settled ledgers are past, but not a new empty one', () {
    final start = event(ledgerType, a, {
      'name': 'Cab',
      'members': [a, b],
    });
    final empty = buildLedgers([start]).single;
    expect(isPastLedger(empty, newest: true), isFalse);
    expect(isPastLedger(empty, newest: false), isTrue);

    final expense = event(expenseType, a, {
      'ledger': start.eventId,
      'paid': {a: 100},
      'split': {b: 100},
    });
    final owing = buildLedgers([start, expense]).single;
    expect(isPastLedger(owing, newest: false), isFalse);

    final payment = event(paymentType, b, {
      'ledger': start.eventId,
      'from': b,
      'to': a,
      'amount': 100,
    });
    final settled = buildLedgers([start, expense, payment]).single;
    expect(isPastLedger(settled, newest: true), isTrue);
  });

  test('reads typed amounts', () {
    expect(parseRupees('1,250.5'), 125050);
    expect(parseRupees('.07'), 7);
    expect(parseRupees('3500'), 350000);
    for (final wrong in ['', '.', 'abc', '-4', '1.234', '1e5', '1234567890']) {
      expect(parseRupees(wrong), isNull, reason: wrong);
    }
    expect(formatRupees(14583), '₹145.83');
    expect(formatRupees(-4460000), '₹44,600');
  });
}
