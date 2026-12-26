// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:math';

import 'package:fluffychat/circle/widgets/circle_motion.dart';
import 'package:fluffychat/circle/wishlist/add_wish_sheet.dart';
import 'package:fluffychat/circle/wishlist/wish.dart';
import 'package:fluffychat/circle/wishlist/wishlist_store.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/client_download_content_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_file_extension.dart';
import 'package:fluffychat/utils/size_string.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:fluffychat/widgets/mxc_image_viewer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Shows one wishlist, with a button to add wishes if the user may do so.
class WishlistView extends StatefulWidget {
  final Client client;
  final WishlistStore store;

  /// Set for group wishlists, to show who added a wish.
  final Room? group;

  const WishlistView({
    required this.client,
    required this.store,
    this.group,
    super.key,
  });

  @override
  State<WishlistView> createState() => _WishlistViewState();
}

class _WishlistViewState extends State<WishlistView> {
  List<Wish>? _wishes;
  Object? _error;
  StreamSubscription<void>? _changesSub;

  @override
  void initState() {
    super.initState();
    _changesSub = widget.store.changes.listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _changesSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final wishes = await widget.store.load();
      if (!mounted) return;
      setState(() {
        _wishes = wishes;
        _error = null;
      });
    } catch (e, s) {
      Logs().w('Unable to load wishlist', e, s);
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  Future<void> _add() async {
    if (await showAddWishSheet(context, widget.client, widget.store)) {
      await _load();
    }
  }

  Future<void> _remove(Wish wish) async {
    final l10n = L10n.of(context);
    final consent = await showOkCancelAlertDialog(
      context: context,
      title: l10n.removeWishQuestion,
      message: wish.title,
      okLabel: l10n.remove,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (consent != OkCancelResult.ok || !mounted) return;
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => widget.store.remove(wish),
    );
    if (result.error == null) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final wishes = _wishes;
    return Column(
      children: [
        if (widget.store.canAdd)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add_outlined),
                label: Text(l10n.addWish),
              ),
            ),
          ),
        Expanded(
          child: switch (wishes) {
            null when _error != null => _Message(
              icon: Icons.error_outline_outlined,
              text: l10n.oopsSomethingWentWrong,
              onRetry: _load,
            ),
            null => const Center(
              child: CircleLoader(),
            ),
            [] => _Message(
              icon: Icons.card_giftcard_outlined,
              text: l10n.noWishesYet,
            ),
            final List<Wish> wishes => RefreshIndicator(
              onRefresh: _load,
              child: _CardColumns(
                children: [
                  for (final wish in wishes)
                    _WishCard(
                      key: ValueKey(wish.id),
                      wish: wish,
                      client: widget.client,
                      addedBy: widget.group
                          ?.unsafeGetUserFromMemoryOrFallback(wish.addedBy)
                          .calcDisplayname(),
                      onRemove: widget.store.canRemove(wish)
                          ? () => _remove(wish)
                          : null,
                    ),
                ],
              ),
            ),
          },
        ),
      ],
    );
  }
}

/// Spreads cards of different heights over as many columns as fit.
class _CardColumns extends StatelessWidget {
  static const double _minCardWidth = 340;

  final List<Widget> children;

  const _CardColumns({required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = max(1, constraints.maxWidth ~/ _minCardWidth);
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            for (var column = 0; column < columns; column++)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    for (var i = column; i < children.length; i += columns)
                      Appear(index: i, child: children[i]),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback? onRetry;

  const _Message({required this.icon, required this.text, this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              child: Text(L10n.of(context).tryAgain),
            ),
        ],
      ),
    ),
  );
}

class _WishCard extends StatelessWidget {
  final Wish wish;
  final Client client;
  final String? addedBy;
  final VoidCallback? onRemove;

  const _WishCard({
    required this.wish,
    required this.client,
    required this.addedBy,
    required this.onRemove,
    super.key,
  });

  Future<void> _download(BuildContext context, WishAttachment document) async {
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => client.downloadMxcCached(document.url),
    );
    final bytes = result.result;
    if (bytes == null || !context.mounted) return;
    await MatrixFile(
      bytes: bytes,
      name: document.name,
      mimeType: document.mimeType,
    ).save(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final image = wish.image;
    final link = wish.link;
    final document = wish.document;
    final addedBy = this.addedBy;
    return Material(
      color: theme.colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.hardEdge,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (image != null) ...[
              Semantics(
                button: true,
                label: l10n.wishOpenPhoto,
                child: InkWell(
                  onTap: () => showDialog(
                    context: context,
                    builder: (_) => MxcImageViewer(image.url),
                  ),
                  child: MxcImage(
                    uri: image.url,
                    client: client,
                    width: 88,
                    height: 88,
                    fit: BoxFit.cover,
                    borderRadius: BorderRadius.circular(12),
                    placeholder: (_) => const SizedBox.square(
                      dimension: 88,
                      child: Icon(Icons.image_outlined),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(wish.title, style: theme.textTheme.titleMedium),
                  if (link != null)
                    _WishAction(
                      icon: Icons.link_outlined,
                      label: link.host,
                      onTap: () =>
                          UrlLauncher(context, link.toString()).launchUrl(),
                    ),
                  if (document != null)
                    _WishAction(
                      icon: Icons.description_outlined,
                      label: '${document.name} (${document.size.sizeString})',
                      onTap: () => _download(context, document),
                    ),
                  if (addedBy != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        l10n.wishAddedBy(addedBy),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (onRemove != null)
              IconButton(
                tooltip: l10n.remove,
                icon: const Icon(Icons.delete_outlined),
                onPressed: onRemove,
              ),
          ],
        ),
      ),
    );
  }
}

class _WishAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _WishAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(decoration: TextDecoration.underline),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
