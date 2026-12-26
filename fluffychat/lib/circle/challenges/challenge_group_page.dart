// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/challenges/challenge_groups.dart';
import 'package:fluffychat/circle/widgets/tile_grid.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Lets the user pick the group to play a challenge with.
class ChallengeGroupPage extends StatelessWidget {
  final String challengeId;

  const ChallengeGroupPage({required this.challengeId, super.key});

  @override
  Widget build(BuildContext context) {
    final groups = challengeGroups(context);
    return Scaffold(
      appBar: AppBar(
        leading: Center(
          child: BackButton(onPressed: () => context.go('/rooms/challenges')),
        ),
        title: Text(L10n.of(context).playWithGroup),
      ),
      body: MaxWidthBody(
        withScrolling: false,
        child: groups.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    L10n.of(context).challengesNeedGroup,
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : TileGrid(
                itemCount: groups.length,
                itemBuilder: (context, i) {
                  final group = groups[i];
                  final name = group.getLocalizedDisplayname(
                    MatrixLocals(L10n.of(context)),
                  );
                  return TileCard(
                    leading: Avatar(mxContent: group.avatar, name: name),
                    title: name,
                    onTap: () => context.go(
                      '/rooms/challenges/$challengeId/${group.id}',
                    ),
                  );
                },
              ),
      ),
    );
  }
}
