// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/circle/vault/document_dialog.dart';
import 'package:fluffychat/circle/vault/document_scanner.dart';
import 'package:fluffychat/circle/vault/document_sorter.dart';
import 'package:fluffychat/circle/vault/vault_document.dart';
import 'package:fluffychat/circle/vault/vault_store.dart';
import 'package:fluffychat/circle/widgets/circle_motion.dart';
import 'package:fluffychat/circle/widgets/tile_grid.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/client_download_content_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

typedef _Entry = ({VaultStore store, VaultDocument document});

/// The user's vault, which also shows the documents of their groups, or the
/// vault of one group. Documents are in folders.
class VaultPage extends StatefulWidget {
  /// Null for the user's own vault.
  final String? groupId;

  /// The open folder, or null to show all folders.
  final String? folder;

  const VaultPage({this.groupId, this.folder, super.key});

  @override
  State<VaultPage> createState() => _VaultPageState();
}

class _VaultPageState extends State<VaultPage> {
  late final Client _client = Matrix.of(context).client;
  late final List<VaultStore> _stores = _findStores();
  final TextEditingController _search = TextEditingController();
  final List<StreamSubscription<void>> _changes = [];

  /// The documents of each vault that has loaded.
  final Map<VaultStore, List<VaultDocument>> _documents = {};
  final Set<VaultStore> _failed = {};

  /// Shows only this vault, chosen with the buttons at the top.
  VaultStore? _only;

  List<VaultStore> _findStores() {
    final groupId = widget.groupId;
    if (groupId == null) {
      return [PersonalVault(_client), ...GroupVault.allOf(_client)];
    }
    final group = _client.getRoomById(RoomId(groupId));
    return [
      if (group != null && GroupVault.isSupported(group)) GroupVault(group),
    ];
  }

  @override
  void initState() {
    super.initState();
    for (final store in _stores) {
      _changes.add(store.changes.listen((_) => _load(store)));
      _load(store);
    }
  }

  @override
  void dispose() {
    for (final subscription in _changes) {
      subscription.cancel();
    }
    _search.dispose();
    super.dispose();
  }

  Future<void> _load(VaultStore store) async {
    try {
      final documents = await store.load();
      if (!mounted) return;
      setState(() {
        _documents[store] = documents;
        _failed.remove(store);
      });
    } catch (e, s) {
      Logs().w('Unable to load a vault', e, s);
      if (!mounted) return;
      setState(() => _failed.add(store));
    }
  }

  String _path({VaultFolder? folder}) {
    final groupId = widget.groupId;
    return Uri(
      path: groupId == null
          ? '/rooms/vault'
          : '/rooms/vault/${Uri.encodeComponent(groupId)}',
      queryParameters: folder == null ? null : {'folder': folder.name},
    ).toString();
  }

  String _nameOf(VaultStore store) {
    final l10n = L10n.of(context);
    return store.group?.getLocalizedDisplayname(MatrixLocals(l10n)) ??
        l10n.vaultOnlyMe;
  }

