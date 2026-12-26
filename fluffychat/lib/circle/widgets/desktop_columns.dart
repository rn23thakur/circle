// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/circle/widgets/circle_motion.dart';
import 'package:material_ui/material_ui.dart';

/// Below this width, desktop layouts fall back to one column.
const double _twoColumnWidth = 800;

/// Puts two parts of a page next to each other when there is enough space.
class SideBySide extends StatelessWidget {
  final Widget left;
  final Widget right;

  const SideBySide({required this.left, required this.right, super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth < _twoColumnWidth
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [left, right],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 48,
            children: [
              Expanded(child: left),
              Expanded(child: right),
            ],
          ),
  );
}

/// A settings page. On desktops, every part between two [Divider]s becomes a
/// card, and the cards fill two columns. On phones it is a plain column.
class SectionColumns extends StatelessWidget {
  final List<Widget> children;

  const SectionColumns({required this.children, super.key});

  List<List<Widget>> _sections() {
    final sections = <List<Widget>>[[]];
    for (final child in children) {
      if (child is Divider) {
        sections.add([]);
      } else {
        sections.last.add(child);
      }
    }
    return sections.where((section) => section.isNotEmpty).toList();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < _twoColumnWidth) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        );
      }
      final sections = _sections();
      final columns = List.generate(
        max(1, min(2, sections.length)),
        (_) => <Widget>[],
      );
      final lengths = List.filled(columns.length, 0);
      for (var i = 0; i < sections.length; i++) {
        final shortest = lengths.indexOf(lengths.reduce(min));
        lengths[shortest] += sections[i].length;
        columns[shortest].add(
          Appear(
            index: i,
            child: _SectionCard(children: sections[i]),
          ),
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 24,
        children: [
          for (final column in columns)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 24,
                children: column,
              ),
            ),
        ],
      );
    },
  );
}

class _SectionCard extends StatelessWidget {
  final List<Widget> children;

  const _SectionCard({required this.children});

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    borderRadius: BorderRadius.circular(20),
    clipBehavior: Clip.hardEdge,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}
