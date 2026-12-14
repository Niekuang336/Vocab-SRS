import 'dart:async';
import 'package:material_ui/material_ui.dart';

import '../core/example_highlighter.dart';
import '../core/haptics_service.dart';
import '../models/user_card.dart';
import '../models/word.dart';
import '../providers/theme_provider.dart';

/// 根据单词卡片停留时长（毫秒）自动推断熟悉度评分（1~4）
/// <= 2.0s: 4 (简单/熟词)
/// <= 4.2s: 3 (认识/熟悉)
/// <= 7.5s: 2 (模糊/需巩固)
///  > 7.5s: 1 (陌生/本轮重记)
int computeDwellRating(int elapsedMs) {
  if (elapsedMs <= 2000) return 4;
  if (elapsedMs <= 4200) return 3;
  if (elapsedMs <= 7500) return 2;
  return 1;
}

class VerticalWordFeed extends StatefulWidget {
  final Word currentWord;
  final UserCard? currentCard;
  final Word? nextWord;
  final List<Word> upcomingWords;
  final bool canUndo;
  final VoidCallback onSpeak;
  final FutureOr<void> Function() onOpenDetail;
  final VoidCallback? onUndo;
  final Future<void> Function(int rating) onAutoRate;

  const VerticalWordFeed({
    super.key,
    required this.currentWord,
    this.currentCard,
    this.nextWord,
    this.upcomingWords = const [],
    this.canUndo = false,
    required this.onSpeak,
    required this.onOpenDetail,
    this.onUndo,
    required this.onAutoRate,
  });

  @override
  State<VerticalWordFeed> createState() => _VerticalWordFeedState();
}

class _VerticalWordFeedState extends State<VerticalWordFeed> {
  static const int _maxBarMs = 8500;

  late final PageController _pageController;
  final ValueNotifier<int> _elapsedMsNotifier = ValueNotifier<int>(0);
  Timer? _dwellTimer;

  // 真实流式历史列表：索引 0.._activePageIndex-1 为已滑过词条，
  // 索引 _activePageIndex.. 为当前待学队列，彻底消除 2 页复用与 jumpToPage(0)。
  final List<Word> _historyWords = [];
  int _activePageIndex = 0;

  bool _isScrolling = false;
  bool _pausedForDetail = false;
  bool _hideMeaning = false;
  bool _tempRevealMeaning = false;
  int? _lastSyncedWordId;

