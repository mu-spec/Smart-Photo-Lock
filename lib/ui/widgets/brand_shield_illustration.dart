import 'package:flutter/material.dart';

import '../../design_system/design_system.dart';

/// Small, scalable shield-and-lock brand mark drawn as a clean vector.
///
/// This deliberately uses matte fills and simple geometry; it has no raster
/// dependency, external asset, glow, or animation.
class BrandShieldIllustration extends StatelessWidget {
  const BrandShieldIllustration({
    super.key,
    this.size = 68,
    this.semanticLabel = 'Smart App Lock shield and lock',
  });

  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final DsPalette palette = context.dsColors;
    final Widget mark = SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _BrandShieldPainter(palette),
      ),
    );
    return semanticLabel == null
        ? ExcludeSemantics(child: mark)
        : Semantics(label: semanticLabel, image: true, child: mark);
  }
}

class _BrandShieldPainter extends CustomPainter {
  const _BrandShieldPainter(this.palette);

  final DsPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final double unit = size.shortestSide;
    final Offset center = Offset(size.width / 2, size.height / 2);

    canvas.drawCircle(
      center,
      unit * 0.49,
      Paint()..color = palette.onPrimary.withValues(alpha: 0.13),
    );
    canvas.drawCircle(
      center,
      unit * 0.39,
      Paint()..color = palette.onPrimary.withValues(alpha: 0.09),
    );

    final Path shield = _shieldPath(size, 0.13, 0.12, 0.87, 0.90);
    canvas.drawPath(
      shield,
      Paint()..color = palette.onPrimary,
    );
    canvas.drawPath(
      shield,
      Paint()
        ..color = palette.onPrimary.withValues(alpha: 0.82)
        ..style = PaintingStyle.stroke
        ..strokeWidth = unit * 0.018,
    );

    final Path inset = _shieldPath(size, 0.21, 0.21, 0.79, 0.80);
    canvas.drawPath(
      inset,
      Paint()..color = palette.mint,
    );

    final double lockWidth = unit * 0.31;
    final double lockHeight = unit * 0.25;
    final double lockLeft = center.dx - lockWidth / 2;
    final double bodyTop = center.dy - lockHeight * 0.02;
    final Rect body = Rect.fromLTWH(
      lockLeft,
      bodyTop,
      lockWidth,
      lockHeight,
    );
    final double shackleWidth = lockWidth * 0.58;
    final Rect shackle = Rect.fromLTWH(
      center.dx - shackleWidth / 2,
      bodyTop - unit * 0.20,
      shackleWidth,
      unit * 0.30,
    );
    final Paint lockPaint = Paint()
      ..color = palette.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = unit * 0.055
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(shackle, 3.14, 3.14, false, lockPaint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(body, Radius.circular(unit * 0.045)),
      Paint()..color = palette.primary,
    );

    canvas.drawCircle(
      Offset(center.dx, body.center.dy - unit * 0.015),
      unit * 0.035,
      Paint()..color = palette.onPrimary,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(center.dx, body.center.dy + unit * 0.045),
          width: unit * 0.035,
          height: unit * 0.075,
        ),
        Radius.circular(unit * 0.018),
      ),
      Paint()..color = palette.onPrimary,
    );
  }

  Path _shieldPath(Size size, double left, double top, double right, double bottom) {
    final double w = size.width;
    final double h = size.height;
    final double mid = w / 2;
    return Path()
      ..moveTo(mid, h * top)
      ..cubicTo(w * 0.70, h * (top + 0.05), w * 0.80, h * (top + 0.08),
          w * right, h * (top + 0.10))
      ..lineTo(w * (right - 0.02), h * 0.57)
      ..cubicTo(w * (right - 0.04), h * 0.73, mid + w * 0.02,
          h * (bottom - 0.02), mid, h * bottom)
      ..cubicTo(mid - w * 0.02, h * (bottom - 0.02), w * left + w * 0.04,
          h * 0.73, w * left + w * 0.02, h * 0.57)
      ..lineTo(w * left, h * (top + 0.10))
      ..cubicTo(w * (left + 0.20), h * (top + 0.08), w * 0.30,
          h * (top + 0.05), mid, h * top)
      ..close();
  }

  @override
  bool shouldRepaint(_BrandShieldPainter oldDelegate) =>
      oldDelegate.palette.brightness != palette.brightness ||
      oldDelegate.palette.primary != palette.primary ||
      oldDelegate.palette.onPrimary != palette.onPrimary;
}
