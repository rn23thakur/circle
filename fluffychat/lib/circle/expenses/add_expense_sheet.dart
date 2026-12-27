// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/expenses/expense_style.dart';
import 'package:fluffychat/circle/expenses/ledger.dart';
import 'package:fluffychat/circle/expenses/ledger_store.dart';
import 'package:fluffychat/circle/expenses/people_picker.dart';
import 'package:fluffychat/circle/widgets/circle_motion.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// The two questions about people.
const int _paid = 0;
const int _shares = 1;

/// Adds an expense in three steps: how much, who paid, who shares it.
class AddExpenseSheet extends StatefulWidget {
  final LedgerStore store;
  final Ledger ledger;

  const AddExpenseSheet({required this.store, required this.ledger, super.key});

  @override
  State<AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<AddExpenseSheet> {
  final _amount = TextEditingController();
  final _what = TextEditingController();
  final _search = TextEditingController();

  /// Typed exact amounts, for payers and for shares.
  final List<Map<String, TextEditingController>> _typed = [{}, {}];

  late final List<String> _members = [
    widget.store.me,
    ...widget.store.byName(
      widget.ledger.members.where((m) => m != widget.store.me),
    ),
  ];
  late final List<Set<String>> _chosen = [
    {if (widget.ledger.members.contains(widget.store.me)) widget.store.me},
    {..._members},
  ];
  final List<bool> _exact = [false, false];

  int _step = 0;
  bool _done = false;

  int get _total => parseRupees(_amount.text) ?? 0;

  List<String> _people(int kind) =>
      _members.where(_chosen[kind].contains).toList();

  TextEditingController _field(int kind, String person) =>
      _typed[kind].putIfAbsent(person, TextEditingController.new);

  Map<String, int> _amounts(int kind) => _exact[kind]
      ? {
          for (final person in _people(kind))
            person: parseRupees(_field(kind, person).text) ?? 0,
        }
      : equalShares(_total, _people(kind));

  /// Why the current step can't be left yet.
  String? _problem(L10n l10n) {
    if (_total <= 0) return l10n.enterAnAmount;
    if (_step == 0) return null;
    final kind = _step - 1;
    if (_people(kind).isEmpty) {
      return kind == _paid ? l10n.chooseWhoPaid : l10n.chooseAtLeastOnePerson;
    }
    final gap = _total - _amounts(kind).values.fold<int>(0, (a, b) => a + b);
    if (gap > 0) return l10n.amountLeftToAssign(formatRupees(gap));
    if (gap < 0) return l10n.amountTooMuch(formatRupees(gap));
    return null;
  }

  String _nameOf(String person) => person == widget.store.me
      ? L10n.of(context).you
      : widget.store.nameOf(person);

  void _goTo(int step) => setState(() {
    _search.clear();
    _step = step;
  });

  Future<void> _next() async {
    final l10n = L10n.of(context);
    if (_problem(l10n) != null) return;
    if (_step < 2) return _goTo(_step + 1);
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => widget.store.addExpense(
        widget.ledger,
        what: _what.text.trim().isEmpty ? l10n.expense : _what.text.trim(),
        paid: _amounts(_paid),
        split: _amounts(_shares),
      ),
    );
    if (!mounted || result.isError) return;
    setState(() => _done = true);
  }

  @override
  void dispose() {
    _amount.dispose();
    _what.dispose();
    _search.dispose();
    for (final fields in _typed) {
      for (final field in fields.values) {
        field.dispose();
      }
    }
    super.dispose();
  }

