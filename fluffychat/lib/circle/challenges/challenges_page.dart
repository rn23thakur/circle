// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/challenges/challenge.dart';
import 'package:fluffychat/circle/widgets/circle_motion.dart';
import 'package:fluffychat/circle/widgets/tile_grid.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Lists the open challenges.
class ChallengesPage extends StatefulWidget {
  const ChallengesPage({super.key});

  @override
  State<ChallengesPage> createState() => _ChallengesPageState();
}

class _ChallengesPageState extends State<ChallengesPage> {
  late final Future<List<Challenge>> _challenges = Challenge.loadOpen();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: Center(child: BackButton(onPressed: () => context.go('/rooms'))),
      title: Text(L10n.of(context).challenges),
    ),
    body: MaxWidthBody(
      withScrolling: false,
      child: FutureBuilder<List<Challenge>>(
        future: _challenges,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text(L10n.of(context).oopsSomethingWentWrong));
          }
          final challenges = snapshot.data;
          if (challenges == null) {
            return const Center(
              child: CircleLoader(),
            );
          }
          if (challenges.isEmpty) {
            return Center(child: Text(L10n.of(context).noChallengesYet));
          }
          return TileGrid(
            itemCount: challenges.length,
            itemBuilder: (context, i) {
              final challenge = challenges[i];
              return TileCard(
                leading: Image.network(
                  challenge.iconUrl,
                  width: 32,
                  height: 32,
                  color: Theme.of(context).colorScheme.onSurface,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.emoji_events_outlined, size: 32),
                ),
                title: challenge.title,
                subtitle: challenge.description,
                onTap: () => context.go('/rooms/challenges/${challenge.id}'),
              );
            },
          );
        },
      ),
    ),
  );
}
