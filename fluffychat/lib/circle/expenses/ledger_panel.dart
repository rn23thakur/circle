// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/expenses/add_expense_sheet.dart';
import 'package:fluffychat/circle/expenses/expense_style.dart';
import 'package:fluffychat/circle/expenses/ledger.dart';
import 'package:fluffychat/circle/expenses/ledger_store.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Opens a ledger in a panel at the side, or over the whole screen on phones.
Future<void> showLedgerPanel(
  BuildContext context,
  Room room,
  String ledgerId,
) => showGeneralDialog(
  context: context,
  barrierDismissible: true,
  barrierLabel: L10n.of(context).close,
  pageBuilder: (context, _, _) => Align(
    alignment: AlignmentDirectional.centerEnd,
    child: SizedBox(
      width: 420,
      height: double.infinity,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
          child: ExpenseTheme(
            child: LedgerPanel(store: LedgerStore.of(room), ledgerId: ledgerId),
          ),
        ),
      ),
    ),
  ),
);

Future<void> showAddExpenseSheet(
  BuildContext context,
  LedgerStore store,
  Ledger ledger,
) => showExpenseSheet(context, AddExpenseSheet(store: store, ledger: ledger));

class LedgerPanel extends StatefulWidget {
  final LedgerStore store;
  final String ledgerId;

  const LedgerPanel({required this.store, required this.ledgerId, super.key});

  @override
  State<LedgerPanel> createState() => _LedgerPanelState();
}

class _LedgerPanelState extends State<LedgerPanel> {
  bool _showExpenses = false;

  LedgerStore get store => widget.store;

  String _nameOf(String person) =>
      person == store.me ? L10n.of(context).you : store.nameOf(person);

