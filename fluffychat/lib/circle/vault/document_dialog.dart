// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/vault/vault_document.dart';
import 'package:fluffychat/circle/vault/vault_store.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:material_ui/material_ui.dart';

/// Where to keep a document. Without a [folder], Circle chooses it. The [name]
/// can be empty.
typedef DocumentPlace = ({VaultStore store, String name, VaultFolder? folder});

/// Asks where to save a new document. [stores] are the vaults to choose from.
Future<DocumentPlace?> askDocumentPlace(
  BuildContext context, {
  required List<VaultStore> stores,
  required VaultStore store,
}) => showDialog<DocumentPlace>(
  context: context,
  builder: (_) => _DocumentDialog(stores: stores, store: store),
);

/// Changes the name and folder of a saved [document].
Future<DocumentPlace?> editDocumentPlace(
  BuildContext context, {
  required VaultStore store,
  required VaultDocument document,
}) => showDialog<DocumentPlace>(
  context: context,
  builder: (_) =>
      _DocumentDialog(stores: [store], store: store, document: document),
);

class _DocumentDialog extends StatefulWidget {
  final List<VaultStore> stores;
  final VaultStore store;
  final VaultDocument? document;

  const _DocumentDialog({
    required this.stores,
    required this.store,
    this.document,
  });

  @override
  State<_DocumentDialog> createState() => _DocumentDialogState();
}

class _DocumentDialogState extends State<_DocumentDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.document?.name,
  );
  late VaultStore _store = widget.store;
  late VaultFolder? _folder = widget.document?.folder;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop((
    store: _store,
    name: VaultDocument.cleanName(_name.text),
    folder: _folder,
  ));

  Widget _dropdown<T>({
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
    String? helper,
  }) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 3,
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        value: value,
        isDense: true,
        isExpanded: true,
        items: items,
        onChanged: onChanged,
      ),
    ),
  );

  Widget _row(IconData icon, String text) => Row(
    spacing: 12,
    children: [
      Icon(icon, size: 20),
      Expanded(
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final locals = MatrixLocals(l10n);
    final isNew = widget.document == null;
    final sorts = isNew && _folder == null;
    return AlertDialog(
      title: Text(isNew ? l10n.vaultSaveDocument : l10n.vaultEditDocument),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 20,
            children: [
              const SizedBox.shrink(),
              if (widget.stores.length > 1)
                _dropdown<VaultStore>(
                  label: l10n.vaultWhere,
                  value: _store,
                  items: [
                    for (final store in widget.stores)
                      DropdownMenuItem(
                        value: store,
                        child: _row(
                          store.group == null
                              ? Icons.lock_outlined
                              : Icons.group_outlined,
                          store.group?.getLocalizedDisplayname(locals) ??
                              l10n.vaultOnlyMe,
                        ),
                      ),
                  ],
                  onChanged: (store) =>
                      setState(() => _store = store ?? _store),
                ),
              _dropdown<VaultFolder?>(
                label: l10n.vaultFolder,
                value: _folder,
                helper: sorts ? l10n.vaultSortNotice : null,
                items: [
                  if (isNew)
                    DropdownMenuItem(
                      value: null,
                      child: _row(
                        Icons.auto_awesome_motion_outlined,
                        l10n.vaultSortForMe,
                      ),
                    ),
                  for (final folder in VaultFolder.values)
                    DropdownMenuItem(
                      value: folder,
                      child: _row(folder.icon, folder.localized(l10n)),
                    ),
                ],
                onChanged: (folder) => setState(() => _folder = folder),
              ),
              TextField(
                controller: _name,
                maxLength: VaultDocument.maxNameLength,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: isNew ? l10n.vaultNameOptional : l10n.name,
                  counterText: '',
                ),
                onSubmitted: (_) => _save(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.save)),
      ],
    );
  }
}
