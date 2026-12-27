// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/circle/widgets/circle_motion.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';

/// Past this many people the circle gets crowded, so it becomes a grid.
const int maxCirclePeople = 8;

const double _nodeWidth = 96;
const double _nodeHeight = 112;

/// Chooses people: a ring is out, a filled disc is in. A few people sit in a
/// circle around [centre], more make a grid that [query] can search.
class PeoplePicker extends StatelessWidget {
  final List<String> people;
  final Set<String> selected;
  final String Function(String) nameOf;
  final String? Function(String)? captionOf;
  final ValueChanged<String> onToggle;
  final Widget? centre;
  final String query;

  const PeoplePicker({
    required this.people,
    required this.selected,
    required this.nameOf,
    required this.onToggle,
    this.captionOf,
    this.centre,
    this.query = '',
    super.key,
  });

  Widget _node(String person) => _Person(
    key: ValueKey(person),
    name: nameOf(person),
    caption: captionOf?.call(person),
    selected: selected.contains(person),
    onTap: () => onToggle(person),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final radius = min(
        150.0,
        min(
          (constraints.maxWidth - _nodeWidth) / 2,
          (constraints.maxHeight - _nodeHeight) / 2,
        ),
      );
      // Too little room, for example with the keyboard open, also means a grid
      if (people.length <= maxCirclePeople && radius >= 110) {
        return TweenAnimationBuilder(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 520),
          curve: CircleMotion.easing,
          builder: (context, spread, _) => Stack(
            alignment: Alignment.center,
            children: [
              ?centre,
              for (final (i, person) in people.indexed)
                Transform.translate(
                  offset:
                      Offset.fromDirection(
                        -pi / 2 + i * 2 * pi / people.length,
                        radius,
                      ) *
                      spread,
                  child: _node(person),
                ),
            ],
          ),
        );
      }

      final search = query.trim().toLowerCase();
      final found = people
          .where((p) => nameOf(p).toLowerCase().contains(search))
          .toList();
      if (found.isEmpty) {
        return Center(child: Text(L10n.of(context).noOneByThatName));
      }
      return GridView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 112,
          mainAxisExtent: _nodeHeight,
        ),
        itemCount: found.length,
        itemBuilder: (context, i) => Center(child: _node(found[i])),
      );
    },
  );
}

class _Person extends StatelessWidget {
  final String name;
  final String? caption;
  final bool selected;
  final VoidCallback onTap;

  const _Person({
    required this.name,
    required this.caption,
    required this.selected,
    required this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          width: _nodeWidth,
          height: _nodeHeight,
          child: Column(
            children: [
              AnimatedContainer(
                duration: CircleMotion.enter,
                curve: CircleMotion.easing,
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  // The border growing inwards turns the ring into a disc
                  border: Border.all(
                    width: selected ? 32 : 3,
                    color: selected ? colors.onSurface : colors.outlineVariant,
                  ),
                ),
              ).withInitial(name, selected ? colors.surface : colors.onSurface),
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                caption ?? '',
                maxLines: 1,
                style: TextStyle(fontSize: 15, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension on Widget {
  /// Puts the first letter of [name] on top, outside of the thick border.
  Widget withInitial(String name, Color color) => Stack(
    alignment: Alignment.center,
    children: [
      this,
      ExcludeSemantics(
        child: Text(
          name.characters.firstOrNull?.toUpperCase() ?? '',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w300,
            color: color,
          ),
        ),
      ),
    ],
  );
}
