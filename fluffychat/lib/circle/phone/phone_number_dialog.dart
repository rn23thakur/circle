// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/phone/phone_numbers.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Lets the user add, change or remove their own phone number.
Future<void> showPhoneNumberDialog(
  BuildContext context,
  Client client, {
  bool isReminder = false,
}) => showDialog<void>(
  context: context,
  builder: (_) => _PhoneNumberDialog(client, isReminder: isReminder),
);

/// Accounts that were asked since the app started.
final Set<String> _asked = {};

/// Asks for the phone number after signing in, and at every start until there
/// is one.
Future<void> askForPhoneNumber(BuildContext context, Client client) async {
  if (!PhoneNumbers.isAvailable || !_asked.add(client.userID!)) return;
  try {
    if (await PhoneNumbers.loadOwn(client) != null) return;
  } catch (e, s) {
    Logs().w('Unable to load the phone number', e, s);
    return;
  }
  if (!context.mounted) return;
  await showPhoneNumberDialog(context, client, isReminder: true);
}

class _PhoneNumberDialog extends StatefulWidget {
  final Client client;
  final bool isReminder;

  const _PhoneNumberDialog(this.client, {required this.isReminder});

  @override
  State<_PhoneNumberDialog> createState() => _PhoneNumberDialogState();
}

class _PhoneNumberDialogState extends State<_PhoneNumberDialog> {
  final TextEditingController _controller = TextEditingController(
    text: PhoneNumbers.own.value,
  );
  Object? _error;
  bool _isLoading = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (e, s) {
      if (e is! PhoneNumberProblem) {
        Logs().w('Unable to change the phone number', e, s);
      }
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e;
      });
    }
  }

  void _save([String? _]) =>
      _run(() => PhoneNumbers.save(widget.client, _controller.text));

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final error = _error;
    return AlertDialog(
      title: Text(widget.isReminder ? l10n.addPhoneNumber : l10n.phoneNumber),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.phoneNumberDescription),
              const SizedBox(height: 16),
              TextField(
                controller: _controller,
                autofocus: true,
                readOnly: _isLoading,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumber],
                inputFormatters: [LengthLimitingTextInputFormatter(30)],
                onSubmitted: _save,
                decoration: InputDecoration(
                  labelText: l10n.phoneNumber,
                  hintText: '98765 43210',
                  prefixIcon: const Icon(Icons.phone_outlined),
                  errorText: error == null
                      ? null
                      : phoneNumberErrorText(context, error),
                  errorMaxLines: 4,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (PhoneNumbers.own.value != null)
          TextButton(
            onPressed: _isLoading
                ? null
                : () => _run(() => PhoneNumbers.remove(widget.client)),
            child: Text(l10n.remove),
          ),
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.of(context).pop(),
          child: Text(widget.isReminder ? l10n.notNow : l10n.cancel),
        ),
        FilledButton(
          onPressed: _isLoading ? null : _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

String phoneNumberErrorText(BuildContext context, Object error) {
  final l10n = L10n.of(context);
  return switch (error) {
    PhoneNumberProblem.invalid => l10n.phoneNumberInvalid,
    PhoneNumberProblem.taken => l10n.phoneNumberTaken,
    PhoneNumberProblem.slowDown => l10n.phoneNumberSlowDown,
    _ => error.toLocalizedString(context),
  };
}

/// Shows the user's own number. Tapping it lets them change it.
class PhoneNumberTile extends StatefulWidget {
  final Client client;

  const PhoneNumberTile(this.client, {super.key});

  @override
  State<PhoneNumberTile> createState() => _PhoneNumberTileState();
}

class _PhoneNumberTileState extends State<PhoneNumberTile> {
  @override
  void initState() {
    super.initState();
    if (PhoneNumbers.isAvailable) _load();
  }

  Future<void> _load() async {
    try {
      await PhoneNumbers.loadOwn(widget.client);
    } catch (e, s) {
      Logs().w('Unable to load the phone number', e, s);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!PhoneNumbers.isAvailable) return const SizedBox.shrink();
    final l10n = L10n.of(context);
    return ValueListenableBuilder(
      valueListenable: PhoneNumbers.own,
      builder: (context, number, _) => ListTile(
        leading: const Icon(Icons.phone_outlined),
        title: Text(l10n.phoneNumber),
        subtitle: Text(number ?? l10n.addPhoneNumber),
        trailing: const Icon(Icons.edit_outlined),
        onTap: () => showPhoneNumberDialog(context, widget.client),
      ),
    );
  }
}
