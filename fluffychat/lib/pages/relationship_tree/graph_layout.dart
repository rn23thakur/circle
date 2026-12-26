// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

/// An edge for layout: [to] sits [generation] rows below [from].
typedef LayoutEdge = ({String from, String to, int generation});

const columnSpacing = 190.0;
const rowSpacing = 180.0;

/// Places everyone who has a relationship: generations in rows, unconnected
/// families side by side. Where links contradict, the first one walked wins.
Map<String, Point<double>> layoutRelationshipGraph(List<LayoutEdge> edges) {
  final links = <String, List<({String other, int offset})>>{};
  for (final e in edges) {
    (links[e.from] ??= []).add((other: e.to, offset: e.generation));
    (links[e.to] ??= []).add((other: e.from, offset: -e.generation));
  }

  final positions = <String, Point<double>>{};
  final seen = <String>{};
  var left = 0.0;
  for (final start in links.keys.toList()..sort()) {
    if (seen.contains(start)) continue;
    final level = {start: 0};
    final queue = [start];
    seen.add(start);
    for (var i = 0; i < queue.length; i++) {
      for (final link in links[queue[i]]!) {
        if (!seen.add(link.other)) continue;
        level[link.other] = level[queue[i]]! + link.offset;
        queue.add(link.other);
      }
    }

    final top = level.values.reduce(min);
    final rows = <int, List<String>>{};
    for (final id in queue) {
      (rows[level[id]! - top] ??= []).add(id);
    }
    final width = rows.values.map((r) => r.length).reduce(max);
    final x = <String, double>{};
    void place(List<String> row) {
      for (var i = 0; i < row.length; i++) {
        x[row[i]] = left + ((width - row.length) / 2 + i) * columnSpacing;
      }
    }

    final order = rows.keys.toList()..sort();
    for (final r in order) {
      place(rows[r]!);
    }
    // Pull people under the ones they are linked to, to reduce crossings.
    for (var sweep = 0; sweep < 4; sweep++) {
      for (final r in sweep.isEven ? order : order.reversed) {
        double pull(String id) {
          final others = links[id]!.map((l) => x[l.other]!);
          return others.reduce((a, b) => a + b) / others.length;
        }

        final target = {for (final id in rows[r]!) id: pull(id)};
        rows[r]!.sort((a, b) => target[a]!.compareTo(target[b]!));
        place(rows[r]!);
      }
    }
    // Then move people within their row while that shortens the links, so
    // that those linked side by side end up next to each other.
    double length(List<String> row) {
      place(row);
      return [
        for (final id in row)
          for (final link in links[id]!) (x[link.other]! - x[id]!).abs(),
      ].fold(0, (a, b) => a + b);
    }

    for (var improved = true; improved;) {
      improved = false;
      for (final r in order) {
        for (final id in [...rows[r]!]) {
          var best = rows[r]!;
          var shortest = length(best);
          for (var i = 0; i < rows[r]!.length; i++) {
            final row = [...rows[r]!]
              ..remove(id)
              ..insert(i, id);
            final candidate = length(row);
            if (candidate < shortest - 0.1) {
              best = row;
              shortest = candidate;
              improved = true;
            }
          }
          rows[r] = best;
          place(best);
        }
      }
    }

    for (final r in order) {
      for (final id in rows[r]!) {
        positions[id] = Point(x[id]!, r * rowSpacing);
      }
    }
    left += width * columnSpacing;
  }
  return positions;
}
