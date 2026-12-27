// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:intl/intl.dart';
import 'package:matrix/matrix.dart';

/// A ledger is the event that posts its card in the chat. Expenses and payments
/// are events that point back to it. All amounts are in paise.
const String ledgerType = 'circle.ledger';
const String expenseType = 'circle.ledger.expense';
const String paymentType = 'circle.ledger.payment';

class Expense {
  final String id;
  final String addedBy;
  final DateTime addedAt;
  final String what;
  final Map<String, int> paid;
  final Map<String, int> split;

  const Expense({
    required this.id,
    required this.addedBy,
    required this.addedAt,
    required this.what,
    required this.paid,
    required this.split,
  });

  int get total => _sum(paid);
}

class Payment {
  final String id;
  final String addedBy;
  final DateTime addedAt;
  final String from;
  final String to;
  final int amount;

  const Payment({
    required this.id,
    required this.addedBy,
    required this.addedAt,
    required this.from,
    required this.to,
    required this.amount,
  });
}

/// A payment that would bring two people closer to being settled up.
typedef Transfer = ({String from, String to, int amount});

class Ledger {
  final String id;
  final String name;
  final List<String> members;

  /// Both are oldest first.
  final List<Expense> expenses = [];
  final List<Payment> payments = [];

  Ledger({required this.id, required this.name, required this.members});

  int get total => expenses.fold(0, (sum, e) => sum + e.total);

  /// Positive: is owed money. Negative: owes money.
  Map<String, int> get balances {
    final balances = {for (final member in members) member: 0};
    void change(String member, int amount) =>
        balances[member] = (balances[member] ?? 0) + amount;
    for (final expense in expenses) {
      expense.paid.forEach(change);
      expense.split.forEach((member, amount) => change(member, -amount));
    }
    for (final payment in payments) {
      change(payment.from, payment.amount);
      change(payment.to, -payment.amount);
    }
    return balances;
  }
}

/// Whether a ledger belongs in the history: nobody owes anything in it. The
/// newest one stays out while it is still empty.
bool isPastLedger(Ledger ledger, {required bool newest}) =>
    ledger.balances.values.every((balance) => balance == 0) &&
    (ledger.expenses.isNotEmpty || !newest);

int _sum(Map<String, int> amounts) => amounts.values.fold(0, (a, b) => a + b);

/// Splits [total] so that the shares differ by at most one paisa.
Map<String, int> equalShares(int total, List<String> people) {
  if (people.isEmpty) return {};
  final base = total ~/ people.length;
  final rest = total - base * people.length;
  return {
    for (final (i, person) in people.indexed) person: base + (i < rest ? 1 : 0),
  };
}

/// Finding the fewest payments takes time that doubles with every person, so
/// bigger groups get a quick answer which may use a few more payments.
const int _maxExactPeople = 16;

/// The payments that settle all balances. A group of people whose balances add
/// up to zero needs one payment less than it has people, so the fewest payments
/// come from cutting everyone into as many such groups as possible.
List<Transfer> settleUp(Map<String, int> balances) {
  final people = balances.keys.where((p) => balances[p] != 0).toList();
  final groups = people.length > _maxExactPeople
      ? [people]
      : _zeroSumGroups(people, balances);
  return [for (final group in groups) ..._settleGroup(group, balances)];
}

List<List<String>> _zeroSumGroups(
  List<String> people,
  Map<String, int> balances,
) {
  final full = (1 << people.length) - 1;
  // For every set of people: its sum, how many zero-sum groups it can hold, and
  // which person to take away to get the best smaller set.
  final sum = List.filled(full + 1, 0);
  final best = List.filled(full + 1, 0);
  final pick = List.filled(full + 1, 0);
  for (var set = 1; set <= full; set++) {
    var most = -1;
    for (var i = 0; i < people.length; i++) {
      if (set & (1 << i) == 0) continue;
      final smaller = set ^ (1 << i);
      sum[set] = sum[smaller] + balances[people[i]]!;
      if (best[smaller] > most) {
        most = best[smaller];
        pick[set] = i;
      }
    }
    best[set] = most + (sum[set] == 0 ? 1 : 0);
  }

  final groups = <List<String>>[];
  var group = <String>[];
  for (var set = full; set > 0;) {
    group.add(people[pick[set]]);
    set ^= 1 << pick[set];
    if (sum[set] == 0) {
      groups.add(group);
      group = [];
    }
  }
  return groups;
}

