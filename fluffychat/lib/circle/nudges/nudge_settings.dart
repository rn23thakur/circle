// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/languages/circle_language.dart';
import 'package:fluffychat/circle/nudges/nudge_store.dart';
import 'package:fluffychat/circle/nudges/web_push.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Circle's own switches in the notification settings.
class NudgeSettings extends StatefulWidget {
  final Client client;

  const NudgeSettings({required this.client, super.key});

  @override
  State<NudgeSettings> createState() => _NudgeSettingsState();
}

class _NudgeSettingsState extends State<NudgeSettings> {
  late bool _nudges = NudgeStore(widget.client).enabled;
  late bool _push = WebPush.isOn(widget.client);
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Nudges are written in the language the app is read in now
    final store = NudgeStore(widget.client);
    if (_nudges && store.language != CircleLanguage.current) {
      store
          .save(enabled: true, language: CircleLanguage.current)
          .catchError((Object e) => Logs().w('Unable to save nudges', e));
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e, s) {
      Logs().w('Unable to change notifications', e, s);
      if (mounted) _say(e.toLocalizedString(context));
    }
    if (mounted) setState(() => _busy = false);
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _setNudges(bool value) => _run(() async {
    final store = NudgeStore(widget.client);
    await store.save(enabled: value, language: CircleLanguage.current);
    if (value) await store.inviteBotToGroups();
    _nudges = value;
  });

  Future<void> _setPush(bool value) => _run(() async {
    if (!value) {
      await WebPush.turnOff(widget.client);
      _push = false;
      return;
    }
    _push = await WebPush.turnOn(widget.client);
    if (!_push && mounted) _say(L10n.of(context).circlePushUnavailable);
  });

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Column(
      children: [
        SwitchListTile.adaptive(
          title: Text(l10n.circleNudges),
          subtitle: Text(l10n.circleNudgesDescription),
          value: _nudges,
          onChanged: _busy ? null : _setNudges,
        ),
        if (kIsWeb)
          SwitchListTile.adaptive(
            title: Text(l10n.circlePush),
            subtitle: Text(l10n.circlePushDescription),
            value: _push,
            onChanged: _busy ? null : _setPush,
          ),
      ],
    );
  }
}
