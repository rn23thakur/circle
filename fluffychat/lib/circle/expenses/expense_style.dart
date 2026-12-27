// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/expenses/ledger.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';

/// Height of the main buttons, from design/tokens.json.
const double expenseButtonHeight = 56;

Color oweColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFFFF8A80)
    : const Color(0xFFC62828);

Color getColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF81C995)
    : const Color(0xFF1B7F3B);

Color? balanceColor(BuildContext context, int balance) => balance < 0
    ? oweColor(context)
    : balance > 0
    ? getColor(context)
    : Theme.of(context).colorScheme.onSurfaceVariant;

String myBalanceText(L10n l10n, int balance) => balance < 0
    ? l10n.youOweAmount(formatRupees(balance))
    : balance > 0
    ? l10n.youGetBackAmount(formatRupees(balance))
    : l10n.youAreSettledUp;

/// Makes outlined buttons and text boxes as round as the main buttons.
class ExpenseTheme extends StatelessWidget {
  final Widget child;

  const ExpenseTheme({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(expenseButtonHeight / 2),
          borderSide: BorderSide(color: color, width: width),
        );
    const round = WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder());
    return Theme(
      data: theme.copyWith(
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: (theme.outlinedButtonTheme.style ?? const ButtonStyle())
              .copyWith(shape: round),
        ),
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          border: border(theme.colorScheme.outline),
          enabledBorder: border(theme.colorScheme.outlineVariant),
          focusedBorder: border(theme.colorScheme.onSurface, 2),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 16,
          ),
        ),
      ),
      child: child,
    );
  }
}

/// A dialog on big screens, the whole screen on phones.
Future<T?> showExpenseSheet<T>(BuildContext context, Widget sheet) =>
    showDialog<T>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        final content = ExpenseTheme(child: sheet);
        if (MediaQuery.sizeOf(context).width < 600) {
          return Dialog.fullscreen(child: SafeArea(child: content));
        }
        return Dialog(
          clipBehavior: Clip.antiAlias,
          backgroundColor: Theme.of(context).colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: Theme.of(context).dividerColor),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 680),
            child: content,
          ),
        );
      },
    );