List<Transfer> _settleGroup(List<String> group, Map<String, int> balances) {
  final left = {for (final person in group) person: balances[person]!};
  final transfers = <Transfer>[];
  while (true) {
    final from = group.where((p) => left[p]! < 0).firstOrNull;
    final to = group.where((p) => left[p]! > 0).firstOrNull;
    if (from == null || to == null) return transfers;
    final amount = -left[from]! < left[to]! ? -left[from]! : left[to]!;
    left[from] = left[from]! + amount;
    left[to] = left[to]! - amount;
    transfers.add((from: from, to: to, amount: amount));
  }
}

/// Reads ledgers from room events, in any order. Anyone in the room can send
/// these events, so whatever doesn't add up is left out. Newest ledgers first.
List<Ledger> buildLedgers(Iterable<MatrixEvent> events) {
  final sorted = events.toList()
    ..sort((a, b) => a.originServerTs.compareTo(b.originServerTs));
  final ledgers = <String, Ledger>{};
  for (final event in sorted.where((e) => e.type == ledgerType)) {
    final name = event.content.tryGet<String>('name');
    final members = event.content
        .tryGetList<String>('members')
        ?.toSet()
        .toList();
    if (name == null || members == null || members.isEmpty) continue;
    ledgers[event.eventId] = Ledger(
      id: event.eventId,
      name: name,
      members: members,
    );
  }

  for (final event in sorted) {
    final ledger = ledgers[event.content.tryGet<String>('ledger')];
    final sender = event.senderId;
    if (ledger == null || !ledger.members.contains(sender)) continue;

    if (event.type == expenseType) {
      final paid = _amounts(event.content['paid'], ledger.members);
      final split = _amounts(event.content['split'], ledger.members);
      if (paid == null || split == null) continue;
      if (_sum(paid) <= 0 || _sum(paid) != _sum(split)) continue;
      ledger.expenses.add(
        Expense(
          id: event.eventId,
          addedBy: sender,
          addedAt: event.originServerTs,
          what: event.content.tryGet<String>('what') ?? '',
          paid: paid,
          split: split,
        ),
      );
    } else if (event.type == paymentType) {
      final from = event.content.tryGet<String>('from');
      final to = event.content.tryGet<String>('to');
      final amount = event.content.tryGet<int>('amount');
      if (from == null || to == null || amount == null) continue;
      // Only the two people involved can say that money changed hands
      if (amount <= 0 || from == to || (sender != from && sender != to)) {
        continue;
      }
      if (!ledger.members.contains(from) || !ledger.members.contains(to)) {
        continue;
      }
      ledger.payments.add(
        Payment(
          id: event.eventId,
          addedBy: sender,
          addedAt: event.originServerTs,
          from: from,
          to: to,
          amount: amount,
        ),
      );
    }
  }
  return ledgers.values.toList().reversed.toList();
}

Map<String, int>? _amounts(Object? json, List<String> members) {
  if (json is! Map) return null;
  final amounts = <String, int>{};
  for (final MapEntry(:key, :value) in json.entries) {
    if (!members.contains(key) || value is! int || value < 0) return null;
    amounts[key as String] = value;
  }
  return amounts;
}

String formatRupees(int paise) => NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: paise % 100 == 0 ? 0 : 2,
).format(paise.abs() / 100);

/// The paise in a typed amount such as "1,250.50", or null if it isn't one.
int? parseRupees(String text) {
  final match = RegExp(
    r'^(\d{0,9})(?:\.(\d{0,2}))?$',
  ).firstMatch(text.replaceAll(',', '').trim());
  if (match == null) return null;
  final rupees = match[1]!;
  final paise = match[2] ?? '';
  if (rupees.isEmpty && paise.isEmpty) return null;
  return int.parse(rupees.isEmpty ? '0' : rupees) * 100 +
      int.parse(paise.padRight(2, '0'));
}
