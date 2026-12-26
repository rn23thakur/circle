// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/pages/relationship_tree/graph_layout.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Motion and shapes follow design/mockups/relationships.html, which in turn
/// follows the "group split" brand motion: one disc divides into people who
/// stay joined by soft necks.

class GraphPerson {
  final String id;
  final String name;
  final Uri? avatar;
  final bool isMe;
  final bool invited;

  const GraphPerson({
    required this.id,
    required this.name,
    this.avatar,
    this.isMe = false,
    this.invited = false,
  });
}

class GraphLink {
  final String from;
  final String to;
  final String label;
  final int generation;
  final bool mutual;

  const GraphLink({
    required this.from,
    required this.to,
    required this.label,
    this.generation = 0,
    this.mutual = false,
  });
}

const _radius = 30.0;
const _splitRadius = 70.0;

class _Node {
  Offset home;
  Offset at;
  Offset velocity = Offset.zero;
  final double phase;

  _Node(this.home, this.at, this.phase);
}

class RelationshipGraph extends StatefulWidget {
  final List<GraphPerson> people;
  final List<GraphLink> links;
  final void Function(String userId) onTapPerson;
  final void Function(GraphLink link) onTapLink;

  const RelationshipGraph({
    required this.people,
    required this.links,
    required this.onTapPerson,
    required this.onTapLink,
    super.key,
  });

  @override
  State<RelationshipGraph> createState() => _RelationshipGraphState();
}