  Widget _amountStep(L10n l10n) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          spacing: 24,
          children: [
            IntrinsicWidth(
              child: TextField(
                controller: _amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.next,
                style: const TextStyle(
                  fontSize: 56,
                  fontWeight: FontWeight.w300,
                ),
                decoration: InputDecoration(
                  filled: false,
                  hintText: '0',
                  prefixIcon: Text(
                    '₹ ',
                    style: TextStyle(
                      fontSize: 32,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  prefixIconConstraints: const BoxConstraints(),
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _next(),
              ),
            ),
            SizedBox(
              width: 280,
              child: TextField(
                controller: _what,
                textAlign: TextAlign.center,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 80,
                decoration: InputDecoration(
                  filled: false,
                  counterText: '',
                  hintText: l10n.whatWasItFor,
                  enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: theme.dividerColor),
                  ),
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(
                      color: theme.colorScheme.onSurface,
                      width: 2,
                    ),
                  ),
                ),
                onSubmitted: (_) => _next(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _peopleStep(L10n l10n, int kind) {
    final theme = Theme.of(context);
    final big = _members.length > maxCirclePeople;
    final amounts = _amounts(kind);
    final query = _search.text.trim().toLowerCase();
    final title = _what.text.trim().isEmpty ? l10n.expense : _what.text.trim();

    return Column(
      children: [
        if (big) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                hintText: l10n.searchCountPeople(_members.length),
                prefixIcon: const Icon(Icons.search_outlined),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Text(
            '${formatRupees(_total)} · $title',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
        Expanded(
          child: _exact[kind]
              ? ListView(
                  // Room around the fields, so their focus border stays whole
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                  children: [
                    for (final person in _people(kind))
                      if (_nameOf(person).toLowerCase().contains(query))
                        Padding(
                          key: ValueKey('$kind$person'),
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            spacing: 12,
                            children: [
                              Expanded(
                                child: Text(
                                  _nameOf(person),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              SizedBox(
                                width: 160,
                                child: TextField(
                                  controller: _field(kind, person),
                                  textAlign: TextAlign.end,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    // prefixText would hide until focused
                                    prefixIcon: Padding(
                                      padding: EdgeInsets.only(left: 20),
                                      child: Text('₹'),
                                    ),
                                    prefixIconConstraints: BoxConstraints(),
                                    hintText: '0',
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                            ],
                          ),
                        ),
                  ],
                )
              : PeoplePicker(
                  key: ValueKey(kind),
                  people: _members,
                  selected: _chosen[kind],
                  nameOf: _nameOf,
                  query: _search.text,
                  captionOf: (person) =>
                      _chosen[kind].contains(person) &&
                          (kind == _shares || _people(_paid).length > 1)
                      ? formatRupees(amounts[person] ?? 0)
                      : null,
                  onToggle: (person) => setState(() {
                    if (!_chosen[kind].remove(person)) {
                      _chosen[kind].add(person);
                    }
                    if (kind == _paid && _chosen[kind].length < 2) {
                      _exact[kind] = false;
                    }
                  }),
                  centre: Text.rich(
                    TextSpan(
                      text: '${formatRupees(_total)}\n',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w300,
                      ),
                      children: [
                        TextSpan(
                          text: title,
                          style: TextStyle(
                            fontSize: 15,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
        ),
      ],
    );
  }

  Widget _footer(L10n l10n) {
    final theme = Theme.of(context);
    final kind = _step - 1;
    final problem = _problem(l10n);
    final hint = _step == 0
        ? ''
        : problem ??
              (_exact[kind]
                  ? l10n.allAssigned
                  : _members.length > maxCirclePeople
                  ? l10n.countOfTotalChosen(
                      _people(kind).length,
                      _members.length,
                    )
                  : kind == _paid
                  ? l10n.tapEveryoneWhoPaid
                  : l10n.tapToLeaveSomeoneOut);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        spacing: 8,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  hint,
                  style: TextStyle(
                    fontSize: 15,
                    color: _step > 0 && problem != null
                        ? oweColor(context)
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (_step == 2 &&
                    !_exact[kind] &&
                    _members.length > maxCirclePeople)
                  TextButton(
                    onPressed: () => setState(() {
                      if (_chosen[kind].length == _members.length) {
                        _chosen[kind].clear();
                      } else {
                        _chosen[kind].addAll(_members);
                      }
                    }),
                    child: Text(
                      _chosen[kind].length == _members.length
                          ? l10n.clearAll
                          : l10n.chooseAll,
                    ),
                  ),
                if (_step > 0 && (kind == _shares || _people(kind).length > 1))
                  TextButton(
                    onPressed: () =>
                        setState(() => _exact[kind] = !_exact[kind]),
                    child: Text(
                      _exact[kind] ? l10n.splitEqually : l10n.setExactAmounts,
                    ),
                  ),
              ],
            ),
          ),
          _BigButton(
            label: _step < 2 ? l10n.continueText : l10n.addExpense,
            onPressed: problem == null ? _next : null,
          ),
        ],
      ),
    );
  }

  Widget _doneView(L10n l10n) => Column(
    children: [
      Expanded(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              TweenAnimationBuilder(
                tween: Tween(begin: 0.6, end: 1.0),
                duration: CircleMotion.enter,
                curve: CircleMotion.easing,
                builder: (context, scale, child) =>
                    Transform.scale(scale: scale, child: child),
                child: CircleAvatar(
                  radius: 56,
                  backgroundColor: Theme.of(context).colorScheme.onSurface,
                  foregroundColor: Theme.of(context).colorScheme.surface,
                  child: const Icon(Icons.check, size: 56),
                ),
              ),
              Text(
                l10n.amountAdded(formatRupees(_total)),
                style: const TextStyle(fontSize: 24),
              ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(24),
        child: _BigButton(
          label: l10n.backToChat,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    if (_done) return _doneView(l10n);
    final colors = Theme.of(context).colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                child: _step == 0
                    ? null
                    : BackButton(onPressed: () => _goTo(_step - 1)),
              ),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 10,
                  children: [
                    for (var i = 0; i < 3; i++)
                      AnimatedContainer(
                        duration: CircleMotion.enter,
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            width: i <= _step ? 5 : 2,
                            color: i <= _step
                                ? colors.onSurface
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              CloseButton(onPressed: () => Navigator.of(context).pop()),
            ],
          ),
        ),
        Text(
          [l10n.howMuch, l10n.whoPaid, l10n.whoSharesIt][_step],
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w300),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: CircleMotion.enter,
            switchInCurve: CircleMotion.easing,
            switchOutCurve: CircleMotion.easing,
            child: KeyedSubtree(
              key: ValueKey(_step),
              child: _step == 0
                  ? _amountStep(l10n)
                  : _peopleStep(l10n, _step - 1),
            ),
          ),
        ),
        _footer(l10n),
      ],
    );
  }
}

class _BigButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;

  const _BigButton({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(expenseButtonHeight),
        backgroundColor: colors.onSurface,
        foregroundColor: colors.surface,
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}
