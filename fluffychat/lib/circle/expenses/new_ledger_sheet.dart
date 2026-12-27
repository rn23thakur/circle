// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/expenses/expense_style.dart';
import 'package:fluffychat/circle/expenses/ledger_panel.dart';
import 'package:fluffychat/circle/expenses/ledger_store.dart';
import 'package:fluffychat/circle/expenses/people_picker.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Starts a ledger: its name and who is in it.
class NewLedgerSheet extends StatefulWidget {
  final LedgerStore store;

  const NewLedgerSheet({required this.store, super.key});

  @override
  State<NewLedgerSheet> createState() => _NewLedgerSheetState();
}

class _NewLedgerSheetState extends State<NewLedgerSheet> {
  final _name = TextEditingController();
  final _search = TextEditingController();
  List<String>? _people;
  final Set<String> _chosen = {};

  @override
  void initState() {
    super.initState();
    _loadPeople();
  }

  Future<void> _loadPeople() async {
    final room = widget.store.room;
    List<User> users;
    try {
      users = await room.requestParticipants([
        Membership.join,
        Membership.invite,
      ]);
    } catch (e, s) {
      Logs().w('Unable to load all participants', e, s);
      users = room.getParticipants([Membership.join, Membership.invite]);
    }
    if (!mounted) return;
    final me = widget.store.me;
    setState(() {
      _people = [
        me,
        ...widget.store.byName(users.map((u) => u.id).where((id) => id != me)),
      ];
      _chosen.addAll(_people!);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => widget.store.start(
        _name.text.trim(),
        _people!.where(_chosen.contains).toList(),
      ),
    );
    if (!mounted || result.isError) return;
    Navigator.of(context).pop(result.result);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final people = _people;
    final ready = _name.text.trim().isNotEmpty && _chosen.length > 1;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              const SizedBox(width: 48),
              Expanded(
                child: Text(
                  l10n.splitExpenses,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w300,
                  ),
                ),
              ),
              CloseButton(onPressed: () => Navigator.of(context).pop()),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: TextField(
            controller: _name,
            autofocus: true,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              counterText: '',
              hintText: l10n.ledgerNameHint,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        if (people != null && people.length > maxCirclePeople)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                hintText: l10n.searchCountPeople(people.length),
                prefixIcon: const Icon(Icons.search_outlined),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        Expanded(
          child: people == null
              ? const Center(child: CircularProgressIndicator.adaptive())
              : PeoplePicker(
                  people: people,
                  selected: _chosen,
                  query: _search.text,
                  nameOf: (p) =>
                      p == widget.store.me ? l10n.you : widget.store.nameOf(p),
                  onToggle: (p) => setState(() {
                    if (!_chosen.remove(p)) _chosen.add(p);
                  }),
                  centre: Text(l10n.whoIsIn),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(expenseButtonHeight),
              backgroundColor: Theme.of(context).colorScheme.onSurface,
              foregroundColor: Theme.of(context).colorScheme.surface,
            ),
            onPressed: ready ? _start : null,
            child: Text(l10n.start),
          ),
        ),
      ],
    );
  }
}

/// Starts a ledger and goes straight on to its first expense.
Future<void> showNewLedgerSheet(BuildContext context, Room room) async {
  final store = LedgerStore.of(room);
  // Outlives whatever was tapped to get here
  final navigator = Navigator.of(context, rootNavigator: true);
  final ledgerId = await showExpenseSheet<String>(
    context,
    NewLedgerSheet(store: store),
  );
  final ledger = ledgerId == null ? null : store.ledger(ledgerId);
  // Only the people in a ledger can add to it
  if (ledger == null || !ledger.members.contains(store.me)) return;
  if (!navigator.mounted) return;
  await showAddExpenseSheet(navigator.context, store, ledger);
}
