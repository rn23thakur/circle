// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/circle/widgets/circle_motion.dart';
import 'package:material_ui/material_ui.dart';

/// One disc dividing into a joined group of six and flowing back together.
///
/// A lighter version of design/motion/group-split/split.js.
class GroupSplit extends StatefulWidget {
  final double size;
  final Color color;

  const GroupSplit({required this.size, required this.color, super.key});

  @override
  State<GroupSplit> createState() => _GroupSplitState();
}

class _GroupSplitState extends State<GroupSplit>
    with SingleTickerProviderStateMixin {
  static final List<_Step> _steps = _buildSteps();
  static final double _seconds = _steps.fold(
    0,
    (sum, step) => sum + step.seconds,
  );

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_seconds * 1000).round()),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        // Rest on the full group
        ..value = 1 - (_splitSeconds + _holdSeconds / 2) / _seconds;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _GroupSplitPainter(
          progress: _controller,
          color: widget.color,
        ),
      ),
    ),
  );
}

const int _maxCount = 6;
const double _splitSeconds = 1.1;
const double _holdSeconds = 0.7;

/// Positions are on a 100 x 100 canvas.
class _Disc {
  final Offset center;
  final double radius;

  const _Disc(this.center, this.radius);

  static _Disc lerp(_Disc a, _Disc b, double t) => _Disc(
    Offset.lerp(a.center, b.center, t)!,
    a.radius + (b.radius - a.radius) * t,
  );
}

class _Step {
  final double seconds;
  final List<_Disc> from;
  final List<_Disc> to;

  const _Step(this.seconds, this.from, this.to);
}

/// A regular polygon of [count] discs.
List<_Disc> _layout(int count) {
  final radius = 22 * pow(count, -0.38).toDouble();
  if (count == 1) return [_Disc(const Offset(50, 50), radius)];
  final distance = 2.9 * radius / (2 * sin(pi / count));
  final start = switch (count) {
    2 => pi,
    4 => -0.75 * pi,
    _ => -pi / 2,
  };
  final points = [
    for (var i = 0; i < count; i++)
      Offset.fromDirection(start + i * 2 * pi / count, distance),
  ];
  // Triangles and pentagons sit too high otherwise
  final heights = points.map((point) => point.dy);
  final middle = (heights.reduce(min) + heights.reduce(max)) / 2;
  return [
    for (final point in points) _Disc(point + Offset(50, 50 - middle), radius),
  ];
}

/// Picks which disc divides, and where everyone goes, with the least movement.
_Step _divide(List<_Disc> from, List<_Disc> to) {
  _Step? best;
  var bestCost = double.infinity;
  for (var parent = 0; parent < from.length; parent++) {
    final source = [
      for (var i = 0; i < from.length; i++) ...[
        from[i],
        if (i == parent) from[i],
      ],
    ];
    for (var shift = 0; shift < to.length; shift++) {
      final target = [
        for (var i = 0; i < source.length; i++) to[(i + shift) % to.length],
      ];
      var cost = 0.0;
      for (var i = 0; i < source.length; i++) {
        cost += (source[i].center - target[i].center).distanceSquared;
      }
      if (cost < bestCost - 1e-6) {
        bestCost = cost;
        best = _Step(_splitSeconds, source, target);
      }
    }
  }
  return best!;
}

List<_Step> _buildSteps() {
  final one = _layout(1);
  var now = one;
  final steps = [_Step(_holdSeconds, now, now)];
  for (var count = 2; count <= _maxCount; count++) {
    final step = _divide(now, _layout(count));
    now = step.to;
    steps
      ..add(step)
      ..add(_Step(_holdSeconds, now, now));
  }
  return steps
    ..add(_Step(_splitSeconds, now, List.filled(now.length, one.single)));
}

class _GroupSplitPainter extends CustomPainter {
  final Animation<double> progress;
  final Color color;

  _GroupSplitPainter({required this.progress, required this.color})
    : super(repaint: progress);

  List<_Disc> _discs() {
    var time = progress.value * _GroupSplitState._seconds;
    for (final step in _GroupSplitState._steps) {
      if (time < step.seconds) {
        final t = CircleMotion.easing.transform(time / step.seconds);
        return [
          for (var i = 0; i < step.from.length; i++)
            _Disc.lerp(step.from[i], step.to[i], t),
        ];
      }
      time -= step.seconds;
    }
    return _GroupSplitState._steps.first.from;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.shortestSide / 100);
    final paint = Paint()..color = color;
    final discs = _discs();
    // Two discs share one strand, three or more close the ring
    final links = discs.length < 3 ? discs.length - 1 : discs.length;
    for (var i = 0; i < links; i++) {
      final a = discs[i];
      final b = discs[(i + 1) % discs.length];
      final radius = (a.radius + b.radius) / 2;
      final distance = (a.center - b.center).distance;
      // Strands start as thick as the discs and thin out while they part
      final stretch = ((distance - 0.8 * radius) / (2.1 * radius)).clamp(
        0.0,
        1.0,
      );
      final halfWidth = radius * (1 - 0.88 * stretch);
      canvas.drawLine(
        a.center,
        b.center,
        Paint()
          ..color = color
          ..strokeWidth = halfWidth * 2,
      );
    }
    for (final disc in discs) {
      canvas.drawCircle(disc.center, disc.radius, paint);
    }
  }

  @override
  bool shouldRepaint(_GroupSplitPainter oldDelegate) =>
      oldDelegate.color != color;
}
