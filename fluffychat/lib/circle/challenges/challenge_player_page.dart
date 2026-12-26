// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/challenges/challenge.dart';
import 'package:fluffychat/circle/challenges/challenge_bridge.dart';
import 'package:fluffychat/circle/challenges/challenge_groups.dart';
import 'package:fluffychat/circle/widgets/circle_motion.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:universal_html/html.dart' as html;

/// Shows the screen of one challenge, from `challenges/<id>/index.html`.
class ChallengePlayerPage extends StatefulWidget {
  final String challengeId;
  final String groupId;

  /// Which challenge to open, when coming from a message in the group.
  final String? code;

  const ChallengePlayerPage({
    required this.challengeId,
    required this.groupId,
    this.code,
    super.key,
  });

  @override
  State<ChallengePlayerPage> createState() => _ChallengePlayerPageState();
}

class _ChallengePlayerPageState extends State<ChallengePlayerPage> {
  late final Future<Challenge?> _challenge = Challenge.loadById(
    widget.challengeId,
  );
  ChallengeBridge? _bridge;

  void _onFrameCreated(Object element, Challenge challenge, Room room) {
    if (!mounted) return;
    _bridge?.dispose();
    _bridge = ChallengeBridge(
      challenge: challenge,
      room: room,
      code: widget.code,
      pickGroup: () async =>
          mounted ? await showChallengeShareDialog(context) : null,
      darkMode: Theme.of(context).brightness == Brightness.dark,
      frame: element as html.IFrameElement,
    )..start();
  }

  @override
  void dispose() {
    _bridge?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = Matrix.of(
      context,
    ).client.getRoomById(RoomId(widget.groupId));
    return FutureBuilder<Challenge?>(
      future: _challenge,
      builder: (context, snapshot) {
        final challenge = snapshot.data;
        return Scaffold(
          appBar: AppBar(
            leading: Center(
              child: BackButton(
                onPressed: () => context.go(
                  widget.code == null
                      ? '/rooms/challenges/${widget.challengeId}'
                      : '/rooms/${widget.groupId}',
                ),
              ),
            ),
            title: Text(challenge?.title ?? L10n.of(context).challenges),
          ),
          body: switch (snapshot.connectionState) {
            ConnectionState.done
                when kIsWeb && challenge != null && room != null =>
              HtmlElementView.fromTagName(
                tagName: 'iframe',
                onElementCreated: (element) =>
                    _onFrameCreated(element, challenge, room),
              ),
            ConnectionState.done => Center(
              child: Text(L10n.of(context).oopsSomethingWentWrong),
            ),
            _ => const Center(
              child: CircleLoader(),
            ),
          },
        );
      },
    );
  }
}