  Future<void> _add() async {
    final l10n = L10n.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final scan = await scanDocument(context);
    if (scan == null || !mounted) return;
    final stores = _stores.where((store) => store.canAdd).toList();
    final only = _only;
    final place = await askDocumentPlace(
      context,
      stores: stores,
      store: only != null && only.canAdd ? only : stores.first,
    );
    if (place == null || !mounted) return;

    final sorts = place.folder == null;
    final result = await showFutureLoadingDialog(
      context: context,
      title: sorts ? l10n.vaultSorting : null,
      future: () async {
        // At the same time as the upload. It never fails, but can be null
        final sorting = sorts
            ? sortDocument(_client, scan.bytes, scan.mimeType)
            : null;
        final url = await _client.uploadContent(
          scan.bytes,
          filename: 'document',
          contentType: scan.mimeType,
        );
        final sorted = await sorting;
        final fileName = VaultDocument.cleanName(
          scan.name.replaceFirst(RegExp(r'\.[A-Za-z0-9]{1,5}$'), ''),
        );
        final names = [place.name, sorted?.name ?? '', fileName];
        final document = VaultDocument(
          id: '',
          name: names.firstWhere(
            (name) => name.isNotEmpty,
            orElse: () => l10n.vaultUnnamed,
          ),
          folder: place.folder ?? sorted?.folder ?? VaultFolder.other,
          url: url,
          mimeType: scan.mimeType,
          size: scan.bytes.length,
          addedBy: _client.userID!,
          addedAt: DateTime.now(),
        );
        await place.store.add(document);
        return (document: document, isSorted: !sorts || sorted != null);
      },
    );
    final saved = result.result;
    if (saved == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          saved.isSorted
              ? l10n.vaultSavedIn(
                  saved.document.name,
                  saved.document.folder.localized(l10n),
                )
              : l10n.vaultNotSorted(saved.document.name),
        ),
        showCloseIcon: true,
      ),
    );
    if (mounted) await _load(place.store);
  }

  Future<void> _open(VaultDocument document) async {
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => _client.downloadMxcCached(document.url),
    );
    final bytes = result.result;
    if (bytes == null || !mounted) return;
    await viewDocument(context, document, bytes);
  }

  Future<void> _edit(_Entry entry) async {
    final place = await editDocumentPlace(
      context,
      store: entry.store,
      document: entry.document,
    );
    if (place == null || !mounted) return;
    final changed = entry.document.copyWith(
      name: place.name.isEmpty ? null : place.name,
      folder: place.folder,
    );
    await showFutureLoadingDialog(
      context: context,
      future: () => entry.store.edit(changed),
    );
    if (mounted) await _load(entry.store);
  }

  Future<void> _remove(_Entry entry) async {
    final l10n = L10n.of(context);
    final consent = await showOkCancelAlertDialog(
      context: context,
      title: l10n.vaultRemoveQuestion,
      message: entry.store.group == null
          ? entry.document.name
          : l10n.vaultRemoveForEveryone(entry.document.name),
      okLabel: l10n.remove,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (consent != OkCancelResult.ok || !mounted) return;
    await showFutureLoadingDialog(
      context: context,
      future: () => entry.store.remove(entry.document),
    );
    if (mounted) await _load(entry.store);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final folderName = widget.folder;
    final folder = folderName == null ? null : VaultFolder.parse(folderName);
    final title = folder != null
        ? folder.localized(l10n)
        : widget.groupId == null
        ? l10n.myVault
        : _stores.isEmpty
        ? l10n.vault
        : l10n.vaultOf(_nameOf(_stores.single));
    return Scaffold(
      appBar: AppBar(
        leading: Center(
          child: BackButton(
            onPressed: () => folder != null
                ? context.go(_path())
                : context.canPop()
                ? context.pop()
                : context.go('/rooms'),
          ),
        ),
        title: Text(title),
      ),
      body: MaxWidthBody(
        withScrolling: false,
        child: _stores.isEmpty
            ? _Message(
                icon: Icons.lock_outlined,
                text: l10n.vaultNotInThisChat,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _toolbar(l10n),
                  Expanded(child: _content(l10n, folder)),
                ],
              ),
      ),
    );
  }

  Widget _toolbar(L10n l10n) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // The scanner is part of the web app, see web/scanner.js
            if (kIsWeb && _stores.any((store) => store.canAdd))
              FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.document_scanner_outlined),
                label: Text(l10n.vaultAdd),
              ),
            SizedBox(
              width: 320,
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  hintText: l10n.vaultSearch,
                  prefixIcon: const Icon(Icons.search_outlined),
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        if (_stores.length > 1)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: Text(l10n.all),
                selected: _only == null,
                onSelected: (_) => setState(() => _only = null),
              ),
              for (final store in _stores)
                ChoiceChip(
                  label: Text(_nameOf(store)),
                  selected: _only == store,
                  onSelected: (_) => setState(() => _only = store),
                ),
            ],
          ),
      ],
    ),
  );

  Widget _content(L10n l10n, VaultFolder? folder) {
    final stores = _only == null ? _stores : [_only!];
    final entries = <_Entry>[
      for (final store in stores)
        for (final document in _documents[store] ?? const <VaultDocument>[])
          (store: store, document: document),
    ]..sort((a, b) => b.document.addedAt.compareTo(a.document.addedAt));

    if (entries.isEmpty) {
      if (stores.any(_failed.contains)) {
        return _Message(
          icon: Icons.error_outline_outlined,
          text: l10n.oopsSomethingWentWrong,
          onRetry: () => stores.forEach(_load),
        );
      }
      if (!stores.every(_documents.containsKey)) {
        return const Center(child: CircleLoader());
      }
      return _Message(icon: Icons.lock_outlined, text: l10n.vaultEmpty);
    }

    final query = _search.text.trim().toLowerCase();
    if (folder == null && query.isEmpty) {
      final folders = VaultFolder.values
          .map(
            (folder) => (
              folder: folder,
              count: entries
                  .where((entry) => entry.document.folder == folder)
                  .length,
            ),
          )
          .where((it) => it.count > 0)
          .toList();
      return TileGrid(
        itemCount: folders.length,
        itemBuilder: (context, i) => TileCard(
          leading: CircleAvatar(child: Icon(folders[i].folder.icon)),
          title: folders[i].folder.localized(l10n),
          subtitle: l10n.vaultCountDocuments(folders[i].count),
          onTap: () => context.go(_path(folder: folders[i].folder)),
        ),
      );
    }

    final found = entries
        .where((it) => folder == null || it.document.folder == folder)
        .where((it) => it.document.name.toLowerCase().contains(query))
        .toList();
    if (found.isEmpty) {
      return _Message(
        icon: Icons.search_off_outlined,
        text: l10n.vaultNothingFound,
      );
    }
    return TileGrid(
      itemCount: found.length,
      itemBuilder: (context, i) => _DocumentCard(
        document: found[i].document,
        details: _details(l10n, found[i]),
        onOpen: () => _open(found[i].document),
        onEdit: found[i].store.canAdd ? () => _edit(found[i]) : null,
        onRemove: found[i].store.canRemove(found[i].document)
            ? () => _remove(found[i])
            : null,
      ),
    );
  }

  /// Where the document is, who added it and when.
  String _details(L10n l10n, _Entry entry) {
    final group = entry.store.group;
    final addedBy = entry.document.addedBy;
    final date = DateFormat.yMMMd(
      Localizations.localeOf(context).languageCode,
    ).format(entry.document.addedAt);
    return [
      if (widget.groupId == null) _nameOf(entry.store),
      if (group != null)
        addedBy == _client.userID
            ? l10n.you
            : group
                  .unsafeGetUserFromMemoryOrFallback(addedBy)
                  .calcDisplayname(),
      date,
    ].join(' · ');
  }
}

class _DocumentCard extends StatelessWidget {
  final VaultDocument document;
  final String details;
  final VoidCallback onOpen;
  final VoidCallback? onEdit;
  final VoidCallback? onRemove;

  const _DocumentCard({
    required this.document,
    required this.details,
    required this.onOpen,
    required this.onEdit,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final onEdit = this.onEdit;
    final onRemove = this.onRemove;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: onOpen,
        child: Row(
          children: [
            Expanded(
              // Clicks anywhere on the card go to the InkWell
              child: IgnorePointer(
                child: ListTile(
                  leading: CircleAvatar(
                    child: Icon(
                      document.mimeType.startsWith('image/')
                          ? Icons.image_outlined
                          : Icons.description_outlined,
                    ),
                  ),
                  title: Text(
                    document.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    details,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            if (onEdit != null || onRemove != null)
              PopupMenuButton<VoidCallback>(
                useRootNavigator: true,
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  if (onEdit != null)
                    PopupMenuItem(
                      value: onEdit,
                      child: Text(l10n.vaultEditDocument),
                    ),
                  if (onRemove != null)
                    PopupMenuItem(value: onRemove, child: Text(l10n.remove)),
                ],
              ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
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
        spacing: 16,
        children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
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
