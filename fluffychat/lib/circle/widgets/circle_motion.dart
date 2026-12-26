// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';

/// Circle's motion style, based on design/tokens.json.
abstract class CircleMotion {
  static const Curve easing = Cubic(0.65, 0, 0.35, 1);
  /// Half of loopMs, so that short loading times still show the motion.
  static const Duration loop = Duration(milliseconds: 1200);
  static const Duration enter = Duration(milliseconds: 320);
}

/// The ring closing into a disc and opening again, used while loading.
class CircleLoader extends StatefulWidget {
  final double size;

  const CircleLoader({this.size = 36, super.key});

  @override
  State<CircleLoader> createState() => _CircleLoaderState();
}

class _CircleLoaderState extends State<CircleLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: CircleMotion.loop,
  );

  /// Size of the hole: closes at once, rests as a disc, opens, rests as a ring.
  late final Animation<double> _hole = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 0.0,
      ).chain(CurveTween(curve: CircleMotion.easing)),
      weight: 30,
    ),
    TweenSequenceItem(tween: ConstantTween(0), weight: 20),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: 1.0,
      ).chain(CurveTween(curve: CircleMotion.easing)),
      weight: 30,
    ),
    TweenSequenceItem(tween: ConstantTween(1), weight: 20),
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
    label: L10n.of(context).loadingPleaseWait,
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _RingPainter(
          hole: _hole,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  final Animation<double> hole;
  final Color color;

  _RingPainter({required this.hole, required this.color})
    : super(repaint: hole);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addOval(Rect.fromCircle(center: center, radius: radius))
        ..addOval(
          Rect.fromCircle(center: center, radius: radius * 0.76 * hole.value),
        ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) => oldDelegate.color != color;
}

/// Lets a card fade and rise into place, one after the other by [index].
class Appear extends StatelessWidget {
  static const int _stepMs = 45;
  static const int _maxSteps = 10;

  final int index;
  final Widget child;

  const Appear({required this.index, required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final delay = min(index, _maxSteps) * _stepMs;
    final total = delay + CircleMotion.enter.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: CircleMotion.easing),
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 20 * (1 - value)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
