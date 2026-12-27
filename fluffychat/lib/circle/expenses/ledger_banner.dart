// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/expenses/expense_style.dart';
import 'package:fluffychat/circle/expenses/ledger.dart';
import 'package:fluffychat/circle/expenses/ledger_panel.dart';
import 'package:fluffychat/circle/expenses/ledger_store.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat_app_bar_list_tile.dart';
import 'package:material_ui/material_ui.dart';

/// The newest ledger in which I still owe or am owed money.
Ledger? unsettledLedger(LedgerStore store) => store.ledgers
    ?.where((ledger) => (ledger.balances[store.me] ?? 0) != 0)
    .firstOrNull;

/// My balance, under the chat's header.
class LedgerBanner extends StatelessWidget {
  final LedgerStore store;
  final Ledger ledger;

  const LedgerBanner({required this.store, required this.ledger, super.key});

  @override
  Widget build(BuildContext context) {
    final mine = ledger.balances[store.me] ?? 0;
    return ChatAppBarListTile(
      leading: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: Text('₹'),
      ),
      title: '${ledger.name} · ${myBalanceText(L10n.of(context), mine)}',
      trailing: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Icon(
          Icons.chevron_right_outlined,
          color: balanceColor(context, mine),
        ),
      ),
      onTap: () => showLedgerPanel(context, store.room, ledger.id),
    );
  }
}
