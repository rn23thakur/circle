// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/widgets/circle_motion.dart';
import 'package:fluffychat/circle/widgets/tile_grid.dart';
import 'package:fluffychat/circle/wishlist/wishlist_store.dart';
import 'package:fluffychat/circle/wishlist/wishlist_view.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The user's own wishlist and the groups they can open.
class WishlistsPage extends StatelessWidget {
  const WishlistsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final groups = Matrix.of(context).client.rooms
        .where(
          (room) =>
              !room.isSpace &&
              !room.isDirectChat &&
              room.membership == Membership.join,
        )
        .toList();
    return _WishlistScaffold(
      title: l10n.wishlists,
      backTo: '/rooms',
      child: TileGrid(
        itemCount: groups.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return TileCard(
              leading: const CircleAvatar(
                child: Icon(Icons.card_giftcard_outlined),
              ),
              title: l10n.myWishlist,
              subtitle: l10n.myWishlistDescription,
              onTap: () => context.go('/rooms/wishlists/mine'),
            );
          }
          final group = groups[i - 1];
          final name = group.getLocalizedDisplayname(MatrixLocals(l10n));
          return TileCard(
            leading: Avatar(mxContent: group.avatar, name: name),
            title: name,
            subtitle: l10n.groupWishlist,
            onTap: () => context.go('/rooms/wishlists/${group.id}'),
          );
        },
      ),
    );
  }
}

class MyWishlistPage extends StatelessWidget {
  const MyWishlistPage({super.key});

  @override
  Widget build(BuildContext context) {
    final client = Matrix.of(context).client;
    return _WishlistScaffold(
      title: L10n.of(context).myWishlist,
      backTo: '/rooms/wishlists',
      child: WishlistView(
        client: client,
        store: PersonalWishlist(client, client.userID!),
      ),
    );
  }
}

/// The group's shared wishlist, and its members' own wishlists.
class GroupWishlistPage extends StatelessWidget {
  final String groupId;

  const GroupWishlistPage({required this.groupId, super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final client = Matrix.of(context).client;
    final group = client.getRoomById(RoomId(groupId));
    if (group == null) {
      return _WishlistScaffold(
        title: l10n.wishlists,
        backTo: '/rooms/wishlists',
        child: Center(
          child: Text(l10n.youAreNoLongerParticipatingInThisChat),
        ),
      );
    }
    final store = GroupWishlist(group);
    final groupList = store.isSupported
        ? WishlistView(client: client, store: store, group: group)
        : Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                l10n.wishlistNotInEncryptedGroups,
                textAlign: TextAlign.center,
              ),
            ),
          );
    final memberList = _MemberList(group: group);
    return _WishlistScaffold(
      title: l10n.wishlistOf(
        group.getLocalizedDisplayname(MatrixLocals(l10n)),
      ),
      backTo: '/rooms/wishlists',
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 800) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 2,
                  child: _Section(title: l10n.groupWishlist, child: groupList),
                ),
                const VerticalDivider(width: 32),
                Expanded(
                  child: _Section(
                    title: l10n.memberWishlists,
                    child: memberList,
                  ),
                ),
              ],
            );
          }
          return DefaultTabController(
            length: 2,
            child: Column(
              children: [
                TabBar(
                  tabs: [
                    Tab(
                      icon: const Icon(Icons.group_outlined),
                      text: l10n.groupWishlist,
                    ),
                    Tab(
                      icon: const Icon(Icons.person_outlined),
                      text: l10n.memberWishlists,
                    ),
                  ],
                ),
                Expanded(child: TabBarView(children: [groupList, memberList])),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final Widget child;

  const _Section({required this.title, required this.child});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(title, style: Theme.of(context).textTheme.titleLarge),
      ),
      Expanded(child: child),
    ],
  );
}

class _MemberList extends StatefulWidget {
  final Room group;

  const _MemberList({required this.group});

  @override
  State<_MemberList> createState() => _MemberListState();
}

class _MemberListState extends State<_MemberList> {
  late final Future<List<User>> _members = widget.group.requestParticipants([
    Membership.join,
  ]);

  @override
  Widget build(BuildContext context) => FutureBuilder<List<User>>(
    future: _members,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(child: Text(L10n.of(context).oopsSomethingWentWrong));
      }
      final members = snapshot.data
          ?.where((member) => member.id.localpart != 'circle-bot')
          .toList();
      if (members == null) {
        return const Center(
          child: CircleLoader(),
        );
      }
      return TileGrid(
        itemCount: members.length,
        itemBuilder: (context, i) {
          final member = members[i];
          final name = member.calcDisplayname();
          return TileCard(
            leading: Avatar(mxContent: member.avatarUrl, name: name),
            title: name,
            subtitle: member.id == widget.group.client.userID
                ? L10n.of(context).myWishlist
                : null,
            onTap: () => context.push(
              '/rooms/wishlists/${widget.group.id}/${member.id}',
            ),
          );
        },
      );
    },
  );
}

/// One member's own wishlist.
class MemberWishlistPage extends StatelessWidget {
  final String groupId;
  final String userId;

  const MemberWishlistPage({
    required this.groupId,
    required this.userId,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final client = Matrix.of(context).client;
    final member = UserId(userId);
    final group = client.getRoomById(RoomId(groupId));
    final name =
        group?.unsafeGetUserFromMemoryOrFallback(member).calcDisplayname() ??
        userId;
    return _WishlistScaffold(
      title: member == client.userID
          ? l10n.myWishlist
          : l10n.wishlistOf(name),
      // In a direct chat there is no group page to go back to
      backTo: group?.isDirectChat ?? false
          ? '/rooms/$groupId'
          : '/rooms/wishlists/$groupId',
      child: WishlistView(
        client: client,
        store: PersonalWishlist(client, member),
      ),
    );
  }
}

class _WishlistScaffold extends StatelessWidget {
  final String title;
  final String backTo;
  final Widget child;

  const _WishlistScaffold({
    required this.title,
    required this.backTo,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: Center(
        child: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go(backTo),
        ),
      ),
      title: Text(title),
    ),
    body: MaxWidthBody(withScrolling: false, child: child),
  );
}
