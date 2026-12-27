// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/circle/events/event_store.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/stream_extension.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Asks for the user's birthday, above the chat list, until it is added.
class EventPrompt extends StatefulWidget {
  const EventPrompt({super.key});

  @override
  State<EventPrompt> createState() => _EventPromptState();
}

class _EventPromptState extends State<EventPrompt> {
  static const Duration _pause = Duration(days: 7);

  late final Client _client = Matrix.of(context).client;
  late final EventStore _store = EventStore(_client);
  StreamSubscription<void>? _syncSub;
  bool _accepting = false;

  String get _pausedUntilKey => 'circle.event_prompt.${_client.userID}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncSub = _client.onSync.stream
          .where((sync) => sync.hasRoomUpdate)
          .rateLimit(const Duration(seconds: 1))
          .listen((_) => _onSync());
      _onSync();
    });
  }

  @override
  void dispose() {
    _syncSub?.cancel();
    super.dispose();
  }

  Future<void> _onSync() async {
    if (!mounted) return;
    setState(() {});
    if (_accepting) return;
    _accepting = true;
    try {
      await _store.acceptChat();
    } catch (e, s) {
      Logs().w('Unable to open the chat for events', e, s);
    } finally {
      _accepting = false;
    }
  }

  void _later() {
    Matrix.of(context).store.setInt(
      _pausedUntilKey,
      DateTime.now().add(_pause).millisecondsSinceEpoch,
    );
    setState(() {});
  }

  bool get _isPaused =>
      DateTime.now().millisecondsSinceEpoch <
      (Matrix.of(context).store.getInt(_pausedUntilKey) ?? 0);

  @override
  Widget build(BuildContext context) {
    if (_client.prevBatch == null ||
        _isPaused ||
        _store.events.any((event) => event.birthday)) {
      return const SizedBox.shrink();
    }
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: 12,
                children: [
                  const Icon(Icons.cake_outlined),
                  Expanded(
                    child: Text(
                      l10n.whenIsYourBirthday,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(l10n.eventPromptDescription),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  TextButton(onPressed: _later, child: Text(l10n.later)),
                  FilledButton(
                    onPressed: () =>
                        context.go('/rooms/events/new?birthday=true'),
                    child: Text(l10n.addYourBirthday),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
