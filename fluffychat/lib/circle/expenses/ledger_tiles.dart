// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/expenses/expense_style.dart';
import 'package:fluffychat/circle/expenses/ledger.dart';
import 'package:fluffychat/circle/expenses/ledger_panel.dart';
import 'package:fluffychat/circle/expenses/ledger_store.dart';
import 'package:fluffychat/circle/expenses/new_ledger_sheet.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The room's ledgers in the chat details, and a way to start one.
class LedgerTiles extends StatelessWidget {
  final Room room;

  const LedgerTiles(this.room, {super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final store = LedgerStore.of(room);

    Widget icon(IconData data) => CircleAvatar(
      backgroundColor: theme.colorScheme.surfaceContainer,
      foregroundColor: theme.textTheme.bodyLarge!.color,
      child: Icon(data),
    );

    Widget tile(Ledger ledger) => ListTile(
      leading: icon(Icons.currency_rupee),
      title: Text(ledger.name),
      subtitle: ledger.members.contains(store.me)
          ? Text(
              myBalanceText(l10n, ledger.balances[store.me]!),
              style: TextStyle(
                color: balanceColor(context, ledger.balances[store.me]!),
              ),
            )
          : Text(l10n.countExpenses(ledger.expenses.length)),
      trailing: const Icon(Icons.chevron_right_outlined),
      onTap: () => showLedgerPanel(context, room, ledger.id),
    );

    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        // Newest first
        final ledgers = store.ledgers ?? <Ledger>[];
        final current = <Ledger>[];
        final past = <Ledger>[];
        for (final (i, ledger) in ledgers.indexed) {
          (isPastLedger(ledger, newest: i == 0) ? past : current).add(ledger);
        }
        return Column(
          children: [
            for (final ledger in current) tile(ledger),
            if (room.canSendEvent(ledgerType))
              ListTile(
                leading: icon(Icons.add),
                title: Text(l10n.splitExpenses),
                subtitle: ledgers.isEmpty ? null : Text(l10n.startSplitting),
                onTap: () => showNewLedgerSheet(context, room),
              ),
            if (past.isNotEmpty)
              ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                leading: icon(Icons.history),
                title: Text(l10n.pastExpenses),
                subtitle: Text(l10n.countSettled(past.length)),
                children: [for (final ledger in past) tile(ledger)],
              ),
          ],
        );
      },
    );
  }
}
