// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// One disc dividing into a joined group of six and flowing back together.
///
/// The motion of design/motion/group-split/split.js. Keep the two in step.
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

  static final Future<FragmentProgram> _program = FragmentProgram.fromAsset(
    'shaders/group_split.frag',
  );

  FragmentShader? _shader;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_seconds * 1000).round()),
  );

  @override
  void initState() {
    super.initState();
    _program.then((program) {
      if (mounted) setState(() => _shader = program.fragmentShader());
    });
  }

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
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: widget.size,
          child: shader == null
              ? null
              : CustomPaint(
                  painter: _GroupSplitPainter(
                    shader: shader,
                    progress: _controller,
                    color: widget.color,
                    pixelRatio: MediaQuery.devicePixelRatioOf(context),
                  ),
                ),
        ),
      ),
    );
  }
}

const int _maxCount = 6;
const double _splitSeconds = 1.1;
const double _holdSeconds = 0.7;

/// Half width of a joining line, as a fraction of the disc radius.
const double _line = 0.12;

/// How softly a line flows into each disc.
const double _fillet = 0.45;

/// Space between neighbouring discs at rest, as a fraction of their radius.
const double _gap = 0.9;

double _smooth(double t) => t * t * (3 - 2 * t);

/// Ease in and out with a small overshoot, so the discs wobble into place.
double _wobble(double t) {
  const c = 0.7 * 1.525;
  if (t < 0.5) return 4 * t * t * ((c + 1) * 2 * t - c) / 2;
  final u = 2 * t - 2;
  return (u * u * ((c + 1) * u + c) + 2) / 2;
}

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
  final double Function(double) ease;

  const _Step(this.seconds, this.from, this.to, {this.ease = _wobble});
}

/// A regular polygon of [count] discs.
List<_Disc> _layout(int count) {
  final radius = 22 * pow(count, -0.38).toDouble();
  if (count == 1) return [_Disc(const Offset(50, 50), radius)];
  final distance = (2 + _gap) * radius / (2 * sin(pi / count));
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
    ..add(
      _Step(
        _splitSeconds,
        now,
        List.filled(now.length, one.single),
        ease: _smooth,
      ),
    );
}

class _GroupSplitPainter extends CustomPainter {
  final FragmentShader shader;
  final Animation<double> progress;
  final Color color;
  final double pixelRatio;

  _GroupSplitPainter({
    required this.shader,
    required this.progress,
    required this.color,
    required this.pixelRatio,
  }) : super(repaint: progress);

  List<_Disc> _discs() {
    var time = progress.value * _GroupSplitState._seconds;
    for (final step in _GroupSplitState._steps) {
      if (time < step.seconds) {
        final t = step.ease(time / step.seconds);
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
    final discs = _discs();
    var index = 0;
    void set(double value) => shader.setFloat(index++, value);

    // In the order of the uniforms in shaders/group_split.frag
    set(size.shortestSide);
    set(100 / (size.shortestSide * pixelRatio));
    set(color.r);
    set(color.g);
    set(color.b);
    set(color.a);
    for (var i = 0; i < _maxCount; i++) {
      // Spare slots repeat the first disc
      final disc = discs[i < discs.length ? i : 0];
      set(disc.center.dx);
      set(disc.center.dy);
      set(disc.radius);
    }

    // Two discs share one strand, three or more close the ring
    final links = discs.length < 3 ? discs.length - 1 : discs.length;
    final joins = <(double, double)>[];
    for (var i = 0; i < _maxCount; i++) {
      var start = Offset.zero;
      var delta = Offset.zero;
      // A strand this thin is never visible, which leaves the slot unused
      var join = (-1000.0, 0.0);
      if (i < links) {
        final a = discs[i];
        final b = discs[(i + 1) % discs.length];
        final radius = (a.radius + b.radius) / 2;
        final distance = (b.center - a.center).distance;
        if (distance >= 0.01) {
          start = a.center;
          delta = b.center - a.center;
          // Strands start as thick as the discs and thin out while they part
          final side = (2 + _gap) * radius;
          final stretch = _smooth(
            ((distance - 0.8 * radius) / (side - 0.8 * radius)).clamp(0.0, 1.0),
          );
          join = (
            radius * (1 - (1 - _line) * stretch),
            _fillet * radius * _smooth((distance / radius).clamp(0.0, 1.0)),
          );
        }
      }
      set(start.dx);
      set(start.dy);
      set(delta.dx);
      set(delta.dy);
      joins.add(join);
    }
    for (final (halfWidth, fillet) in joins) {
      set(halfWidth);
      set(fillet);
    }

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_GroupSplitPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.pixelRatio != pixelRatio;
}