  List<Word> get _effectiveUpcoming {
    if (widget.upcomingWords.isNotEmpty) {
      return widget.upcomingWords;
    }
    return [
      widget.currentWord,
      if (widget.nextWord != null) widget.nextWord!,
    ];
  }

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
    _lastSyncedWordId = widget.currentWord.id;
    _startDwellTimer();
  }

  @override
  void didUpdateWidget(covariant VerticalWordFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newId = widget.currentWord.id;
    if (newId != _lastSyncedWordId) {
      // 若外部触发了撤销（currentWord 退回到了刚刚滑过的历史词），同步回退流式索引
      if (_historyWords.isNotEmpty && _historyWords.last.id == newId) {
        _historyWords.removeLast();
        _activePageIndex = _historyWords.length;
        _elapsedMsNotifier.value = 0;
        _tempRevealMeaning = false;
        if (_pageController.hasClients) {
          final targetPage = _activePageIndex;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _pageController.hasClients) {
              _pageController.animateToPage(
                targetPage,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
              );
            }
          });
        }
      }
      _lastSyncedWordId = newId;
    }
  }

  @override
  void dispose() {
    _dwellTimer?.cancel();
    _elapsedMsNotifier.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _startDwellTimer() {
    _dwellTimer?.cancel();
    _dwellTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      // 手指拖动/惯性滚动期间或打开详情页期间暂停计时，零影响外层 PageView
      if (!mounted || _isScrolling || _pausedForDetail) return;
      final current = _elapsedMsNotifier.value;
      if (current < _maxBarMs) {
        _elapsedMsNotifier.value = (current + 120).clamp(0, _maxBarMs);
      }
    });
  }

  Future<void> _handleOpenDetail() async {
    _pausedForDetail = true;
    try {
      await widget.onOpenDetail();
    } finally {
      if (mounted) {
        _pausedForDetail = false;
      }
    }
  }

  /// 自然递增翻页回调：不调用 jumpToPage(0)，不 await 数据库，
  /// 先让 UI 顺滑推进，再将评分与落盘交由后台串行队列异步执行。
  void _handlePageChanged(int newPage) {
    if (newPage <= _activePageIndex) {
      return;
    }

    final upcoming = _effectiveUpcoming;
    final int steps = newPage - _activePageIndex;
    final int elapsedAtLeave = _elapsedMsNotifier.value;

    // 1. 立即同步推进流式历史与当前页指针
    for (int i = 0; i < steps; i++) {
      if (i < upcoming.length) {
        _historyWords.add(upcoming[i]);
      }
    }
    _activePageIndex = _historyWords.length;
    _elapsedMsNotifier.value = 0;
    if (_tempRevealMeaning) {
      setState(() => _tempRevealMeaning = false);
    }

    // 预先同步记录预期的新队首 ID，防止 didUpdateWidget 误判为外部撤销
    if (steps < upcoming.length) {
      _lastSyncedWordId = upcoming[steps].id;
    }

    HapticsService.instance.selection();

    // 2. 后台异步串行提交评分（不阻塞 PageView 物理惯性）
    for (int i = 0; i < steps; i++) {
      final rating = i == 0 ? computeDwellRating(elapsedAtLeave) : 4;
      unawaited(widget.onAutoRate(rating));
    }
  }

  void _animateToNext() {
    if (!_pageController.hasClients) return;
    _pageController.animateToPage(
      _activePageIndex + 1,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final upcoming = _effectiveUpcoming;
    final int totalPages = _historyWords.length + upcoming.length + 1;

    return Column(
      children: [
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollStartNotification) {
                _isScrolling = true;
              } else if (notification is ScrollEndNotification) {
                _isScrolling = false;
              }
              return false;
            },
            child: PageView.builder(
              controller: _pageController,
              scrollDirection: Axis.vertical,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              itemCount: totalPages,
              onPageChanged: _handlePageChanged,
              itemBuilder: (context, index) {
                if (index < _historyWords.length) {
                  return _buildFeedCard(
                    context,
                    word: _historyWords[index],
                    pageIndex: index,
                    isCurrent: false,
                    isHistory: true,
                  );
                }
                final offset = index - _historyWords.length;
                if (offset < upcoming.length) {
                  return _buildFeedCard(
                    context,
                    word: upcoming[offset],
                    pageIndex: index,
                    isCurrent: index == _activePageIndex,
                    isHistory: false,
                  );
                }
                return _buildFinishTransitionCard(context);
              },
            ),
          ),
        ),
        _buildBottomControlBar(context),
      ],
    );
  }

  Widget _buildFeedCard(
    BuildContext context, {
    required Word word,
    required int pageIndex,
    required bool isCurrent,
    required bool isHistory,
  }) {
    final p = context.palette;
    final showMeaning = !_hideMeaning || _tempRevealMeaning || !isCurrent;

    return RepaintBoundary(
      key: ValueKey('feed_card_${word.id}_$pageIndex'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_hideMeaning && !_tempRevealMeaning && isCurrent) {
              HapticsService.instance.selection();
              setState(() => _tempRevealMeaning = true);
            }
          },
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 18),
            decoration: BoxDecoration(
              color: p.cardSurface,
              borderRadius: BorderRadius.circular(24),
              // 轻量细描边 + 低半径轻暖灰阴影，大幅降低 120Hz 滚动时的 GPU 合成负担
              border: Border.all(
                width: 1.0,
                color: p.cardBorder,
              ),
              boxShadow: [
                BoxShadow(
                  color: p.cardShadow,
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 顶部独立局部重绘的熟悉度指示条 + 隐藏释义开关
                Row(
                  children: [
                    Expanded(
                      child: _DwellFamiliarityIndicator(
                        elapsedMsNotifier: _elapsedMsNotifier,
                        maxBarMs: _maxBarMs,
                        isCurrent: isCurrent,
                        isHistory: isHistory,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Tooltip(
                      message: _hideMeaning ? '显示中文释义' : '隐藏中文释义（自测）',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          HapticsService.instance.selection();
                          setState(() {
                            _hideMeaning = !_hideMeaning;
                            _tempRevealMeaning = false;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: p.chipBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _hideMeaning
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                size: 14,
                                color: p.chipFg,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _hideMeaning ? '已遮挡' : '释义',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.chipFg,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                // 移除内部垂直 SingleChildScrollView，改用 Flexible + FittedBox 自适应布局，
                // 彻底消除与外层垂直 PageView 的手势竞技场冲突，做到一触即滑。
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // 核心英文单词
                          Flexible(
                            flex: 3,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                word.spelling,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 36,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          // 音标 + 分级标签
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: isCurrent ? widget.onSpeak : null,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.chipBg,
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        word.phonetic,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Icon(
                                        Icons.volume_up_rounded,
                                        size: 16,
                                        color: p.accent,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (word.cefr != null)
                                _buildTagPill(context, word.cefr!),
                              if (word.freq != null)
                                _buildTagPill(context, '#${word.freq}'),
                            ],
                          ),
                          const SizedBox(height: 18),
                          // 简洁释义区（支持遮挡轻触揭晓，弹性收敛防溢出）
                          Flexible(
                            flex: 5,
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              child: showMeaning
                                  ? Column(
                                      key: const ValueKey('meaning_shown'),
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            '${word.partOfSpeech}  ${word.meaning}',
                                            textAlign: TextAlign.center,
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w600,
                                              height: 1.45,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ),
                                        if (word.examples.isNotEmpty) ...[
                                          const SizedBox(height: 10),
                                          Flexible(
                                            child: RichText(
                                              textAlign: TextAlign.center,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              text: buildHighlightedExampleSpan(
                                                sentence: word.examples.first.en,
                                                targetWord: word.spelling,
                                                baseStyle: TextStyle(
                                                  fontSize: 13,
                                                  height: 1.45,
                                                  color: p.textSecondary,
                                                ),
                                                highlightStyle: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  height: 1.45,
                                                  color: p.accent,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    )
                                  : Container(
                                      key: const ValueKey('meaning_hidden'),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 18,
                                        vertical: 12,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.chipBg,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Text(
                                        '轻触卡片揭晓中文释义',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // 底部滑动提示
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.keyboard_arrow_up_rounded,
                        size: 16,
                        color: p.textMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '上滑切换下一个单词',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: p.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFinishTransitionCard(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.check_circle_outline_rounded,
            size: 42,
            color: p.accent,
          ),
          const SizedBox(height: 10),
          Text(
            '正在结算本轮最后一个词...',
            style: TextStyle(
              fontSize: 14,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomControlBar(BuildContext context) {
    final p = context.palette;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Row(
        children: [
          if (widget.canUndo && widget.onUndo != null) ...[
            OutlinedButton(
              onPressed: widget.onUndo,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(46, 46),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Icon(Icons.undo_rounded, size: 19),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            flex: 4,
            child: OutlinedButton.icon(
              onPressed: _handleOpenDetail,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              icon: const Icon(Icons.menu_book_rounded, size: 18),
              label: const Text(
                '单词详情',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 5,
            child: FilledButton.icon(
              onPressed: _animateToNext,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 46),
                backgroundColor: p.accent,
                foregroundColor: p.onAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              icon: const Icon(Icons.arrow_upward_rounded, size: 18),
              label: const Text(
                '下一个词',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTagPill(BuildContext context, String label) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: p.chipBg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: p.chipFg,
        ),
      ),
    );
  }
}

/// 独立抽离的顶部 4px 熟悉度指示条与状态文字：
/// 通过 ValueListenableBuilder 仅局部重绘自身，绝不触发外层 PageView 重建。
class _DwellFamiliarityIndicator extends StatelessWidget {
  final ValueNotifier<int> elapsedMsNotifier;
  final int maxBarMs;
  final bool isCurrent;
  final bool isHistory;

  const _DwellFamiliarityIndicator({
    required this.elapsedMsNotifier,
    required this.maxBarMs,
    required this.isCurrent,
    required this.isHistory,
  });

  static (Color, String) _metaFor(int elapsedMs, AppPalette p) {
    final rating = computeDwellRating(elapsedMs);
    return switch (rating) {
      4 => (p.ratingEasy, '熟词 · 上滑秒过'),
      3 => (p.ratingGood, '熟悉 · 上滑继续'),
      2 => (p.ratingHard, '模糊 · 稍后巩固'),
      _ => (p.ratingAgain, '陌生 · 本轮重记'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    if (!isCurrent) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: isHistory ? 1.0 : 0.08,
              minHeight: 4,
              backgroundColor: p.progressTrack,
              valueColor: AlwaysStoppedAnimation<Color>(p.textMuted),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            isHistory ? '已滑过' : '下一个词',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: p.textMuted,
            ),
          ),
        ],
      );
    }

    return RepaintBoundary(
      child: ValueListenableBuilder<int>(
        valueListenable: elapsedMsNotifier,
        builder: (context, elapsedMs, _) {
          final (barColor, statusText) = _metaFor(elapsedMs, p);
          final barProgress = (elapsedMs / maxBarMs).clamp(0.06, 1.0);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: barProgress,
                  minHeight: 4,
                  backgroundColor: p.progressTrack,
                  valueColor: AlwaysStoppedAnimation<Color>(barColor),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                statusText,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: barColor,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