  Future<void> _confirmed(String title, Future<void> Function() action) async {
    final answer = await showOkCancelAlertDialog(
      context: context,
      title: title,
    );
    if (answer != OkCancelResult.ok || !mounted) return;
    await showFutureLoadingDialog(context: context, future: action);
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
    child: Text(
      text,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );

  List<Widget> _balances(L10n l10n, Ledger ledger) {
    final balances = ledger.balances;
    final transfers = settleUp(balances);
    final me = store.me;
    // Payments that involve me come first
    final ordered = [
      ...transfers.where((t) => t.from == me || t.to == me),
      ...transfers.where((t) => t.from != me && t.to != me),
    ];

    return [
      _heading(
        transfers.isEmpty
            ? l10n.allSettledUp
            : l10n.settleUpInCountPayments(transfers.length),
      ),
      for (final transfer in ordered)
        Card(
          elevation: 0,
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: ListTile(
            title: Text('${_nameOf(transfer.from)} → ${_nameOf(transfer.to)}'),
            subtitle: Text(
              formatRupees(transfer.amount),
              style: const TextStyle(fontSize: 18),
            ),
            trailing: transfer.from == me || transfer.to == me
                ? OutlinedButton(
                    onPressed: () => _confirmed(
                      l10n.markAmountAsPaid(formatRupees(transfer.amount)),
                      () => store.markPaid(ledger, transfer),
                    ),
                    child: Text(l10n.markPaid),
                  )
                : null,
          ),
        ),
      _heading(l10n.everyone),
      for (final member in ledger.members)
        ExpansionTile(
          key: ValueKey(member),
          shape: const Border(),
          title: Text(_nameOf(member)),
          trailing: Text(
            formatRupees(balances[member]!),
            style: TextStyle(
              fontSize: 16,
              color: balanceColor(context, balances[member]!),
            ),
          ),
          subtitle: Text(
            balances[member]! < 0
                ? l10n.owes
                : balances[member]! > 0
                ? l10n.getsBack
                : l10n.settled,
          ),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          children: [
            Text(
              l10n.paidAmountOwnShare(
                formatRupees(
                  ledger.expenses.fold(0, (s, e) => s + (e.paid[member] ?? 0)),
                ),
                formatRupees(
                  ledger.expenses.fold(0, (s, e) => s + (e.split[member] ?? 0)),
                ),
              ),
            ),
            for (final t in transfers)
              if (t.from == member || t.to == member)
                Text(
                  '${_nameOf(t.from)} → ${_nameOf(t.to)}: '
                  '${formatRupees(t.amount)}',
                ),
          ],
        ),
    ];
  }

  Widget? _removeButton(L10n l10n, String id, String addedBy) =>
      addedBy != store.me
      ? null
      : IconButton(
          tooltip: l10n.delete,
          icon: const Icon(Icons.delete_outlined),
          onPressed: () =>
              _confirmed(l10n.deleteThisEntry, () => store.remove(id)),
        );

  List<Widget> _expenses(L10n l10n, Ledger ledger) {
    final entries = <(DateTime, Widget)>[
      for (final payment in ledger.payments)
        (
          payment.addedAt,
          ListTile(
            leading: const Icon(Icons.check_circle_outline),
            title: Text('${_nameOf(payment.from)} → ${_nameOf(payment.to)}'),
            subtitle: Text('${l10n.payment} · ${formatRupees(payment.amount)}'),
            trailing: _removeButton(l10n, payment.id, payment.addedBy),
          ),
        ),
      for (final expense in ledger.expenses)
        (expense.addedAt, _expenseTile(l10n, expense)),
    ]..sort((a, b) => b.$1.compareTo(a.$1));

    if (entries.isEmpty) return [_heading(l10n.noExpensesYet)];
    return [for (final entry in entries) entry.$2];
  }

  Widget _expenseTile(L10n l10n, Expense expense) {
    final mine = (expense.paid[store.me] ?? 0) - (expense.split[store.me] ?? 0);
    final payers = expense.paid.keys
        .where((p) => expense.paid[p]! > 0)
        .map(_nameOf)
        .join(', ');
    return ListTile(
      title: Text(expense.what),
      subtitle: Text.rich(
        TextSpan(
          text:
              '${l10n.paidByNames(payers)} · ${formatRupees(expense.total)}\n',
          children: [
            TextSpan(
              text: mine < 0
                  ? l10n.youOweAmount(formatRupees(mine))
                  : mine > 0
                  ? l10n.youLentAmount(formatRupees(mine))
                  : l10n.nothingForYou,
              style: TextStyle(color: balanceColor(context, mine)),
            ),
          ],
        ),
      ),
      trailing: _removeButton(l10n, expense.id, expense.addedBy),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final ledger = store.ledger(widget.ledgerId);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: CloseButton(
                onPressed: () => Navigator.of(context).pop(),
              ),
              title: Text(ledger?.name ?? l10n.expenses),
              subtitle: ledger == null
                  ? null
                  : Text(
                      l10n.amountSpentByCountPeople(
                        formatRupees(ledger.total),
                        ledger.members.length,
                      ),
                    ),
            ),
            if (ledger == null)
              Expanded(
                child: Center(
                  child: store.failed
                      ? TextButton(
                          onPressed: store.load,
                          child: Text(l10n.tryAgain),
                        )
                      : const CircularProgressIndicator.adaptive(),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: false, label: Text(l10n.balances)),
                    ButtonSegment(value: true, label: Text(l10n.expenses)),
                  ],
                  selected: {_showExpenses},
                  onSelectionChanged: (s) =>
                      setState(() => _showExpenses = s.first),
                ),
              ),
              Expanded(
                child: ListView(
                  children: _showExpenses
                      ? _expenses(l10n, ledger)
                      : _balances(l10n, ledger),
                ),
              ),
              if (ledger.members.contains(store.me))
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(expenseButtonHeight),
                      backgroundColor: Theme.of(context).colorScheme.onSurface,
                      foregroundColor: Theme.of(context).colorScheme.surface,
                    ),
                    onPressed: () =>
                        showAddExpenseSheet(context, store, ledger),
                    child: Text(l10n.addExpense),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}
