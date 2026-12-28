// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/navi_rail_item.dart';
import 'package:fluffychat/pages/chat_list/start_chat_fab.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class CircleNavigationRail extends StatelessWidget {
  const CircleNavigationRail({super.key});

  @override
  Widget build(BuildContext context) {
    final isColumnMode = FluffyThemes.isColumnMode(context);
    final l10n = L10n.of(context);
    final path = GoRouterState.of(context).uri.path;
    final showsChallenges = path.startsWith('/rooms/challenges');
    final showsWishlists = path.startsWith('/rooms/wishlists');
    final showsEvents = path.startsWith('/rooms/events');
    final showsVault = path.startsWith('/rooms/vault');
    final showsChats =
        !showsChallenges && !showsWishlists && !showsEvents && !showsVault;
    return Material(
      color: isColumnMode
          ? null
          : Theme.of(context).colorScheme.surfaceContainer,
      child: SafeArea(
        child: SizedBox(
          width: isColumnMode
              ? FluffyThemes.navRailWidth
              : FluffyThemes.navRailWidth - 8,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  children: [
                    NaviRailItem(
                      isSelected: showsChats,
                      onTap: () {
                        if (!showsChats) context.go('/rooms');
                      },
                      icon: const _RailIcon(Icons.forum_outlined),
                      selectedIcon: const _RailIcon(Icons.forum),
                      toolTip: l10n.chats,
                      unreadBadgeFilter: (room) => !room.isSpace,
                    ),
                    NaviRailItem(
                      isSelected: showsWishlists,
                      onTap: () => context.go('/rooms/wishlists'),
                      icon: const _RailIcon(Icons.card_giftcard_outlined),
                      selectedIcon: const _RailIcon(Icons.card_giftcard),
                      toolTip: l10n.wishlists,
                    ),
                    NaviRailItem(
                      isSelected: showsEvents,
                      onTap: () => context.go('/rooms/events'),
                      icon: const _RailIcon(Icons.event_outlined),
                      selectedIcon: const _RailIcon(Icons.event),
                      toolTip: l10n.events,
                    ),
                    NaviRailItem(
                      isSelected: showsVault,
                      onTap: () => context.go('/rooms/vault'),
                      icon: const _RailIcon(Icons.lock_outlined),
                      selectedIcon: const _RailIcon(Icons.lock),
                      toolTip: l10n.vault,
                    ),
                    // Challenge screens are web pages, see lib/circle.
                    if (kIsWeb)
                      NaviRailItem(
                        isSelected: showsChallenges,
                        onTap: () => context.go('/rooms/challenges'),
                        icon: const _RailIcon(Icons.emoji_events_outlined),
                        selectedIcon: const _RailIcon(Icons.emoji_events),
                        toolTip: l10n.challenges,
                      ),
                  ],
                ),
              ),
              if (isColumnMode)
                Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: StartChatFab(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailIcon extends StatelessWidget {
  final IconData icon;

  const _RailIcon(this.icon);

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.all(12.0), child: Icon(icon));
}
