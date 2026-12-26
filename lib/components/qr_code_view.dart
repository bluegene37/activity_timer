// Gene - Dec, 26, 2026: high-contrast CustomPainter widget for rendering pure-Dart QrMatrix codes
import 'package:flutter/material.dart';

import '../utils/qr_encoder.dart';

class QrCodeView extends StatelessWidget {
  const QrCodeView({
    super.key,
    required this.matrix,
    this.size = 216,
    this.quietZoneModules = 4,
  });

  final QrMatrix matrix;
  final double size;
  final int quietZoneModules;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Scannable QR code',
      image: true,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
        ),
        clipBehavior: Clip.antiAlias,
        child: CustomPaint(
          size: Size.square(size),
          painter: _QrPainter(
            matrix: matrix,
            quietZoneModules: quietZoneModules,
          ),
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter({required this.matrix, required this.quietZoneModules});

  final QrMatrix matrix;
  final int quietZoneModules;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final totalModules = matrix.size + quietZoneModules * 2;
    final moduleSize = size.shortestSide / totalModules;
    final offsetX = (size.width - moduleSize * totalModules) / 2;
    final offsetY = (size.height - moduleSize * totalModules) / 2;

    final fgPaint =
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.fill
          ..isAntiAlias = false;

    for (var row = 0; row < matrix.size; row++) {
      for (var col = 0; col < matrix.size; col++) {
        if (!matrix.isDark(row, col)) continue;
        final left = offsetX + (col + quietZoneModules) * moduleSize;
        final top = offsetY + (row + quietZoneModules) * moduleSize;
        // Slight subpixel overlap avoids hairline seams on fractional DPR screens.
        canvas.drawRect(
          Rect.fromLTWH(left, top, moduleSize + 0.15, moduleSize + 0.15),
          fgPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.matrix != matrix ||
      oldDelegate.quietZoneModules != quietZoneModules;
}
