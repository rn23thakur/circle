// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/relationships/relationship_catalog.dart';
import 'package:fluffychat/utils/relationships/room_relationships.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// One "`from` is ___ of `to`" sentence being edited.
class RelationshipDraft {
  String from;
  String to;
  String label;

  RelationshipDraft({required this.from, required this.to, this.label = ''});
}

/// Asks about [me] and each of [others], prefilled with what is already saved.
/// Does nothing where this user can't write relationships.
Future<void> askRelationships(
  BuildContext context,
  Room room,
  List<String> others, {
  String? skipLabel,
}) async {
  final me = room.client.userID!;
  if (!others.any((other) => room.canEditRelationship(me, other))) return;
  final drafts = others.map((other) {
    final saved = room.relationshipBetween(me, other);
    return RelationshipDraft(
      from: saved?.from ?? me,
      to: saved?.to ?? other,
      label: saved?.label ?? '',
    );
  }).toList();
  await showRelationshipDialog(context, room, drafts, skipLabel: skipLabel);
}

/// With [people] given, both sides of the sentence can be chosen from them.
/// With [canRemove], the draft is an existing relationship.
Future<void> showRelationshipDialog(
  BuildContext context,
  Room room,
  List<RelationshipDraft> drafts, {
  List<String>? people,
  String? skipLabel,
  bool canRemove = false,
}) async {
  final result = await showDialog<_Result>(
    context: context,
    useRootNavigator: true,
    builder: (context) => _RelationshipDialog(
      room: room,
      drafts: drafts,
      people: people,
      skipLabel: skipLabel,
      canRemove: canRemove,
    ),
  );
  if (result == null || !context.mounted) return;
  await showFutureLoadingDialog(
    context: context,
    future: () async {
      for (final draft in drafts) {
        if (result == _Result.remove) {
          await room.removeRelationship(draft.from, draft.to);
        } else if (draft.label.trim().isNotEmpty && draft.from != draft.to) {
          await room.setRelationship(draft.from, draft.to, draft.label);
        }
      }
    },
  );
}

enum _Result { save, remove }

class _RelationshipDialog extends StatefulWidget {
  final Room room;
  final List<RelationshipDraft> drafts;
  final List<String>? people;
  final String? skipLabel;
  final bool canRemove;

  const _RelationshipDialog({
    required this.room,
    required this.drafts,
    required this.people,
    required this.skipLabel,
    required this.canRemove,
  });

  @override
  State<_RelationshipDialog> createState() => _RelationshipDialogState();
}

class _RelationshipDialogState extends State<_RelationshipDialog> {
  String get _me => widget.room.client.userID!;

  String _name(String userId) => widget.room
      .unsafeGetUserFromMemoryOrFallback(UserId(userId))
      .calcDisplayname();

