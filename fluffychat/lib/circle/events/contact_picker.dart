// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/events/event_store.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the chosen people or groups, with a button to choose others.
class ContactField extends StatelessWidget {
  final String title;
  final String description;
  final List<EventContact> contacts;
  final Set<String> selected;
  final void Function(Set<String> ids) onChanged;

  const ContactField({
    required this.title,
    required this.description,
    required this.contacts,
    required this.selected,
    required this.onChanged,
    super.key,
  });

  /// Someone else may have chosen people or groups that this user can't see.
  String _nameOf(String id) =>
      contacts.where((contact) => contact.id == id).firstOrNull?.name ??
      id.substring(1).split(':').first;

  Future<void> _choose(BuildContext context) async {
    final ids = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _ContactPicker(
        title: title,
        contacts: contacts,
        selected: selected,
      ),
    );
    if (ids != null) onChanged(ids);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(title, style: theme.textTheme.titleMedium),
        Text(
          description,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final id in selected)
              InputChip(
                label: Text(_nameOf(id)),
                onDeleted: () => onChanged({...selected}..remove(id)),
              ),
            ActionChip(
              avatar: const Icon(Icons.add_outlined),
              label: Text(L10n.of(context).add),
              onPressed: () => _choose(context),
            ),
          ],
        ),
      ],
    );
  }
}

class _ContactPicker extends StatefulWidget {
  final String title;
  final List<EventContact> contacts;
  final Set<String> selected;

  const _ContactPicker({
    required this.title,
    required this.contacts,
    required this.selected,
  });

  @override
  State<_ContactPicker> createState() => _ContactPickerState();
}

class _ContactPickerState extends State<_ContactPicker> {
  late final Set<String> _selected = {...widget.selected};
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final matches = widget.contacts
        .where((contact) => contact.name.toLowerCase().contains(_search))
        .toList();
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 440,
        height: 440,
        child: widget.contacts.isEmpty
            ? Center(
                child: Text(l10n.noContactsYet, textAlign: TextAlign.center),
              )
            : Column(
                spacing: 8,
                children: [
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: l10n.search,
                      prefixIcon: const Icon(Icons.search_outlined),
                    ),
                    onChanged: (text) =>
                        setState(() => _search = text.trim().toLowerCase()),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, i) {
                        final (:id, :name, :avatar) = matches[i];
                        return CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          secondary: Avatar(mxContent: avatar, name: name),
                          title: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          value: _selected.contains(id),
                          onChanged: (_) => setState(() {
                            if (!_selected.remove(id)) _selected.add(id);
                          }),
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_selected),
          child: Text(l10n.ok),
        ),
      ],
    );
  }
}
