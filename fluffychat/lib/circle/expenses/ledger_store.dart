// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/circle/expenses/ledger.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// The ledgers of one room, shared by everything that shows them.
class LedgerStore extends ChangeNotifier {
  static const int _maxPages = 50;
  static final Expando<LedgerStore> _stores = Expando();

  final Room room;

  /// Null until the first load has finished.
  List<Ledger>? ledgers;
  bool failed = false;

  Future<void>? _loading;
  bool _stale = false;

  LedgerStore._(this.room) {
    room.client.onTimelineEvent.stream
        .where(
          (event) =>
              event.room.id == room.id &&
              {
                ledgerType,
                expenseType,
                paymentType,
                EventTypes.Redaction,
              }.contains(event.type),
        )
        .listen((_) => load());
    load();
  }

  factory LedgerStore.of(Room room) => _stores[room] ??= LedgerStore._(room);

  /// The event types are hidden in encrypted rooms, so nothing can be found.
  static bool isSupported(Room room) => !room.isDirectChat && !room.encrypted;

  String get me => room.client.userID!;

  Ledger? ledger(String id) =>
      ledgers?.where((ledger) => ledger.id == id).firstOrNull;

  String nameOf(String userId) =>
      room.unsafeGetUserFromMemoryOrFallback(UserId(userId)).calcDisplayname();

  List<String> byName(Iterable<String> userIds) => userIds.toList()
    ..sort(
      (a, b) => nameOf(a).toLowerCase().compareTo(nameOf(b).toLowerCase()),
    );

  /// Completes once the ledgers include everything sent before this call.
  Future<void> load() {
    // A change that arrives while loading may be missing from the answer
    _stale = true;
    return _loading ??= _load();
  }

  Future<void> _load() async {
    try {
      do {
        _stale = false;
        ledgers = buildLedgers(await _fetch());
      } while (_stale);
      failed = false;
    } catch (e, s) {
      Logs().w('Unable to load expenses', e, s);
      failed = true;
    } finally {
      _loading = null;
      notifyListeners();
    }
  }

  Future<List<MatrixEvent>> _fetch() async {
    final events = <MatrixEvent>[];
    String? from;
    for (var page = 0; page < _maxPages; page++) {
      final response = await room.client.getRoomEvents(
        room.id,
        Direction.b,
        from: from,
        limit: 100,
        filter: jsonEncode({
          'types': [ledgerType, expenseType, paymentType],
        }),
      );
      events.addAll(response.chunk);
      from = response.end;
      if (from == null) break;
    }
    return events;
  }

  Future<String> _send(String type, Map<String, Object?> content) async {
    final eventId = await room.client.sendMessage(
      room.id,
      type,
      room.client.generateUniqueTransactionId(),
      content,
    );
    await load();
    return eventId;
  }

  /// Returns the new ledger's id.
  Future<String> start(String name, List<String> members) =>
      _send(ledgerType, {'name': name, 'members': members, 'body': name});

  Future<void> addExpense(
    Ledger ledger, {
    required String what,
    required Map<String, int> paid,
    required Map<String, int> split,
  }) => _send(expenseType, {
    'ledger': ledger.id,
    'what': what,
    'paid': paid,
    'split': split,
  });

  Future<void> markPaid(Ledger ledger, Transfer transfer) =>
      _send(paymentType, {
        'ledger': ledger.id,
        'from': transfer.from,
        'to': transfer.to,
        'amount': transfer.amount,
      });

  /// Removes an expense or a payment.
  Future<void> remove(String eventId) async {
    await room.redactEvent(EventId(eventId));
    await load();
  }
}