class _RelationshipGraphState extends State<RelationshipGraph>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _frame = ValueNotifier(0);
  final _nodes = <String, _Node>{};
  Offset _center = Offset.zero;
  Duration _elapsed = Duration.zero;
  Duration _previous = Duration.zero;
  bool _still = false;

  Offset _pan = Offset.zero;
  double _zoom = 1;
  bool _userMovedView = false;
  String? _focus;
  String? _dragging;
  Offset _downAt = Offset.zero;
  Offset _lastAt = Offset.zero;
  bool _moved = false;
  double _gestureZoom = 1;

  @override
  void initState() {
    super.initState();
    _relayout();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void didUpdateWidget(RelationshipGraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    _relayout();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _relayout() {
    final layout = layoutRelationshipGraph([
      for (final l in widget.links)
        (from: l.from, to: l.to, generation: l.generation),
    ]);
    final homes = {
      for (final e in layout.entries) e.key: Offset(e.value.x, e.value.y),
    };
    if (homes.isEmpty) return;
    var bounds = Rect.fromPoints(homes.values.first, homes.values.first);
    for (final home in homes.values) {
      bounds = bounds.expandToInclude(Rect.fromPoints(home, home));
    }
    _center = bounds.center;
    _nodes.removeWhere((id, _) => !homes.containsKey(id));
    var i = 0;
    for (final entry in homes.entries) {
      final node = _nodes[entry.key] ??= _Node(entry.value, _center, i * 1.7);
      node.home = entry.value;
      i++;
    }
  }

  /// 0 while still one disc, 1 once everyone has arrived.
  double get _split =>
      _still ? 1 : ((_elapsed.inMilliseconds - 350) / 1500).clamp(0, 1);

  double get _labelsShown =>
      _still ? 1 : ((_elapsed.inMilliseconds - 1900) / 500).clamp(0, 1);

  static double _smooth(double t) => t * t * (3 - 2 * t);

  /// In-out with a small overshoot, as in design/motion/group-split.
  static double _ease(double t) {
    const c = 0.7 * 1.525;
    if (t < 0.5) return pow(2 * t, 2) * ((c + 1) * 2 * t - c) / 2;
    return (pow(2 * t - 2, 2) * ((c + 1) * (2 * t - 2) + c) + 2) / 2;
  }

  void _tick(Duration elapsed) {
    final dt = min((elapsed - _previous).inMicroseconds / 16700, 2.0);
    _previous = elapsed;
    _elapsed = elapsed;
    final t = _split;
    final seconds = elapsed.inMilliseconds / 1000;
    for (final MapEntry(key: id, value: node) in _nodes.entries) {
      if (t < 1) {
        node.at = Offset.lerp(_center, node.home, _ease(t))!;
        continue;
      }
      if (_still) {
        if (_dragging != id) node.at = node.home;
        continue;
      }
      if (_dragging == id) continue;
      final target =
          node.home +
          Offset(
            sin(seconds / 1.4 + node.phase) * 4,
            cos(seconds / 1.7 + node.phase) * 4,
          );
      var force = (target - node.at) * 0.03;
      // Linked people get tugged along.
      for (final link in widget.links) {
        final other = link.from == id
            ? _nodes[link.to]
            : link.to == id
            ? _nodes[link.from]
            : null;
        if (other == null) continue;
        force += ((other.at - other.home) - (node.at - node.home)) * 0.012;
      }
      node.velocity = (node.velocity + force * dt) * 0.86;
      node.at += node.velocity * dt;
    }
    _frame.value++;
  }

  Offset _toScene(Offset local) => (local - _pan) / _zoom;

  String? _personAt(Offset scene) => _nodes.entries
      .where((e) => (e.value.at - scene).distance <= _radius + 6)
      .map((e) => e.key)
      .lastOrNull;

  GraphLink? _linkAt(Offset scene) => widget.links.where((link) {
    final path = _LinkShape.of(link, _nodes, _split);
    if (path == null) return false;
    final d = path.labelAt - scene;
    return d.dx.abs() <= 60 && d.dy.abs() <= 14;
  }).firstOrNull;

  void _zoomAt(Offset local, double factor) {
    final next = (_zoom * factor).clamp(0.3, 2.5);
    _pan = local - (local - _pan) * (next / _zoom);
    _zoom = next;
    _userMovedView = true;
    _frame.value++;
  }

  /// Centres the whole tree until the user pans or zooms.
  void _fit(Size size) {
    if (_userMovedView || _nodes.isEmpty) return;
    var bounds = Rect.fromCircle(center: _center, radius: _splitRadius);
    for (final node in _nodes.values) {
      bounds = bounds.expandToInclude(
        Rect.fromCircle(center: node.home, radius: _radius + 40),
      );
    }
    _zoom = min(
      1.3,
      min(size.width / bounds.width, size.height / bounds.height),
    ).clamp(0.3, 1.3);
    _pan = size.center(Offset.zero) - bounds.center * _zoom;
  }

  @override
  Widget build(BuildContext context) {
    _still = MediaQuery.disableAnimationsOf(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final labelStyle = (theme.textTheme.bodyMedium ?? const TextStyle())
        .copyWith(fontSize: 13);
    return LayoutBuilder(
      builder: (context, constraints) {
        _fit(constraints.biggest);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            _downAt = _lastAt = event.localPosition;
            _moved = false;
            _dragging = _personAt(_toScene(event.localPosition));
          },
          onPointerMove: (event) {
            if ((event.localPosition - _downAt).distance > 4) _moved = true;
            final node = _nodes[_dragging];
            if (node != null) {
              node.at = _toScene(event.localPosition);
              node.velocity = Offset.zero;
            } else {
              _pan += event.localPosition - _lastAt;
              _userMovedView = true;
            }
            _lastAt = event.localPosition;
            _frame.value++;
          },
          onPointerUp: (event) {
            final person = _dragging;
            _dragging = null;
            if (_moved) return;
            if (person != null) return widget.onTapPerson(person);
            final link = _linkAt(_toScene(event.localPosition));
            if (link != null) widget.onTapLink(link);
          },
          onPointerCancel: (_) => _dragging = null,
          onPointerSignal: (event) {
            if (event is PointerScrollEvent) {
              _zoomAt(event.localPosition, 1 - event.scrollDelta.dy / 600);
            } else if (event is PointerScaleEvent) {
              _zoomAt(event.localPosition, event.scale);
            }
          },
          onPointerPanZoomStart: (_) => _gestureZoom = 1,
          onPointerPanZoomUpdate: (event) {
            _pan += event.localPanDelta;
            _zoomAt(event.localPosition, event.scale / _gestureZoom);
            _gestureZoom = event.scale;
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.grab,
            onHover: (event) {
              final focus = _personAt(_toScene(event.localPosition));
              if (focus != _focus) setState(() => _focus = focus);
            },
            onExit: (_) => setState(() => _focus = null),
            child: ClipRect(
              child: ValueListenableBuilder(
                valueListenable: _frame,
                builder: (context, _, _) => _scene(colors, labelStyle),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _scene(ColorScheme colors, TextStyle labelStyle) {
    final t = _split;
    final details = _smooth((t * 2 - 1).clamp(0, 1));
    final near = {
      _focus,
      for (final l in widget.links)
        if (l.from == _focus || l.to == _focus) ...[l.from, l.to],
    };
    return Transform(
      transform: Matrix4.identity()
        ..translateByDouble(_pan.dx, _pan.dy, 0, 1)
        ..scaleByDouble(_zoom, _zoom, 1, 1),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _LinkPainter(
                links: widget.links,
                nodes: _nodes,
                split: t,
                labelsShown: _labelsShown,
                focus: _focus,
                color: colors.onSurface,
                background: colors.surface,
                labelStyle: labelStyle,
              ),
            ),
          ),
          for (final person in widget.people)
            if (_nodes[person.id] case final node?)
              Positioned(
                left: node.at.dx - 90,
                top: node.at.dy - _splitRadius,
                width: 180,
                child: Opacity(
                  opacity: _focus == null || near.contains(person.id)
                      ? 1
                      : 0.12,
                  child: _personView(person, t, details, colors),
                ),
              ),
        ],
      ),
    );
  }

  Widget _personView(
    GraphPerson person,
    double t,
    double details,
    ColorScheme colors,
  ) {
    final radius =
        _splitRadius + (_radius - _splitRadius) * _smooth(t.clamp(0, 1));
    final hollow = person.invited && t > 0.7;
    final hasPhoto = person.avatar != null && t == 1;
    final initial = person.name.trim().isEmpty
        ? '@'
        : person.name.trim().characters.first.toUpperCase();
    return Column(
      children: [
        SizedBox(
          height: _splitRadius * 2,
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                if (person.isMe)
                  Opacity(
                    opacity: details,
                    child: Container(
                      width: radius * 2 + 14,
                      height: radius * 2 + 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.onSurface, width: 2.5),
                      ),
                    ),
                  ),
                Container(
                  width: radius * 2,
                  height: radius * 2,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hollow ? colors.surface : colors.onSurface,
                    border: Border.all(color: colors.onSurface, width: 6),
                  ),
                  child: hasPhoto
                      ? Avatar(
                          mxContent: person.avatar,
                          name: person.name,
                          size: radius * 2 - 6,
                        )
                      : Opacity(
                          opacity: details,
                          child: Text(
                            initial,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w300,
                              color: hollow ? colors.onSurface : colors.surface,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
        // Sits just under the disc, over the lower half of the tall box above.
        Transform.translate(
          offset: const Offset(0, -(_splitRadius - _radius - 10)),
          child: Opacity(
            opacity: details,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surface.withAlpha(220),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  person.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The outline of one link and where its label goes.
class _LinkShape {
  final Path path;
  final bool filled;
  final Offset labelAt;

  _LinkShape(this.path, this.filled, this.labelAt);

  static _LinkShape? of(
    GraphLink link,
    Map<String, _Node> nodes,
    double split,
  ) {
    final from = nodes[link.from], to = nodes[link.to];
    if (from == null || to == null) return null;
    final a = from.at, b = to.at;
    final delta = b - a;
    final length = delta.distance;
    if (length < 1) return null;
    final u = delta / length;
    final n = Offset(-u.dy, u.dx);
    final middle = a + delta / 2;

    // A straight link that would run through someone else bends around them.
    final blocked = nodes.values.any((node) {
      if (node == from || node == to) return false;
      final along = (node.home - from.home);
      final line = (to.home - from.home);
      final f =
          (along.dx * line.dx + along.dy * line.dy) / line.distanceSquared;
      return f > 0 && f < 1 && (along - line * f).distance < _radius + 12;
    });
    if (blocked) {
      final bend = middle + Offset(0, rowSpacing * 0.8);
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..quadraticBezierTo(bend.dx, bend.dy, b.dx, b.dy);
      return _LinkShape(
        path,
        false,
        middle + const Offset(0, rowSpacing * 0.4),
      );
    }
    if (link.mutual) {
      final path = Path()
        ..moveTo((a + u * (_radius + 6)).dx, (a + u * (_radius + 6)).dy)
        ..lineTo((b - u * (_radius + 6)).dx, (b - u * (_radius + 6)).dy);
      return _LinkShape(path, false, middle);
    }

    // The neck is as thick as the discs while they divide, then thins out.
    final r =
        _splitRadius +
        (_radius - _splitRadius) *
            _RelationshipGraphState._smooth(split.clamp(0, 1));
    final s = _RelationshipGraphState._smooth(
      ((length - r) / (3 * r)).clamp(0, 1),
    );
    final half = r * 0.95 + (1.4 - r * 0.95) * s;
    final flare = 1.45 + (0.28 - 1.45) * s;
    final c = r * cos(flare), w = r * sin(flare);
    final k = min(r * 1.2, length * 0.38);
    Offset p(Offset o, double along, double side) => o + u * along + n * side;
    final path = Path();
    Offset start(double side) => p(a, c, w * side);
    Offset end(double side) => p(b, -c, w * side);
    List<Offset> curve(double side) => [
      p(a, k, half * side),
      p(middle, -length * 0.12, half * side),
      p(middle, 0, half * side),
      p(middle, length * 0.12, half * side),
      p(b, -k, half * side),
    ];
    final top = curve(1), bottom = curve(-1);
    void cubic(Offset x, Offset y, Offset z) =>
        path.cubicTo(x.dx, x.dy, y.dx, y.dy, z.dx, z.dy);
    path.moveTo(start(1).dx, start(1).dy);
    cubic(top[0], top[1], top[2]);
    cubic(top[3], top[4], end(1));
    path.lineTo(end(-1).dx, end(-1).dy);
    cubic(bottom[4], bottom[3], bottom[2]);
    cubic(bottom[1], bottom[0], start(-1));
    path.close();
    return _LinkShape(path, true, middle);
  }
}

class _LinkPainter extends CustomPainter {
  final List<GraphLink> links;
  final Map<String, _Node> nodes;
  final double split;
  final double labelsShown;
  final String? focus;
  final Color color;
  final Color background;
  final TextStyle labelStyle;

  _LinkPainter({
    required this.links,
    required this.nodes,
    required this.split,
    required this.labelsShown,
    required this.focus,
    required this.color,
    required this.background,
    required this.labelStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final shapes = [
      for (final link in links)
        if (_LinkShape.of(link, nodes, split) case final shape?) (link, shape),
    ];
    double strength(GraphLink l) =>
        focus == null || l.from == focus || l.to == focus ? 1 : 0.12;

    for (final (link, shape) in shapes) {
      final paint = Paint()..color = color.withValues(alpha: strength(link));
      if (shape.filled) {
        canvas.drawPath(shape.path, paint);
        continue;
      }
      // Mutual links are dotted.
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: strength(link) * labelsShown);
      for (final metric in shape.path.computeMetrics()) {
        for (var d = 0.0; d < metric.length; d += link.mutual ? 10 : 4) {
          canvas.drawPath(
            metric.extractPath(d, d + (link.mutual ? 1 : 4)),
            paint,
          );
        }
      }
    }

    if (labelsShown == 0) return;
    for (final (link, shape) in shapes) {
      final alpha = strength(link) * labelsShown;
      final painter = TextPainter(
        text: TextSpan(
          text: link.label,
          style: labelStyle.copyWith(color: color.withValues(alpha: alpha)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final arrow = link.mutual ? 0.0 : 16.0;
      final pill = Rect.fromCenter(
        center: shape.labelAt,
        width: painter.width + arrow + 18,
        height: 24,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(pill, const Radius.circular(12)),
        Paint()..color = background,
      );
      painter.paint(
        canvas,
        Offset(pill.left + 9, shape.labelAt.dy - painter.height / 2),
      );
      painter.dispose();
      if (link.mutual) continue;

      // The arrow points from the first person in the sentence to the second.
      canvas.save();
      canvas.translate(pill.right - 13, shape.labelAt.dy);
      canvas.rotate((nodes[link.to]!.at - nodes[link.from]!.at).direction);
      canvas.drawPath(
        Path()
          ..moveTo(-5, 0)
          ..lineTo(5, 0)
          ..moveTo(1, -4)
          ..lineTo(5, 0)
          ..lineTo(1, 4),
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_LinkPainter oldDelegate) => true;
}
