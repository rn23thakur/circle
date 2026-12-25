// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

/// The Circle logo: a thin ring that fills into a disc and opens again.
/// Stays a still ring when the system asks for reduced motion.
class CircleMark extends StatefulWidget {
  final double size;

  const CircleMark({required this.size, super.key});

  @override
  State<CircleMark> createState() => _CircleMarkState();
}

class _CircleMarkState extends State<CircleMark>
    with SingleTickerProviderStateMixin {
  static const _curve = Cubic(0.65, 0, 0.35, 1);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );

  /// Size of the hole over one cycle: ring, close, disc, open, ring.
  late final Animation<double> _hole = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(1), weight: 55),
    TweenSequenceItem(
      tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: _curve)),
      weight: 15,
    ),
    TweenSequenceItem(tween: ConstantTween(0), weight: 12),
    TweenSequenceItem(
      tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: _curve)),
      weight: 15,
    ),
    TweenSequenceItem(tween: ConstantTween(1), weight: 3),
  ]).animate(_controller);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 0;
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
  Widget build(BuildContext context) => Semantics(
    label: 'Circle',
    image: true,
    child: CustomPaint(
      size: Size.square(widget.size),
      painter: _CircleMarkPainter(
        hole: _hole,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );
}

class _CircleMarkPainter extends CustomPainter {
  final Animation<double> hole;
  final Color color;

  _CircleMarkPainter({required this.hole, required this.color})
    : super(repaint: hole);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: center, radius: radius))
      // inner diameter is 76% of the outer one
      ..addOval(
        Rect.fromCircle(center: center, radius: radius * 0.76 * hole.value),
      );
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_CircleMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}
