// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/expenses/expense_style.dart';
import 'package:fluffychat/circle/expenses/ledger.dart';
import 'package:fluffychat/circle/expenses/ledger_panel.dart';
import 'package:fluffychat/circle/expenses/ledger_store.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// A ledger's message in the chat. It always shows the current state.
class LedgerCard extends StatelessWidget {
  final Event event;

  const LedgerCard(this.event, {super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final store = LedgerStore.of(event.room);

    return ExpenseTheme(
      child: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final ledger = store.ledger(event.eventId);
          final mine = ledger?.balances[store.me] ?? 0;
          final isMember = ledger?.members.contains(store.me) ?? false;
          return Container(
            width: 320,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text(
                  '₹ ${ledger?.name ?? event.content.tryGet<String>('name') ?? ''}',
                  style: const TextStyle(fontSize: 18),
                ),
                if (ledger == null)
                  store.failed
                      ? TextButton(
                          onPressed: store.load,
                          child: Text(l10n.tryAgain),
                        )
                      : const LinearProgressIndicator()
                else ...[
                  Text(
                    '${l10n.countExpenses(ledger.expenses.length)} · '
                    '${formatRupees(ledger.total)}',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  if (isMember)
                    Text(
                      myBalanceText(l10n, mine),
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w300,
                        color: balanceColor(context, mine),
                      ),
                    ),
                  Row(
                    spacing: 8,
                    children: [
                      if (isMember)
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: theme.colorScheme.onSurface,
                              foregroundColor: theme.colorScheme.surface,
                            ),
                            onPressed: () =>
                                showAddExpenseSheet(context, store, ledger),
                            child: Text(l10n.addExpense, maxLines: 1),
                          ),
                        ),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () =>
                              showLedgerPanel(context, event.room, ledger.id),
                          child: Text(l10n.balances, maxLines: 1),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
