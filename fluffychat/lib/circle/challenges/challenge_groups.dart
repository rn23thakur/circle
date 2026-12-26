// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The groups that can play challenges. The Circle bot can not read encrypted
/// groups.
List<Room> challengeGroups(BuildContext context) =>
    Matrix.of(context).client.rooms
        .where(
          (room) =>
              room.membership == Membership.join &&
              !room.isSpace &&
              !room.isDirectChat &&
              !room.encrypted &&
              room.canSendDefaultMessages,
        )
        .toList();

/// Asks which group to share a challenge with.
Future<Room?> showChallengeShareDialog(BuildContext context) {
  final groups = challengeGroups(context);
  final locals = MatrixLocals(L10n.of(context));
  return showDialog<Room>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(L10n.of(context).shareWithGroup),
      children: [
        for (final group in groups)
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(group),
            child: Row(
              spacing: 16,
              children: [
                Avatar(
                  mxContent: group.avatar,
                  name: group.getLocalizedDisplayname(locals),
                ),
                Flexible(
                  child: Text(
                    group.getLocalizedDisplayname(locals),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
