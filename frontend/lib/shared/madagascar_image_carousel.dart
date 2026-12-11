import 'dart:async';

import 'package:flutter/material.dart';

class MadagascarImageBackground extends StatelessWidget {
  const MadagascarImageBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surface;
    final dark = theme.brightness == Brightness.dark;
    final overlayAlphas = const [0.48, 0.34, 0.52];
    return Stack(
      fit: StackFit.expand,
      children: [
        if (dark)
          const MadagascarNightBackdrop()
        else ...[
          const MadagascarImageCarousel(),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: overlayAlphas
                    .map((alpha) => surface.withValues(alpha: alpha))
                    .toList(),
              ),
            ),
          ),
        ],
        child,
      ],
    );
  }
}

class MadagascarNightBackdrop extends StatelessWidget {
  const MadagascarNightBackdrop({super.key});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 650),
    tween: Tween(begin: 0, end: 1),
    builder: (context, opacity, child) =>
        Opacity(opacity: opacity, child: child),
    child: const CustomPaint(
      painter: _MadagascarNightPainter(),
      size: Size.infinite,
    ),
  );
}

class _MadagascarNightPainter extends CustomPainter {
  const _MadagascarNightPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0B1C2A), Color(0xFF10293A), Color(0xFF0A1928)],
        ).createShader(bounds),
    );

    final map = Path()
      ..moveTo(size.width * 0.76, size.height * 0.10)
      ..cubicTo(
        size.width * 0.72,
        size.height * 0.20,
        size.width * 0.70,
        size.height * 0.30,
        size.width * 0.70,
        size.height * 0.39,
      )
      ..cubicTo(
        size.width * 0.66,
        size.height * 0.52,
        size.width * 0.69,
        size.height * 0.67,
        size.width * 0.75,
        size.height * 0.82,
      )
      ..cubicTo(
        size.width * 0.78,
        size.height * 0.91,
        size.width * 0.84,
        size.height * 0.94,
        size.width * 0.87,
        size.height * 0.85,
      )
      ..cubicTo(
        size.width * 0.91,
        size.height * 0.70,
        size.width * 0.89,
        size.height * 0.56,
        size.width * 0.87,
        size.height * 0.43,
      )
      ..cubicTo(
        size.width * 0.88,
        size.height * 0.31,
        size.width * 0.85,
        size.height * 0.19,
        size.width * 0.82,
        size.height * 0.11,
      )
      ..quadraticBezierTo(
        size.width * 0.79,
        size.height * 0.04,
        size.width * 0.76,
        size.height * 0.10,
      )
      ..close();
    canvas.drawPath(
      map,
      Paint()
        ..color = const Color(0xFF17384A).withValues(alpha: 0.72)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      map,
      Paint()
        ..color = const Color(0xFF68C9BB).withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    final contourPaint = Paint()
      ..color = const Color(0xFF75B8B1).withValues(alpha: 0.10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var index = 0; index < 5; index++) {
      final inset = index * 13.0;
      final contour = Path()
        ..moveTo(size.width * 0.56 + inset, size.height * (0.25 + index * 0.03))
        ..cubicTo(
          size.width * 0.64,
          size.height * 0.12 + inset,
          size.width * 0.93,
          size.height * 0.18 + inset,
          size.width * 0.97,
          size.height * 0.37 + inset,
        )
        ..cubicTo(
          size.width * 0.98,
          size.height * 0.57,
          size.width * 0.63,
          size.height * 0.79 - inset,
          size.width * 0.57 + inset,
          size.height * 0.67,
        );
      canvas.drawPath(contour, contourPaint);
    }

    final route = Path()
      ..moveTo(size.width * 0.15, size.height * 0.67)
      ..quadraticBezierTo(
        size.width * 0.44,
        size.height * 0.43,
        size.width * 0.78,
        size.height * 0.34,
      )
      ..quadraticBezierTo(
        size.width * 0.81,
        size.height * 0.58,
        size.width * 0.82,
        size.height * 0.78,
      );
    canvas.drawPath(
      route,
      Paint()
        ..color = const Color(0xFF5DC6B9).withValues(alpha: 0.24)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    final routeMetrics = route.computeMetrics().toList();
    if (routeMetrics.isNotEmpty) {
      final metric = routeMetrics.first;
      final position = metric.getTangentForOffset(metric.length * 0.62);
      if (position != null) {
        canvas.drawCircle(
          position.position,
          4,
          Paint()..color = const Color(0xFF70E1CF).withValues(alpha: 0.8),
        );
        canvas.drawCircle(
          position.position,
          10,
          Paint()..color = const Color(0xFF70E1CF).withValues(alpha: 0.12),
        );
      }
    }

    final starPaint = Paint()
      ..color = const Color(0xFFB8E5DC).withValues(alpha: 0.38);
    for (var index = 0; index < 14; index++) {
      final x = size.width * ((index * 37 % 97) / 100);
      final y = size.height * ((index * 53 % 89) / 100);
      canvas.drawCircle(Offset(x, y), 1.4, starPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _MadagascarNightPainter oldDelegate) => false;
}

class MadagascarImageCarousel extends StatefulWidget {
  const MadagascarImageCarousel({super.key});

  @override
  State<MadagascarImageCarousel> createState() =>
      _MadagascarImageCarouselState();
}

class _MadagascarImageCarouselState extends State<MadagascarImageCarousel> {
  static const _images = [
    'assets/images/763722905_1359308686406382_2249357161193145817_n.png',
    'assets/images/572379794_18048508757688843_1829595979592370993_n.jpg',
    'assets/images/572124400_18048508739688843_8722530472265246754_n.jpg',
    'assets/images/571932153_18048508811688843_9169971961514451329_n.jpg',
    'assets/images/555522699_10229646987025361_6256287484913649596_n.jpg',
  ];

  Timer? _timer;
  int _index = 0;
  bool? _reducedMotion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (_reducedMotion == reducedMotion) return;
    _reducedMotion = reducedMotion;
    _timer?.cancel();
    if (!reducedMotion) {
      _timer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (mounted) setState(() => _index = (_index + 1) % _images.length);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = _reducedMotion ?? false;
    return AnimatedSwitcher(
      duration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 1200),
      switchInCurve: Curves.easeInOut,
      switchOutCurve: Curves.easeInOut,
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: Image.asset(
        _images[_index],
        key: ValueKey(_images[_index]),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}
