import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/audio_service.dart';
import '../core/notification_service.dart';
import '../data/database_helper.dart';
import '../providers/study_queue_provider.dart';
import '../providers/theme_provider.dart';
import 'home_screen.dart';

/// 「一笔勾勒 + 卡片展开」高质感开屏动画页（总时长 1150ms）
/// 启动时与 SQLite 初始化及今日队列预加载并行执行，完成后纯淡入无缝衔接主界面。
class SplashScreen extends ConsumerStatefulWidget {
  final Future<void> Function(WidgetRef ref)? onPreloadOverride;

  const SplashScreen({
    super.key,
    this.onPreloadOverride,
  });

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const Duration _totalDuration = Duration(milliseconds: 1150);
  static const Duration _routeFadeDuration = Duration(milliseconds: 260);

  late final AnimationController _controller;

  // 阶段一：0ms – 320ms 卡片错开展开
  late final Animation<double> _cardEntrance;
  // 阶段二：260ms – 710ms 一笔勾勒对勾
  late final Animation<double> _checkDraw;
  // 710ms 勾勒完成微亮与呼吸感反馈（690ms – 840ms）
  late final Animation<double> _sparkPulse;
  // 标题淡入（440ms – 740ms）
  late final Animation<double> _titleFade;
  // 阶段三：760ms – 1150ms 整体顺势放大并淡出
  late final Animation<double> _exitProgress;

