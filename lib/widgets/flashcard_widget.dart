import 'dart:math' as math;
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../core/example_highlighter.dart';
import '../core/haptics_service.dart';
import '../models/word.dart';
import '../providers/theme_provider.dart';

class FlashcardWidget extends StatefulWidget {
  final Word word;
  final int cardEpoch;
  final Word? nextWord;
  final bool isFlipped;
  final bool canUndo;
  final VoidCallback onFlip;
  final VoidCallback onSpeak;
  final VoidCallback? onUndo;
  final VoidCallback? onOpenDetail;
  final ValueChanged<int> onSwipeRate; // 左滑 = 1 (忘记), 右滑 = 3 (认识)

  const FlashcardWidget({
    super.key,
    required this.word,
    this.cardEpoch = 0,
    this.nextWord,
    required this.isFlipped,
    this.canUndo = false,
    required this.onFlip,
    required this.onSpeak,
    this.onUndo,
    this.onOpenDetail,
    required this.onSwipeRate,
  });

  @override
  State<FlashcardWidget> createState() => _FlashcardWidgetState();
}

class _FlashcardWidgetState extends State<FlashcardWidget>
    with TickerProviderStateMixin {
  static const Duration _swipeOutDuration = Duration(milliseconds: 380);
  static const Duration _flipDuration = Duration(milliseconds: 420);
  static const double _maxTiltRadians = 10.0 * math.pi / 180.0; // 最大 ±10°
  static const double _flingVelocityThreshold = 580.0;

  // 零 setState 局部驱动拖动位移、旋转与底层卡片联动
  final ValueNotifier<Offset> _dragOffset = ValueNotifier<Offset>(Offset.zero);

  late final AnimationController _swipeOutController;
  late final AnimationController _snapBackController;
  late final AnimationController _flipController;
  late final Animation<double> _flipCurve;

  Animation<Offset>? _swipeOutAnim;
  Offset _snapStartOffset = Offset.zero;
  bool _isAnimatingOut = false;
  bool _isDraggingHorizontally = false;
  int? _pendingSwipeRating;
  double _lastCardWidth = 360.0;

  @override
  void initState() {
    super.initState();
    _swipeOutController = AnimationController(
      vsync: this,
      duration: _swipeOutDuration,
    )
      ..addListener(_handleSwipeOutTick)
      ..addStatusListener(_handleSwipeOutStatus);

    _snapBackController = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        final t = _snapBackController.value;
        _dragOffset.value = Offset(
          _snapStartOffset.dx * t,
          _snapStartOffset.dy * t,
        );
      });

    _flipController = AnimationController(
      vsync: this,
      duration: _flipDuration,
      value: widget.isFlipped ? 1.0 : 0.0,
    );
    _flipCurve = CurvedAnimation(
      parent: _flipController,
      curve: Curves.easeInOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
  }

  @override
  void dispose() {
    _swipeOutController.removeListener(_handleSwipeOutTick);
    _swipeOutController.removeStatusListener(_handleSwipeOutStatus);
    _swipeOutController.dispose();
    _snapBackController.dispose();
    _flipController.dispose();
    _dragOffset.dispose();
    super.dispose();
  }

  void _handleSwipeOutTick() {
    final anim = _swipeOutAnim;
    if (anim != null && _isAnimatingOut) {
      _dragOffset.value = anim.value;
    }
  }

  /// 核心切词时序：在飞出动画 completed 的同一帧内同步推进数据、重置翻转值与位移，
  /// 严禁先 reset 再等下一帧改数据，彻底杜绝「短暂闪现上一个单词 / 鬼影」。
  void _handleSwipeOutStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (!mounted || !_isAnimatingOut) return;

    final rating = _pendingSwipeRating;
    _pendingSwipeRating = null;
    if (rating == null) {
      _isAnimatingOut = false;
      return;
    }

    // 1. 先同步推进父级队列状态（StudyQueueNotifier 乐观同步更新，零 await）
    widget.onSwipeRate(rating);
    // 2. 同帧直接归零控制器与偏移，严禁播放翻转归位动画
    _swipeOutAnim = null;
    _swipeOutController.value = 0.0;
    _snapBackController.stop();
    _flipController.stop();
    _flipController.value = 0.0;
    _dragOffset.value = Offset.zero;
    _isDraggingHorizontally = false;
    _isAnimatingOut = false;
  }

  @override
  void didUpdateWidget(covariant FlashcardWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool wordChanged = oldWidget.word.id != widget.word.id ||
        oldWidget.cardEpoch != widget.cardEpoch;
    if (wordChanged) {
      // 切换为新词时同帧静默归位，绝不播放翻转归位动画
      _pendingSwipeRating = null;
      _swipeOutAnim = null;
      _swipeOutController.stop();
      _swipeOutController.value = 0.0;
      _snapBackController.stop();
      _flipController.stop();
      _flipController.value = widget.isFlipped ? 1.0 : 0.0;
      _dragOffset.value = Offset.zero;
      _isDraggingHorizontally = false;
      _isAnimatingOut = false;
    } else if (oldWidget.isFlipped != widget.isFlipped && !_isAnimatingOut) {
      // 同一张卡片翻转：由独立 420ms 3D 控制器驱动
      _snapBackController.stop();
      if (_dragOffset.value != Offset.zero) {
        _dragOffset.value = Offset.zero;
      }
      if (widget.isFlipped) {
        _flipController.forward();
      } else {
        _flipController.reverse();
      }
    }
  }

  void _handleCardTap() {
    // 正在飞出或正在水平拖动时，锁定点击翻转手势
    if (_isAnimatingOut || _isDraggingHorizontally) return;
    HapticsService.instance.flipCard();
    widget.onFlip();
  }

  void _handleHorizontalDragStart(DragStartDetails details) {
    if (_isAnimatingOut) return;
    _isDraggingHorizontally = true;
    if (_snapBackController.isAnimating) {
      _snapBackController.stop();
    }
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    if (_isAnimatingOut) return;
    _isDraggingHorizontally = true;
    final prev = _dragOffset.value;
    final nextDx = (prev.dx + details.delta.dx)
        .clamp(-_lastCardWidth * 1.15, _lastCardWidth * 1.15);
    final nextDy = (prev.dy + details.delta.dy * 0.16).clamp(-36.0, 36.0);
    // 仅更新 ValueNotifier，完全不触发整页 setState
    _dragOffset.value = Offset(nextDx, nextDy);
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (_isAnimatingOut) return;
    _isDraggingHorizontally = false;

    final current = _dragOffset.value;
    final vx = details.velocity.pixelsPerSecond.dx;
    final distanceThreshold = math.min(110.0, _lastCardWidth * 0.28);

    final bool flingRight = vx >= _flingVelocityThreshold && current.dx >= 18;
    final bool flingLeft = vx <= -_flingVelocityThreshold && current.dx <= -18;
    final bool passRight = current.dx >= distanceThreshold;
    final bool passLeft = current.dx <= -distanceThreshold;

    if (passLeft || flingLeft) {
      _triggerSwipeOut(direction: -1, rating: 1);
    } else if (passRight || flingRight) {
      _triggerSwipeOut(direction: 1, rating: 3);
    } else {
      _triggerSpringSnapBack(velocityPxPerSec: vx);
    }
  }

  void _handleHorizontalDragCancel() {
    if (_isAnimatingOut) return;
    _isDraggingHorizontally = false;
    if (_dragOffset.value != Offset.zero) {
      _triggerSpringSnapBack(velocityPxPerSec: 0);
    }
  }

  void _triggerSwipeOut({
    required int direction,
    required int rating,
  }) {
    if (_isAnimatingOut) return;
    _isAnimatingOut = true;
    _isDraggingHorizontally = false;
    _pendingSwipeRating = rating;
    _snapBackController.stop();
    HapticsService.instance.rate(rating);

    final start = _dragOffset.value;
    final targetDx = direction * (_lastCardWidth + 140.0);
    final targetDy = start.dy + 24.0;

    _swipeOutAnim = Tween<Offset>(
      begin: start,
      end: Offset(targetDx, targetDy),
    ).animate(
      CurvedAnimation(
        parent: _swipeOutController,
        curve: Curves.easeOutCubic,
      ),
    );

    _swipeOutController.forward(from: 0.0);
  }

  void _triggerSpringSnapBack({required double velocityPxPerSec}) {
    _snapStartOffset = _dragOffset.value;
    if (_snapStartOffset.distance < 0.5) {
      _dragOffset.value = Offset.zero;
      return;
    }

    // 阻尼适中的物理弹簧（ζ ≈ 0.74，回弹顺滑有质感且无明显反复震荡）
    const spring = SpringDescription(
      mass: 1.0,
      stiffness: 320.0,
      damping: 26.5,
    );
    final normalizedVelocity = _snapStartOffset.dx.abs() > 1.0
        ? (velocityPxPerSec / _snapStartOffset.dx).clamp(-6.0, 6.0)
        : 0.0;
    final simulation = SpringSimulation(spring, 1.0, 0.0, normalizedVelocity);
    _snapBackController.animateWith(simulation);
  }

  @override
  Widget build(BuildContext context) {
    final activeKeyId = '${widget.word.id}_${widget.cardEpoch}';
    final frontFace = _buildFrontSide(
      context,
      key: ValueKey('front_$activeKeyId'),
    );
    final backFace = _buildBackSide(
      context,
      key: ValueKey('back_$activeKeyId'),
    );

    // 内层：独立 3D Y 轴翻转动画（420ms easeInOutCubic + 0.0012 透视 + 1.0->0.96->1.0 物理微缩放）
    final Widget topCardContent = RepaintBoundary(
      key: ValueKey('active_card_$activeKeyId'),
      child: AnimatedBuilder(
        animation: _flipCurve,
        builder: (context, _) {
          final t = _flipCurve.value;
          final angle = t * math.pi;
          final bool showBack = t >= 0.5;
          // 旋转至 90° 时微缩至 0.96，避免 3D 透视边角突兀或裁切
          final flipScale = 1.0 - 0.04 * math.sin(angle);

          final matrix = Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(angle)
            ..scaleByDouble(flipScale, flipScale, 1.0, 1.0);

          final Widget face = showBack
              ? Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.rotationY(math.pi),
                  child: backFace,
                )
              : frontFace;

          return Transform(
            alignment: Alignment.center,
            transform: matrix,
            child: face,
          );
        },
      ),
    );

    // 底层预览卡片：始终只渲染正面，且绑定唯一 ValueKey
    final Widget? underlayCard = widget.nextWord != null
        ? RepaintBoundary(
            key: ValueKey(
              'underlay_card_${widget.nextWord!.id}_${widget.cardEpoch + 1}',
            ),
            child: IgnorePointer(
              child: _buildFrontSide(
                context,
                key: ValueKey(
                  'underlay_front_${widget.nextWord!.id}_${widget.cardEpoch + 1}',
                ),
                wordOverride: widget.nextWord,
                isUnderlay: true,
              ),
            ),
          )
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth.isFinite && constraints.maxWidth > 0) {
          _lastCardWidth = constraints.maxWidth;
        }
        final cardWidth = _lastCardWidth;

        // 外层：负责左右滑动位移、轻微倾角、手势锁与底层卡片缩放联动
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _handleCardTap,
          onHorizontalDragStart: _handleHorizontalDragStart,
          onHorizontalDragUpdate: _handleHorizontalDragUpdate,
          onHorizontalDragEnd: _handleHorizontalDragEnd,
          onHorizontalDragCancel: _handleHorizontalDragCancel,
          child: ValueListenableBuilder<Offset>(
            valueListenable: _dragOffset,
            child: topCardContent,
            builder: (context, offset, cachedTopCard) {
              final dx = offset.dx;
              final absDx = dx.abs();
              // 底层卡片推进进度：从 0 到 1 平滑接管主位
              final revealProgress =
                  (absDx / (cardWidth * 0.72)).clamp(0.0, 1.0);
              final underlayScale = 0.94 + 0.06 * revealProgress;
              final underlayOpacity = 0.65 + 0.35 * revealProgress;

              // 顶层卡片动态倾斜（最大 ±10°）与微弱边缘透明度渐变
              final tiltAngle =
                  (dx / cardWidth).clamp(-1.0, 1.0) * _maxTiltRadians;
              final topOpacity = (1.0 -
                      ((absDx / (cardWidth * 1.18)).clamp(0.0, 1.0) * 0.35))
                  .clamp(0.0, 1.0);

              final badgeProgress = (dx / 105.0).clamp(-1.0, 1.0);

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  if (underlayCard != null &&
                      (absDx > 0.5 || _isAnimatingOut))
                    Positioned.fill(
                      child: Transform.scale(
                        scale: underlayScale,
                        alignment: Alignment.center,
                        child: Opacity(
                          opacity: underlayOpacity,
                          child: underlayCard,
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..translateByDouble(offset.dx, offset.dy, 0.0, 1.0)
                        ..rotateZ(tiltAngle),
                      child: Opacity(
                        opacity: topOpacity,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(child: cachedTopCard!),
                            if (badgeProgress.abs() > 0.14)
                              Positioned(
                                top: 18,
                                left: badgeProgress > 0 ? 20 : null,
                                right: badgeProgress < 0 ? 20 : null,
                                child: Opacity(
                                  opacity:
                                      badgeProgress.abs().clamp(0.0, 1.0),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: badgeProgress > 0
                                          ? context.palette.ratingGood
                                          : context.palette.ratingAgain,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          badgeProgress > 0
                                              ? Icons.check_circle_rounded
                                              : Icons.refresh_rounded,
                                          color: Colors.white,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          badgeProgress > 0
                                              ? '右滑 · 认识'
                                              : '左滑 · 忘记',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildCardShell(
    BuildContext context, {
    required Key key,
    required Widget child,
  }) {
    final p = context.palette;
    return Container(
      key: key,
      width: double.infinity,
      height: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
      decoration: BoxDecoration(
        color: p.cardSurface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          width: 1.0,
          color: p.cardBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: p.cardShadow,
            blurRadius: 24,
            spreadRadius: 0,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildLowKeySourceTags(BuildContext context, List<String> tags) {
    final p = context.palette;

    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: tags
          .take(3)
          .map(
            (tag) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: p.chipBg,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                tag,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: p.chipFg,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildPosBadge(BuildContext context, String pos) {
    final p = context.palette;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: p.posTagBg,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        pos,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: p.posTagFg,
        ),
      ),
    );
  }

  Widget _buildCardFooter(
    BuildContext context, {
    String? hintText,
    IconData? hintIcon,
    bool showUndo = true,
  }) {
    final p = context.palette;
    final bool hasUndo = showUndo && widget.canUndo && widget.onUndo != null;
    final bool hasHint = hintText != null && hintText.isNotEmpty;

    if (!hasUndo && !hasHint) {
      return const SizedBox(height: 4);
    }

    final Widget? undoChip = hasUndo
        ? Material(
            color: p.chipBg,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: widget.onUndo,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4.5,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.undo_rounded,
                      size: 13.5,
                      color: p.accent,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      '撤销',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        : null;

    final Widget? hintWidget = hasHint
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hintIcon != null) ...[
                Icon(hintIcon, size: 14, color: p.textMuted),
                const SizedBox(width: 5),
              ],
              Text(
                hintText,
                style: TextStyle(
                  fontSize: 11.5,
                  color: p.textMuted,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          )
        : null;

    return SizedBox(
      height: 28,
      child: Row(
        mainAxisAlignment: hasUndo && hasHint
            ? MainAxisAlignment.spaceBetween
            : (hasUndo ? MainAxisAlignment.start : MainAxisAlignment.center),
        children: [
          ?undoChip,
          ?hintWidget,
        ],
      ),
    );
  }

  Widget _buildFrontSide(
    BuildContext context, {
    required Key key,
    Word? wordOverride,
    bool isUnderlay = false,
  }) {
    final p = context.palette;
    final word = wordOverride ?? widget.word;

    return _buildCardShell(
      context,
      key: key,
      child: Column(
        children: [
          // 顶部仅放置降级后的淡米灰词库标签，留出清爽留白
          Align(
            alignment: Alignment.centerLeft,
            child: _buildLowKeySourceTags(context, word.tags),
          ),
          const Spacer(),
          // 第一视觉焦点：38sp w700 英文单词（超长单词自适应单行平滑缩放，绝不生硬断行或溢出）
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.center,
                child: Text(
                  word.spelling,
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    height: 1.15,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          // 紧凑视觉分组：靛蓝词性标签 + 淡米灰音标与发音胶囊
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildPosBadge(context, word.partOfSpeech),
              Material(
                color: p.chipBg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: widget.onSpeak,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 5.5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          word.phonetic,
                          style: TextStyle(
                            fontSize: 14,
                            color: p.textSecondary,
                            fontFamily: 'sans-serif',
                          ),
                        ),
                        const SizedBox(width: 7),
                        Icon(
                          Icons.volume_up_rounded,
                          size: 17,
                          color: p.accent,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          _buildCardFooter(
            context,
            hintText: '轻触卡片查看释义',
            hintIcon: Icons.touch_app_outlined,
            showUndo: !isUnderlay,
          ),
        ],
      ),
    );
  }

  Widget _buildBackSide(BuildContext context, {required Key key}) {
    final p = context.palette;
    final word = widget.word;

    return _buildCardShell(
      context,
      key: key,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            word.spelling,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                    Row(
                      children: [
                        _buildPosBadge(context, word.partOfSpeech),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            word.phonetic,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    ],
                  ),
                ),
              ),
              if (widget.onOpenDetail != null) ...[
                Tooltip(
                  message: '多维单词详情',
                  child: Material(
                    color: p.chipBg,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: widget.onOpenDetail,
                      child: Padding(
                        padding: const EdgeInsets.all(9),
                        child: Icon(
                          Icons.menu_book_rounded,
                          size: 19,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Material(
                color: p.posTagBg,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: widget.onSpeak,
                  child: Padding(
                    padding: const EdgeInsets.all(9),
                    child: Icon(
                      Icons.volume_up_rounded,
                      size: 20,
                      color: p.posTagFg,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Divider(
              height: 1,
              color: p.cardBorder,
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, bodyConstraints) {
                final bool hasExamples = word.examples.isNotEmpty;
                final content = Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 降低中文释义字重与字号，拉开与英文主词的主次层级
                    Text(
                      word.meaning,
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w500,
                        height: 1.5,
                        color: p.textPrimary,
                      ),
                    ),
                    if (word.etymology != null &&
                        word.etymology!.trim().isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: p.cardSecondarySurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.cardBorder),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.lightbulb_outline_rounded,
                              size: 16,
                              color: p.ratingHard,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                word.etymology!,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: p.textSecondary,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (hasExamples) ...[
                      const SizedBox(height: 16),
                      Text(
                        '双语例句',
                        style: TextStyle(
                          fontSize: 12,
                          color: p.textSecondary,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final ex in word.examples)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: p.cardSecondarySurface,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                RichText(
                                  text: buildHighlightedExampleSpan(
                                    sentence: ex.en,
                                    targetWord: word.spelling,
                                    baseStyle: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w400,
                                      height: 1.48,
                                      color: p.textSecondary,
                                    ),
                                    highlightStyle: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      height: 1.48,
                                      color: p.accent,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  ex.zh,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: p.textSecondary,
                                    height: 1.45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ],
                );

                // 无例句时做垂直居中偏上排布，平衡纵向重心，避免头重脚轻
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: hasExamples ? 0 : bodyConstraints.maxHeight,
                    ),
                    child: hasExamples
                        ? content
                        : Align(
                            alignment: const Alignment(-1.0, -0.18),
                            child: content,
                          ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          // 背面已有底部 4 档评分按钮，隐藏滑动提示语，仅在左下角保留极简撤销胶囊
          _buildCardFooter(
            context,
            hintText: null,
          ),
        ],
      ),
    );
  }
}
