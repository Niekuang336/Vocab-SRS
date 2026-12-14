import 'dart:async';
import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/haptics_service.dart';
import '../core/study_day.dart';
import '../data/database_helper.dart';
import '../providers/settings_provider.dart';
import '../providers/theme_provider.dart';

const String kPrefCelebratedDate = 'pref_daily_celebrated_date';

/// 清空每日任务后的振奋庆祝结算页（纯 Flutter CustomPainter + AnimationController，1400ms）
/// 严格遵循「纸墨书房 / 深夜台灯」配色体系，RepaintBoundary 局部重绘确保 120Hz 满帧。
class DailyCompleteCelebration extends ConsumerStatefulWidget {
  final int todayCompletedCount;
  final int deferredReviewCount;
  final bool canUndo;
  final VoidCallback onAddExtraWords;
  final VoidCallback onOpenPractice;
  final VoidCallback? onOpenStats;
  final VoidCallback? onUndo;

  const DailyCompleteCelebration({
    super.key,
    required this.todayCompletedCount,
    this.deferredReviewCount = 0,
    this.canUndo = false,
    required this.onAddExtraWords,
    required this.onOpenPractice,
    this.onOpenStats,
    this.onUndo,
  });

  @override
  ConsumerState<DailyCompleteCelebration> createState() =>
      _DailyCompleteCelebrationState();
}