  final Completer<void> _animCompleter = Completer<void>();
  late final Future<void> _preloadFuture;
  bool _hasTriggeredSparkHaptic = false;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _totalDuration,
    );

    _cardEntrance = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 320 / 1150, curve: Curves.easeOutCubic),
    );
    _checkDraw = CurvedAnimation(
      parent: _controller,
      curve: const Interval(260 / 1150, 710 / 1150, curve: Curves.easeInOutCubic),
    );
    _sparkPulse = CurvedAnimation(
      parent: _controller,
      curve: const Interval(690 / 1150, 840 / 1150, curve: Curves.easeOutCubic),
    );
    _titleFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(440 / 1150, 740 / 1150, curve: Curves.easeOutCubic),
    );
    _exitProgress = CurvedAnimation(
      parent: _controller,
      curve: const Interval(760 / 1150, 1.0, curve: Curves.easeInOutCubic),
    );

    _controller.addListener(_onAnimationTick);
    _controller.addStatusListener(_onAnimationStatus);

    // 后台并行执行数据库初始化、音频/通知初始化与今日队列预加载
    _preloadFuture = _runBackgroundPreload();

    // 等待「动画完成（或用户点击跳过）」与「初始化完成」两者皆就绪后无缝进入首页
    Future.wait<void>([_animCompleter.future, _preloadFuture]).then((_) {
      _navigateToHome();
    });

    _controller.forward();
  }

  Future<void> _runBackgroundPreload() async {
    try {
      if (widget.onPreloadOverride != null) {
        await widget.onPreloadOverride!(ref);
        return;
      }
      await DatabaseHelper.instance.ensureSeedData();
      await Future.wait<void>([
        ref.read(studyQueueProvider.notifier).loadOrRestoreTodayQueue(),
        NotificationService.instance.init().catchError((_) {}),
        AudioService.instance.init().catchError((_) {}),
      ]);
    } catch (_) {
      // 确保异常不会阻塞进入主界面
    }
  }

  void _onAnimationTick() {
    if (!_hasTriggeredSparkHaptic && _controller.value >= 710 / 1150) {
      _hasTriggeredSparkHaptic = true;
      HapticFeedback.lightImpact();
    }
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_animCompleter.isCompleted) {
      _animCompleter.complete();
    }
  }

  void _handleSkipTap() {
    if (_hasNavigated) return;
    if (!_animCompleter.isCompleted) {
      _animCompleter.complete();
    }
  }

  void _navigateToHome() {
    if (!mounted || _hasNavigated) return;
    _hasNavigated = true;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: _routeFadeDuration,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => const HomeScreen(),
        transitionsBuilder: (_, animation, _, child) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: child,
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_onAnimationTick);
    _controller.removeStatusListener(_onAnimationStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    // 背景、卡片面与对勾主色调统一从 AppPalette 读取，与刷词页零色差衔接
    final Color bgColor = p.scaffoldBg;
    final Color frontCardColor = p.cardSurface;
    final Color backCardColor = p.cardSecondarySurface;
    final Color cardBorderColor = p.cardBorder;
    final Color accentColor = p.accent;
    final Color titleColor = p.textPrimary;
    final Color watermarkColor = p.textSecondary;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _handleSkipTap,
      child: Scaffold(
        backgroundColor: bgColor,
        body: SafeArea(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final entrance = _cardEntrance.value;
                final checkT = _checkDraw.value;
                final sparkT = _sparkPulse.value;
                final titleT = _titleFade.value;
                final exitT = _exitProgress.value;

                // 阶段一：0.9 -> 1.0；阶段二完成呼吸：1.0 -> 1.03 -> 1.0；阶段三：1.0 -> 1.18
                final double baseScale = 0.90 + 0.10 * entrance;
                final double breathBoost =
                    0.03 * math.sin(sparkT * math.pi);
                final double exitScale = 1.0 + 0.18 * exitT;
                final double groupScale =
                    (baseScale + breathBoost) * exitScale;

                // 整体透明度：阶段一淡入，阶段三柔和淡出
                final double groupOpacity =
                    (entrance * (1.0 - exitT)).clamp(0.0, 1.0);

                // 后层卡片向右上微移并顺时针轻旋 7°
                final double backOffsetX = 14.0 * entrance;
                final double backOffsetY = -8.0 * entrance;
                final double backAngle = (7.0 * math.pi / 180.0) * entrance;

                // 勾勒完成瞬间微光强度（0 -> 1 -> 0 脉冲）
                final double shimmerIntensity = math.sin(sparkT * math.pi);

                // 底部落款透明度随整体同步淡入淡出，峰值保持 0.45
                final double watermarkOpacity =
                    (0.45 * entrance * (1.0 - exitT)).clamp(0.0, 0.45);

                return Stack(
                  children: [
                    Center(
                      child: Opacity(
                        opacity: groupOpacity,
                        child: Transform.scale(
                          scale: groupScale,
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 136,
                                height: 146,
                                child: Stack(
                                  alignment: Alignment.center,
                                  clipBehavior: Clip.none,
                                  children: [
                                    // 后层错开词卡
                                    Transform.translate(
                                      offset: Offset(backOffsetX, backOffsetY),
                                      child: Transform.rotate(
                                        angle: backAngle,
                                        child: Container(
                                          width: 96,
                                          height: 124,
                                          decoration: BoxDecoration(
                                            color: backCardColor,
                                            borderRadius:
                                                BorderRadius.circular(18),
                                            border: Border.all(
                                              color: cardBorderColor,
                                              width: 1,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: p.cardShadow,
                                                blurRadius: 18,
                                                offset: const Offset(0, 8),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    // 前层端正主词卡 + 一笔勾勒对勾 + 完成微亮光晕
                                    Container(
                                      width: 96,
                                      height: 124,
                                      decoration: BoxDecoration(
                                        color: frontCardColor,
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                          color: Color.lerp(
                                                cardBorderColor,
                                                accentColor.withValues(
                                                    alpha: 0.42),
                                                shimmerIntensity,
                                              ) ??
                                              cardBorderColor,
                                          width: 1.1,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: p.cardShadow,
                                            blurRadius: 24,
                                            offset: const Offset(0, 10),
                                          ),
                                          if (shimmerIntensity > 0.01)
                                            BoxShadow(
                                              color: accentColor.withValues(
                                                alpha:
                                                    0.20 * shimmerIntensity,
                                              ),
                                              blurRadius: 22,
                                              spreadRadius: 1,
                                            ),
                                        ],
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(17),
                                        child: Stack(
                                          children: [
                                            // 勾勒完成瞬间极克制的柔和微光层
                                            if (shimmerIntensity > 0.01)
                                              Positioned.fill(
                                                child: DecoratedBox(
                                                  decoration: BoxDecoration(
                                                    gradient: RadialGradient(
                                                      center: Alignment.center,
                                                      radius: 0.85,
                                                      colors: [
                                                        accentColor.withValues(
                                                          alpha: 0.14 *
                                                              shimmerIntensity,
                                                        ),
                                                        accentColor.withValues(
                                                          alpha: 0.0,
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            // 一笔勾勒圆润对勾
                                            Positioned.fill(
                                              child: CustomPaint(
                                                painter: _SplashCheckPainter(
                                                  progress: checkT,
                                                  color: accentColor,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 22),
                              // 应用标题「单词会」淡入
                              Opacity(
                                opacity: titleT.clamp(0.0, 1.0),
                                child: Transform.translate(
                                  offset: Offset(0, 6 * (1.0 - titleT)),
                                  child: Text(
                                    '单词会',
                                    style: TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 3.2,
                                      color: titleColor,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // 底部极简落款水印（SafeArea 避让全面屏手势横条）
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 24),
                        child: Opacity(
                          opacity: watermarkOpacity,
                          child: Text(
                            'Crafted by Niekuang',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.8,
                              color: watermarkColor,
                            ),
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
    );
  }
}

/// 使用 Path.computeMetrics() + PathMetric.extractPath() 一笔勾勒圆润对勾
class _SplashCheckPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _SplashCheckPainter({
    required this.progress,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.001) return;

    final double w = size.width;
    final double h = size.height;

    final Path fullPath = Path()
      ..moveTo(w * 0.28, h * 0.51)
      ..lineTo(w * 0.44, h * 0.66)
      ..lineTo(w * 0.73, h * 0.36);

    final Path drawPath = Path();
    for (final metric in fullPath.computeMetrics()) {
      final double extractLength = metric.length * progress.clamp(0.0, 1.0);
      if (extractLength > 0) {
        drawPath.addPath(
          metric.extractPath(0.0, extractLength),
          Offset.zero,
        );
      }
    }

    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    canvas.drawPath(drawPath, paint);
  }

  @override
  bool shouldRepaint(covariant _SplashCheckPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}
