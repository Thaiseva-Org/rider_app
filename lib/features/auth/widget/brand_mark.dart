import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// Logo tile + wordmark used on splash, login and blocked screens.
class BrandMark extends StatelessWidget {
  final double size;
  final bool light;
  const BrandMark({super.key, this.size = 64, this.light = true});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(size * 0.08),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(size * 0.3),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(size * 0.24),
            child: Image.asset(
              'assets/images/thaiseva_logo.jpg',
              fit: BoxFit.cover,
            ),
          ),
        ),
        SizedBox(height: size * 0.28),
        RichText(
          text: TextSpan(
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: light ? Colors.white : AppColors.ink,
              fontSize: size * 0.36,
              letterSpacing: -0.5,
            ),
            children: const [
              TextSpan(text: 'Thaiseva '),
              TextSpan(
                text: 'Rider',
                style: TextStyle(color: AppColors.orange500),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Decorative road-line pattern behind hero headers.
class RoadPattern extends StatelessWidget {
  const RoadPattern({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(painter: _RoadPainter(), size: Size.infinite),
  );
}

class _RoadPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..strokeWidth = 26
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(-40, size.height * 0.85)
      ..cubicTo(
        size.width * 0.3,
        size.height * 0.55,
        size.width * 0.55,
        size.height * 1.05,
        size.width + 40,
        size.height * 0.35,
      );
    canvas.drawPath(path, paint);
    final dash = Paint()
      ..color = AppColors.orange500.withValues(alpha: 0.22)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    for (final metric in path.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 34) {
        canvas.drawPath(metric.extractPath(d, d + 14), dash);
      }
    }
    final glow = Paint()..color = AppColors.orange500.withValues(alpha: 0.12);
    canvas.drawCircle(Offset(size.width * 0.92, size.height * 0.08), 90, glow);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