class _DailyCompleteCelebrationState
    extends ConsumerState<DailyCompleteCelebration>
    with SingleTickerProviderStateMixin {
  static const Duration _celebrationDuration = Duration(milliseconds: 1400);

  late final AnimationController _controller;
  late final Animation<double> _badgeScale;
  late final Animation<double> _checkDraw;
  late final Animation<double> _ripple1;
  late final Animation<double> _ripple2;
  late final Animation<double> _confettiProgress;

  late List<_ConfettiParticle> _particles;
  StatsOverview? _stats;
  Timer? _hapticSecondTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _celebrationDuration,
    );

    // 第一层：0ms – 550ms 徽章弹性跃出 + 勾勒对勾 + 双道涟漪
    _badgeScale = Tween<double>(begin: 0.4, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 550 / 1400, curve: Curves.easeOutBack),
      ),
    );
    _checkDraw = CurvedAnimation(
      parent: _controller,
      curve: const Interval(120 / 1400, 520 / 1400, curve: Curves.easeInOutCubic),
    );
    _ripple1 = CurvedAnimation(
      parent: _controller,
      curve: const Interval(80 / 1400, 660 / 1400, curve: Curves.easeOutCubic),
    );
    _ripple2 = CurvedAnimation(
      parent: _controller,
      curve: const Interval(220 / 1400, 820 / 1400, curve: Curves.easeOutCubic),
    );

    // 第二层：150ms – 1350ms 莫兰迪纸屑礼花物理爆发
    _confettiProgress = CurvedAnimation(
      parent: _controller,
      curve: const Interval(150 / 1400, 1350 / 1400, curve: Curves.linear),
    );

    _particles = _generateParticles(seed: DateTime.now().millisecond);
    _loadStatsAndMaybeCelebrate();
  }

  Future<void> _loadStatsAndMaybeCelebrate() async {
    final prefs = ref.read(sharedPreferencesProvider);
    final rolloverHour = ref.read(settingsProvider).dayRolloverHour;
    final todayKey = formatLogicalStudyDateKey(
      DateTime.now(),
      rolloverHour: rolloverHour,
    );
    final alreadyCelebrated = prefs.getString(kPrefCelebratedDate) == todayKey;

    if (!alreadyCelebrated && widget.todayCompletedCount > 0) {
      await prefs.setString(kPrefCelebratedDate, todayKey);
      _playCelebration(triggerHaptic: true);
    } else {
      // 当天已庆祝过：静态呈现完成徽章，点击徽章可手动重播小彩蛋
      _controller.value = 1.0;
    }

    try {
      final overview = await DatabaseHelper.instance.getStatsOverview(
        rolloverHour: rolloverHour,
      );
      if (mounted) {
        setState(() {
          _stats = overview;
        });
      }
    } catch (_) {}
  }

  void _playCelebration({required bool triggerHaptic}) {
    if (!mounted) return;
    _particles = _generateParticles(seed: DateTime.now().microsecondsSinceEpoch);
    _controller.forward(from: 0.0);

    if (triggerHaptic) {
      _hapticSecondTimer?.cancel();
      _hapticSecondTimer = HapticsService.instance.celebration();
    }
  }

  static List<_ConfettiParticle> _generateParticles({required int seed}) {
    final rng = math.Random(seed);
    const int count = 42;
    return List<_ConfettiParticle>.generate(count, (i) {
      // 围绕 360° 均匀分布叠加随机扰动，呈现自然礼花爆发感
      final baseAngle = (i / count) * math.pi * 2;
      final angle = baseAngle + (rng.nextDouble() - 0.5) * 0.45;
      final speed = 105.0 + rng.nextDouble() * 135.0;
      return _ConfettiParticle(
        vx: math.cos(angle) * speed,
        vy: math.sin(angle) * speed - 48.0, // 略微向上抛射
        colorIndex: i % 4,
        shape: _ConfettiShape.values[i % _ConfettiShape.values.length],
        size: 4.0 + rng.nextDouble() * 4.5,
        rotationSpeed: (rng.nextDouble() - 0.5) * 9.0,
        flipSpeed: 3.0 + rng.nextDouble() * 5.0,
        initialAngle: rng.nextDouble() * math.pi * 2,
      );
    });
  }

  @override
  void dispose() {
    _hapticSecondTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context);

    final int clearedCount = math.max(
      widget.todayCompletedCount,
      _stats?.todayUniqueWords ?? 0,
    );
    final int streakDays = math.max(1, _stats?.streakDays ?? 1);
    final int retentionPct =
        ((_stats?.todayRetentionRate ?? 1.0) * 100).round().clamp(0, 100);

    final confettiColors = [
      p.accent,
      p.ratingHard,
      p.ratingGood,
      p.ratingAgain,
    ];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // 第一层 + 第二层：核心徽章、双道涟漪与 42 片莫兰迪纸屑礼花
            GestureDetector(
              onTap: () => _playCelebration(triggerHaptic: true),
              child: Tooltip(
                message: '点击重播庆祝动画',
                child: SizedBox(
                  width: 240,
                  height: 150,
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _controller,
                      builder: (context, _) {
                        return Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.none,
                          children: [
                            // 柔光涟漪 + 物理纸屑礼花层
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _CelebrationPainter(
                                  ripple1: _ripple1.value,
                                  ripple2: _ripple2.value,
                                  confettiT: _confettiProgress.value,
                                  particles: _particles,
                                  rippleColor: p.accent,
                                  confettiColors: confettiColors,
                                ),
                              ),
                            ),
                            // 中央圆角靛蓝徽章 + 路径一笔勾勒白色对勾
                            Transform.scale(
                              scale: _badgeScale.value,
                              child: Container(
                                width: 74,
                                height: 74,
                                decoration: BoxDecoration(
                                  color: p.accent,
                                  borderRadius: BorderRadius.circular(24),
                                  boxShadow: [
                                    BoxShadow(
                                      color: p.accent.withValues(alpha: 0.28),
                                      blurRadius: 20,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: CustomPaint(
                                  painter: _BadgeCheckPainter(
                                    progress: _checkDraw.value,
                                    color: p.onAccent,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            Text(
              '今日任务已清空',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: p.textPrimary,
                letterSpacing: 0.3,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.deferredReviewCount > 0
                  ? '其余 ${widget.deferredReviewCount} 个顺延复习词已安排在明日，今天安心休息'
                  : '每一张清零的卡片，都在把短期记忆沉淀为长期资产',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: p.textSecondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),

            // 第三层：数字滚动正反馈结算卡片
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: p.cardBorder),
                boxShadow: [
                  BoxShadow(
                    color: p.cardShadow,
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _AnimatedStatColumn(
                      label: '今日清零',
                      targetValue: clearedCount,
                      suffix: ' 词',
                      color: p.accent,
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 36,
                    color: p.cardBorder,
                  ),
                  Expanded(
                    child: _AnimatedStatColumn(
                      label: '连续打卡',
                      targetValue: streakDays,
                      suffix: ' 天',
                      color: p.ratingAgain,
                      leadingIcon: Icons.local_fire_department_rounded,
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 36,
                    color: p.cardBorder,
                  ),
                  Expanded(
                    child: _AnimatedStatColumn(
                      label: '回忆留存',
                      targetValue: retentionPct,
                      suffix: '%',
                      color: p.ratingGood,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // 继续冲刺与巩固入口
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: widget.onAddExtraWords,
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: p.onAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                icon: const Icon(Icons.add_circle_outline_rounded, size: 19),
                label: const Text(
                  '加练一组新词 (+10)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton.icon(
                onPressed: widget.onOpenPractice,
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                icon: const Icon(Icons.replay_rounded, size: 18),
                label: const Text(
                  '自由巩固复习',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                if (widget.onOpenStats != null)
                  TextButton.icon(
                    onPressed: widget.onOpenStats,
                    icon: const Icon(Icons.insights_rounded, size: 16),
                    label: const Text('查看统计与曲线'),
                  ),
                if (widget.canUndo && widget.onUndo != null)
                  TextButton.icon(
                    onPressed: widget.onUndo,
                    icon: const Icon(Icons.undo_rounded, size: 16),
                    label: const Text('撤销最后一词'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AnimatedStatColumn extends StatelessWidget {
  final String label;
  final int targetValue;
  final String suffix;
  final Color color;
  final IconData? leadingIcon;

  const _AnimatedStatColumn({
    required this.label,
    required this.targetValue,
    required this.suffix,
    required this.color,
    this.leadingIcon,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: targetValue.toDouble()),
          duration: const Duration(milliseconds: 780),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) {
            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leadingIcon != null) ...[
                  Icon(leadingIcon, size: 17, color: color),
                  const SizedBox(width: 2),
                ],
                Text(
                  '${value.round()}$suffix',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            color: p.textSecondary,
          ),
        ),
      ],
    );
  }
}

enum _ConfettiShape { dot, rect, arc }

class _ConfettiParticle {
  final double vx;
  final double vy;
  final int colorIndex;
  final _ConfettiShape shape;
  final double size;
  final double rotationSpeed;
  final double flipSpeed;
  final double initialAngle;

  const _ConfettiParticle({
    required this.vx,
    required this.vy,
    required this.colorIndex,
    required this.shape,
    required this.size,
    required this.rotationSpeed,
    required this.flipSpeed,
    required this.initialAngle,
  });
}

class _CelebrationPainter extends CustomPainter {
  final double ripple1;
  final double ripple2;
  final double confettiT;
  final List<_ConfettiParticle> particles;
  final Color rippleColor;
  final List<Color> confettiColors;

  const _CelebrationPainter({
    required this.ripple1,
    required this.ripple2,
    required this.confettiT,
    required this.particles,
    required this.rippleColor,
    required this.confettiColors,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    // 1. 柔和圆环涟漪
    void drawRipple(double progress, double maxRadius) {
      if (progress <= 0.001 || progress >= 0.999) return;
      final radius = 34.0 + (maxRadius - 34.0) * progress;
      final opacity = ((1.0 - progress) * 0.28).clamp(0.0, 0.28);
      final paint = Paint()
        ..color = rippleColor.withValues(alpha: opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 * (1.0 - progress * 0.5);
      canvas.drawCircle(center, radius, paint);
    }

    drawRipple(ripple1, 78.0);
    drawRipple(ripple2, 98.0);

    // 2. 莫兰迪纸屑礼花物理模拟（空气阻力减速 + 重力下坠 + 翻转旋转 + 末尾淡出）
    if (confettiT <= 0.001 || confettiT >= 0.999) return;

    final double tSec = confettiT * 1.2;
    const double drag = 1.75;
    const double gravity = 195.0;
    final double dragFactor = (1.0 - math.exp(-drag * tSec)) / drag;
    final double fadeAlpha = confettiT < 0.68
        ? 1.0
        : (1.0 - (confettiT - 0.68) / 0.32).clamp(0.0, 1.0);

    for (final pt in particles) {
      final dx = pt.vx * dragFactor;
      final dy = pt.vy * dragFactor + 0.5 * gravity * tSec * tSec;
      final pos = center + Offset(dx, dy);

      final color = confettiColors[pt.colorIndex % confettiColors.length]
          .withValues(alpha: fadeAlpha * 0.92);
      final paint = Paint()
        ..color = color
        ..isAntiAlias = true;

      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(pt.initialAngle + pt.rotationSpeed * tSec);
      // 模拟纸屑在空中翻面缩放
      final flipScaleY = 0.35 + 0.65 * math.cos(pt.flipSpeed * tSec).abs();
      canvas.scale(1.0, flipScaleY);

      switch (pt.shape) {
        case _ConfettiShape.dot:
          canvas.drawCircle(Offset.zero, pt.size * 0.48, paint);
          break;
        case _ConfettiShape.rect:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset.zero,
                width: pt.size * 1.25,
                height: pt.size * 0.62,
              ),
              const Radius.circular(1.5),
            ),
            paint,
          );
          break;
        case _ConfettiShape.arc:
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round;
          canvas.drawArc(
            Rect.fromCircle(center: Offset.zero, radius: pt.size * 0.6),
            0,
            math.pi * 0.85,
            false,
            paint,
          );
          break;
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _CelebrationPainter oldDelegate) {
    return oldDelegate.ripple1 != ripple1 ||
        oldDelegate.ripple2 != ripple2 ||
        oldDelegate.confettiT != confettiT ||
        oldDelegate.rippleColor != rippleColor;
  }
}

class _BadgeCheckPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _BadgeCheckPainter({
    required this.progress,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.001) return;
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.28, h * 0.51)
      ..lineTo(w * 0.44, h * 0.67)
      ..lineTo(w * 0.73, h * 0.35);

    final drawn = Path();
    for (final m in path.computeMetrics()) {
      final len = m.length * progress.clamp(0.0, 1.0);
      if (len > 0) {
        drawn.addPath(m.extractPath(0, len), Offset.zero);
      }
    }

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(drawn, paint);
  }

  @override
  bool shouldRepaint(covariant _BadgeCheckPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}
