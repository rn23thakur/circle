// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/widgets/circle_motion.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/widgets/hover_builder.dart';
import 'package:material_ui/material_ui.dart';

/// Cards which fill the width: one column on phones, several on desktops.
class TileGrid extends StatelessWidget {
  final int itemCount;
  final Widget Function(BuildContext context, int index) itemBuilder;

  const TileGrid({
    required this.itemCount,
    required this.itemBuilder,
    super.key,
  });

  @override
  Widget build(BuildContext context) => GridView.builder(
    padding: const EdgeInsets.all(16),
    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 440,
      mainAxisExtent: MediaQuery.textScalerOf(context).scale(96),
      mainAxisSpacing: 16,
      crossAxisSpacing: 16,
    ),
    itemCount: itemCount,
    itemBuilder: (context, i) =>
        Appear(index: i, child: itemBuilder(context, i)),
  );
}

class TileCard extends StatelessWidget {
  final Widget leading;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  const TileCard({
    required this.leading,
    required this.title,
    required this.onTap,
    this.subtitle,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return HoverBuilder(
      builder: (context, hovered) => AnimatedScale(
        scale: hovered ? 1.02 : 1,
        duration: FluffyThemes.animationDuration,
        curve: CircleMotion.easing,
        child: Material(
          color: hovered
              ? Theme.of(context).colorScheme.surfaceContainerHigh
              : Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.hardEdge,
          child: InkWell(
            onTap: onTap,
            // Clicks anywhere on the card go to the InkWell
            child: IgnorePointer(
              child: Center(
                child: ListTile(
                  leading: leading,
                  title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: subtitle == null
                      ? null
                      : Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                  trailing: const Icon(Icons.chevron_right_outlined),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
