// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:file_picker/file_picker.dart';
import 'package:fluffychat/circle/wishlist/wish.dart';
import 'package:fluffychat/circle/wishlist/wishlist_store.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/file_selector.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Lets the user add a wish. Returns true when one was added.
Future<bool> showAddWishSheet(
  BuildContext context,
  Client client,
  WishlistStore store,
) async =>
    await showAdaptiveBottomSheet<bool>(
      context: context,
      builder: (_) => _AddWishSheet(client: client, store: store),
    ) ??
    false;

class _AddWishSheet extends StatefulWidget {
  final Client client;
  final WishlistStore store;

  const _AddWishSheet({required this.client, required this.store});

  @override
  State<_AddWishSheet> createState() => _AddWishSheetState();
}

class _AddWishSheetState extends State<_AddWishSheet> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _link = TextEditingController();
  MatrixFile? _image;
  MatrixFile? _document;
  String? _titleError;
  String? _linkError;

  @override
  void dispose() {
    _title.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<MatrixFile?> _pick(FileType type) async {
    final file = (await selectFiles(context, type: type)).firstOrNull;
    if (file == null) return null;
    return MatrixFile(bytes: await file.readAsBytes(), name: file.name);
  }

  Future<void> _pickImage() async {
    final l10n = L10n.of(context);
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final image = await _pick(FileType.image);
    if (image == null || !mounted) return;
    if (!image.mimeType.startsWith('image/')) {
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text(l10n.wishNotAnImage)),
      );
      return;
    }
    setState(() => _image = image);
  }

  Future<void> _pickDocument() async {
    final document = await _pick(FileType.any);
    if (document == null || !mounted) return;
    setState(() => _document = document);
  }

  Future<WishAttachment?> _upload(MatrixFile? file) async {
    if (file == null) return null;
    final url = await widget.client.uploadContent(
      file.bytes,
      filename: file.name,
      contentType: file.mimeType,
    );
    return WishAttachment(
      url: url,
      name: file.name,
      mimeType: file.mimeType,
      size: file.size,
    );
  }

  Future<void> _save() async {
    final l10n = L10n.of(context);
    final title = _title.text.trim();
    final linkText = _link.text.trim();
    final link = Wish.parseLink(linkText);
    setState(() {
      _titleError = title.isEmpty ? l10n.wishNeedsDescription : null;
      _linkError = linkText.isNotEmpty && link == null
          ? l10n.wishInvalidLink
          : null;
    });
    if (_titleError != null || _linkError != null) return;

    final result = await showFutureLoadingDialog(
      context: context,
      future: () async => widget.store.add(
        Wish(
          id: '',
          title: title,
          link: link,
          image: await _upload(_image),
          document: await _upload(_document),
          addedBy: widget.client.userID!,
          addedAt: DateTime.now(),
        ),
      ),
    );
    if (result.error != null || !mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final image = _image;
    final document = _document;
    return Scaffold(
      appBar: AppBar(
        leading: CloseButton(onPressed: () => Navigator.of(context).pop(false)),
        title: Text(l10n.addWish),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _title,
            autofocus: true,
            minLines: 1,
            maxLines: 4,
            maxLength: Wish.maxTitleLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: l10n.wishDescription,
              errorText: _titleError,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _link,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.link_outlined),
              labelText: l10n.wishProductLink,
              errorText: _linkError,
            ),
          ),
          const SizedBox(height: 16),
          if (image == null)
            ListTile(
              leading: const Icon(Icons.add_photo_alternate_outlined),
              title: Text(l10n.wishAddPhoto),
              onTap: _pickImage,
            )
          else
            _PickedFile(
              file: image,
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  image.bytes,
                  width: 40,
                  height: 40,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const Icon(Icons.image_outlined),
                ),
              ),
              onRemove: () => setState(() => _image = null),
            ),
          if (document == null)
            ListTile(
              leading: const Icon(Icons.note_add_outlined),
              title: Text(l10n.wishAddDocument),
              onTap: _pickDocument,
            )
          else
            _PickedFile(
              file: document,
              leading: const Icon(Icons.description_outlined),
              onRemove: () => setState(() => _document = null),
            ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.add_outlined),
            label: Text(l10n.addWish),
          ),
        ],
      ),
    );
  }
}

class _PickedFile extends StatelessWidget {
  final MatrixFile file;
  final Widget leading;
  final VoidCallback onRemove;

  const _PickedFile({
    required this.file,
    required this.leading,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) => ListTile(
    leading: leading,
    title: Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: IconButton(
      tooltip: L10n.of(context).remove,
      icon: const Icon(Icons.close_outlined),
      onPressed: onRemove,
    ),
  );
}
