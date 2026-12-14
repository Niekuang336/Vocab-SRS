import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

import '../core/fsrs.dart';
import '../providers/theme_provider.dart';

/// 零第三方依赖自绘 FSRS 记忆可提取性（遗忘）曲线 R(t)
class RetrievabilityChart extends StatelessWidget {
  final double stability;
  final double desiredRetention;
  final int horizonDays;
  final double height;

  const RetrievabilityChart({
    super.key,
    required this.stability,
    this.desiredRetention = 0.90,
    this.horizonDays = 30,
    this.height = 156,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final safeS = math.max(0.2, stability);
    final nextDay = fsrsNextInterval(
      stability: safeS,
      desiredRetention: desiredRetention,
    );
    final effectiveHorizon = math.max(horizonDays, math.min(90, nextDay + 5));

    return SizedBox(
      width: double.infinity,
      height: height,
      child: CustomPaint(
        painter: _RetrievabilityPainter(
          stability: safeS,
          desiredRetention: desiredRetention,
          horizonDays: effectiveHorizon,
          nextReviewDay: nextDay,
          palette: p,
        ),
      ),
    );
  }
}

class _RetrievabilityPainter extends CustomPainter {
  final double stability;
  final double desiredRetention;
  final int horizonDays;
  final int nextReviewDay;
  final AppPalette palette;

  _RetrievabilityPainter({
    required this.stability,
    required this.desiredRetention,
    required this.horizonDays,
    required this.nextReviewDay,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double leftPad = 36;
    const double rightPad = 12;
    const double topPad = 28;
    const double bottomPad = 24;

    final chartW = math.max(10.0, size.width - leftPad - rightPad);
    final chartH = math.max(10.0, size.height - topPad - bottomPad);

    double xOf(double day) =>
        leftPad + (day / horizonDays).clamp(0.0, 1.0) * chartW;
    double yOf(double r) => topPad + (1.0 - r.clamp(0.0, 1.0)) * chartH;

    final gridColor = palette.cardBorder;
    final labelColor = palette.textSecondary;
    final curveColor = palette.accent;
    final thresholdColor = palette.ratingHard;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    // 1. 水平网格与 Y 轴百分比标注
    for (final pct in const [1.0, 0.75, 0.5, 0.25]) {
      final y = yOf(pct);
      canvas.drawLine(Offset(leftPad, y), Offset(leftPad + chartW, y), gridPaint);
      _drawText(
        canvas,
        '${(pct * 100).round()}%',
        Offset(0, y - 6),
        color: labelColor,
        fontSize: 10,
      );
    }

    // 2. 目标记忆保留率虚线
    final thresholdY = yOf(desiredRetention);
    final dashPaint = Paint()
      ..color = thresholdColor.withValues(alpha: 0.8)
      ..strokeWidth = 1.2;
    double dx = leftPad;
    while (dx < leftPad + chartW) {
      canvas.drawLine(
        Offset(dx, thresholdY),
        Offset(math.min(dx + 5, leftPad + chartW), thresholdY),
        dashPaint,
      );
      dx += 9;
    }

    // 3. FSRS 记忆保持率曲线与渐变填充
    final curvePath = Path();
    final fillPath = Path();
    const int steps = 48;
    for (int i = 0; i <= steps; i++) {
      final day = horizonDays * (i / steps);
      final r = fsrsRetrievability(elapsedDays: day, stability: stability);
      final pt = Offset(xOf(day), yOf(r));
      if (i == 0) {
        curvePath.moveTo(pt.dx, pt.dy);
        fillPath.moveTo(pt.dx, yOf(0));
        fillPath.lineTo(pt.dx, pt.dy);
      } else {
        curvePath.lineTo(pt.dx, pt.dy);
        fillPath.lineTo(pt.dx, pt.dy);
      }
    }
    fillPath.lineTo(xOf(horizonDays.toDouble()), yOf(0));
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          curveColor.withValues(alpha: 0.24),
          curveColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(leftPad, topPad, chartW, chartH));
    canvas.drawPath(fillPath, fillPaint);

    final curvePaint = Paint()
      ..color = curveColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(curvePath, curvePaint);

    // 4. 标注最佳复习交点
    if (nextReviewDay <= horizonDays) {
      final reviewX = xOf(nextReviewDay.toDouble());
      final reviewR = fsrsRetrievability(
        elapsedDays: nextReviewDay.toDouble(),
        stability: stability,
      );
      final reviewY = yOf(reviewR);

      canvas.drawCircle(
        Offset(reviewX, reviewY),
        5,
        Paint()..color = thresholdColor,
      );
      canvas.drawCircle(
        Offset(reviewX, reviewY),
        2.5,
        Paint()..color = palette.cardSurface,
      );

      // 4. 标注最佳复习交点：独立小胶囊气泡置于曲线上方留白区，绝不与曲线或 90% 虚线重叠
      final tipText = '建议第$nextReviewDay天复习';
      final tp = TextPainter(
        text: TextSpan(
          text: tipText,
          style: TextStyle(
            color: thresholdColor,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      const double padH = 8.0;
      const double padV = 3.0;
      final double pillW = tp.width + padH * 2;
      final double pillH = tp.height + padV * 2;
      final double pillLeft = (reviewX - pillW / 2)
          .clamp(leftPad, math.max(leftPad, size.width - rightPad - pillW));
      const double pillTop = 2.0;

      // 从气泡底边连一条极轻竖线到交点
      canvas.drawLine(
        Offset(reviewX, pillTop + pillH + 1),
        Offset(reviewX, math.max(pillTop + pillH + 1, reviewY - 6)),
        Paint()
          ..color = thresholdColor.withValues(alpha: 0.38)
          ..strokeWidth = 1.0,
      );

      final pillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(pillLeft, pillTop, pillW, pillH),
        const Radius.circular(8),
      );
      canvas.drawRRect(
        pillRect,
        Paint()..color = thresholdColor.withValues(alpha: 0.14),
      );
      canvas.drawRRect(
        pillRect,
        Paint()
          ..color = thresholdColor.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
      tp.paint(canvas, Offset(pillLeft + padH, pillTop + padV));
    }

    // 5. X 轴天数标注
    final ticks = [0, (horizonDays / 3).round(), (horizonDays * 2 / 3).round(), horizonDays];
    for (final day in ticks) {
      final x = xOf(day.toDouble());
      _drawText(
        canvas,
        '${day}d',
        Offset(math.min(size.width - 24, math.max(leftPad - 4, x - 8)),
            topPad + chartH + 6),
        color: labelColor,
        fontSize: 10,
      );
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset, {
    required Color color,
    required double fontSize,
    FontWeight fontWeight = FontWeight.w500,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _RetrievabilityPainter oldDelegate) {
    return oldDelegate.stability != stability ||
        oldDelegate.desiredRetention != desiredRetention ||
        oldDelegate.horizonDays != horizonDays ||
        oldDelegate.palette != palette;
  }
}