  Widget _person(RelationshipDraft draft, {required bool isFrom}) {
    final l10n = L10n.of(context);
    final userId = isFrom ? draft.from : draft.to;
    final name = userId == _me
        ? (isFrom ? l10n.relationshipYou : l10n.relationshipYouObject)
        : _name(userId);
    const style = TextStyle(fontWeight: FontWeight.w500);
    final people = widget.people;
    final text = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 200),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
    if (people == null) return text;
    return PopupMenuButton<String>(
      tooltip: '',
      initialValue: userId,
      itemBuilder: (context) => [
        for (final id in people)
          PopupMenuItem(
            value: id,
            child: Text(id == _me ? l10n.relationshipYou : _name(id)),
          ),
      ],
      onSelected: (id) => setState(() {
        isFrom ? draft.from = id : draft.to = id;
        // Members who aren't admins stay on one side of the sentence.
        if (widget.room.ownPowerLevel.level < 100 &&
            draft.from != _me &&
            draft.to != _me) {
          isFrom ? draft.to = _me : draft.from = _me;
        }
      }),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [text, const Icon(Icons.arrow_drop_down)],
        ),
      ),
    );
  }

  /// A short run of the sentence that is never broken apart.
  Widget _phrase(List<Widget> children) =>
      Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: children);

  Widget _sentence(RelationshipDraft draft) {
    final l10n = L10n.of(context);
    final muted = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final single = widget.drafts.length == 1;
    // One line if it fits, otherwise three centred ones.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: OverflowBar(
        alignment: MainAxisAlignment.center,
        overflowAlignment: OverflowBarAlignment.center,
        spacing: 8,
        overflowSpacing: 8,
        children: [
          _phrase([
            _person(draft, isFrom: true),
            Text(
              draft.from == _me ? l10n.relationshipAre : l10n.relationshipIs,
              style: muted,
            ),
          ]),
          SizedBox(
            width: 180,
            child: _LabelField(
              initialValue: draft.label,
              labels: widget.room.relationshipLabels,
              autofocus: draft == widget.drafts.first,
              onChanged: (value) => draft.label = value,
            ),
          ),
          _phrase([
            Text(l10n.relationshipOf, style: muted),
            _person(draft, isFrom: false),
            if (single && !widget.canRemove)
              IconButton(
                tooltip: l10n.swapPeople,
                icon: const Icon(Icons.swap_horiz_outlined),
                onPressed: () => setState(() {
                  final from = draft.from;
                  draft.from = draft.to;
                  draft.to = from;
                }),
              ),
          ]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return AlertDialog(
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: widget.drafts.map(_sentence).toList(),
          ),
        ),
      ),
      actions: [
        if (widget.canRemove)
          TextButton(
            onPressed: () => Navigator.of(context).pop(_Result.remove),
            child: Text(
              l10n.remove,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.skipLabel ?? l10n.skip),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_Result.save),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// Type-to-autocomplete over [labels]; a new word can be added as typed.
class _LabelField extends StatefulWidget {
  final String initialValue;
  final List<String> labels;
  final bool autofocus;
  final void Function(String) onChanged;

  const _LabelField({
    required this.initialValue,
    required this.labels,
    required this.autofocus,
    required this.onChanged,
  });

  @override
  State<_LabelField> createState() => _LabelFieldState();
}

class _LabelFieldState extends State<_LabelField> {
  late final _controller = TextEditingController(text: widget.initialValue);
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => widget.onChanged(_controller.text));
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool _isKnown(String value) =>
      widget.labels.any((l) => l.toLowerCase() == value.trim().toLowerCase());

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    return RawAutocomplete<String>(
      textEditingController: _controller,
      focusNode: _focusNode,
      optionsBuilder: (value) {
        final typed = value.text.trim();
        if (typed.isEmpty) return const <String>[];
        return [
          ...suggestRelationships(typed, widget.labels),
          if (!_isKnown(typed)) typed,
        ];
      },
      optionsViewBuilder: (context, onSelected, options) {
        final highlighted = AutocompleteHighlightedOption.of(context);
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: 200,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, option) in options.indexed)
                    ListTile(
                      dense: true,
                      tileColor: i == highlighted
                          ? theme.colorScheme.surfaceContainerHighest
                          : null,
                      title: Text(
                        _isKnown(option)
                            ? option
                            : l10n.addNamedRelationship(option),
                      ),
                      onTap: () => onSelected(option),
                    ),
                ],
              ),
            ),
          ),
        );
      },
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) {
          // Tab accepts the highlighted suggestion, then moves on as usual.
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.tab) {
            onSubmitted();
          }
          return KeyEventResult.ignored;
        },
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          autofocus: widget.autofocus,
          autocorrect: false,
          inputFormatters: [
            LengthLimitingTextInputFormatter(maxRelationshipLabelLength),
          ],
          decoration: InputDecoration(
            isDense: true,
            hintText: l10n.relationship,
          ),
          onSubmitted: (_) => onSubmitted(),
        ),
      ),
    );
  }
}
