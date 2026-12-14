import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/haptics_service.dart';
import '../models/word.dart';
import '../providers/settings_provider.dart';
import '../providers/study_queue_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/daily_complete_celebration.dart';
import '../widgets/flashcard_widget.dart';
import '../widgets/rating_bar.dart';
import '../widgets/spelling_input.dart';
import '../widgets/vertical_word_feed.dart';
import '../widgets/word_detail_sheet.dart';

class StudyScreen extends ConsumerStatefulWidget {
  final VoidCallback? onOpenStats;

  const StudyScreen({
    super.key,
    this.onOpenStats,
  });

  @override
  ConsumerState<StudyScreen> createState() => _StudyScreenState();
}

class _StudyScreenState extends ConsumerState<StudyScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 切后台/锁屏自动暂停单卡反应计时器，回到前台再恢复，防止异常长耗时污染统计
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final notifier = ref.read(studyQueueProvider.notifier);
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        notifier.pauseCardTimer();
        break;
      case AppLifecycleState.resumed:
        notifier.resumeCardTimer();
        break;
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final queueState = ref.watch(studyQueueProvider);
    final notifier = ref.read(studyQueueProvider.notifier);
    final p = context.palette;

    ref.listen<StudyQueueState>(studyQueueProvider, (previous, next) {
      if (previous != null &&
          !previous.isLoading &&
          previous.queueIds.isNotEmpty &&
          next.queueIds.isEmpty) {
        HapticsService.instance.medium();
      }
    });

    return SafeArea(
      child: Column(
        children: [
          _buildTopHeader(context, queueState, notifier),
          if (queueState.isPracticeMode)
            _buildPracticeBanner(context, queueState, notifier)
          else if (!queueState.isLoading &&
              queueState.queueIds.isNotEmpty &&
              queueState.deferredReviewCount > 0)
            _buildDeferredReviewBanner(context, queueState),
          if (!queueState.isLoading && queueState.totalSessionTarget > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: queueState.progress,
                  minHeight: 3.5,
                  backgroundColor: p.progressTrack,
                  valueColor: AlwaysStoppedAnimation<Color>(p.accent),
                ),
              ),
            ),
          Expanded(
            child: _buildBody(context, ref, queueState, notifier),
          ),
          if (!queueState.isLoading &&
              queueState.currentWord != null &&
              queueState.studyMode != StudyMode.verticalFeed)
            _buildBottomActionZone(context, ref, queueState, notifier),
        ],
      ),
    );
  }

  Future<void> _handleUndo(
    BuildContext context,
    StudyQueueNotifier notifier,
  ) async {
    HapticsService.instance.selection();
    final ok = await notifier.undoLastAction();
    if (ok && context.mounted) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已回退上一步评分/斩词'),
          duration: Duration(milliseconds: 1200),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// 极简轻盈顶部栏：左侧进度标题 + 右侧微缩模式切换与单个高频斩词按钮
  Widget _buildTopHeader(
    BuildContext context,
    StudyQueueState queueState,
    StudyQueueNotifier notifier,
  ) {
    final theme = Theme.of(context);
    final p = context.palette;
    final remaining = queueState.queueIds.length;
    final done = queueState.completedCount;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '今日学习',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  queueState.isLoading
                      ? '正在准备词库...'
                      : '已学 $done  ·  剩余 $remaining',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: p.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _CompactModeSwitch(
            currentMode: queueState.studyMode,
            onChanged: (mode) {
              HapticsService.instance.selection();
              notifier.setStudyMode(mode);
            },
          ),
          const SizedBox(width: 8),
          // 唯一保留的高频功能图标：斩词
          Tooltip(
            message: '斩词（标记为已掌握）',
            child: Material(
              color: p.chipBg,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: queueState.currentWord != null
                    ? () async {
                        final wordSpelling = queueState.currentWord!.spelling;
                        HapticsService.instance.medium();
                        await notifier.masterCurrentWord();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).clearSnackBars();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('已斩词 "$wordSpelling"'),
                              duration: const Duration(seconds: 2),
                              behavior: SnackBarBehavior.floating,
                              action: SnackBarAction(
                                label: '撤销',
                                onPressed: notifier.undoLastAction,
                              ),
                            ),
                          );
                        }
                      }
                    : null,
                child: SizedBox(
                  width: 34,
                  height: 32,
                  child: Icon(
                    Icons.bolt_rounded,
                    size: 18,
                    color: queueState.currentWord == null
                        ? theme.disabledColor
                        : p.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    StudyQueueState queueState,
    StudyQueueNotifier notifier,
  ) {
    if (queueState.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final word = queueState.currentWord;
    if (word == null) {
      return _buildFinishedView(context, queueState, notifier);
    }

    if (queueState.studyMode == StudyMode.spelling) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Column(
          children: [
            Expanded(
              child: SpellingInput(
                word: word,
                isSubmitted: queueState.isAnswerVisible,
                onSpeak: notifier.speakCurrentWord,
                onSubmitted: (_) {
                  notifier.showAnswer();
                  notifier.speakCurrentWord();
                },
              ),
            ),
            if (queueState.canUndo)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 4, top: 4),
                  child: TextButton.icon(
                    onPressed: () => _handleUndo(context, notifier),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.undo_rounded, size: 15),
                    label: const Text('撤销上一步', style: TextStyle(fontSize: 12)),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    if (queueState.studyMode == StudyMode.verticalFeed) {
      final upcomingWords = queueState.queueIds
          .map((id) => queueState.wordsCache[id])
          .whereType<Word>()
          .toList(growable: false);
      return VerticalWordFeed(
        currentWord: word,
        currentCard: queueState.currentCard,
        nextWord: queueState.nextWord,
        upcomingWords: upcomingWords,
        canUndo: queueState.canUndo,
        onSpeak: notifier.speakCurrentWord,
        onOpenDetail: () => showWordDetailSheet(
          context,
          word: word,
          card: queueState.currentCard,
          desiredRetention: ref.read(settingsProvider).desiredRetention,
          onSpeak: notifier.speakCurrentWord,
        ),
        onUndo: () => _handleUndo(context, notifier),
        onAutoRate: notifier.rateCurrentCard,
      );
    }

    // 收紧主卡片上下高度并增加外部边距，营造悬浮实体卡片层次感
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 460),
          child: FlashcardWidget(
            word: word,
            cardEpoch: queueState.cardEpoch,
            nextWord: queueState.nextWord,
            isFlipped: queueState.isAnswerVisible,
            canUndo: queueState.canUndo,
            onFlip: notifier.toggleFlip,
            onSpeak: notifier.speakCurrentWord,
            onUndo: () => _handleUndo(context, notifier),
            onOpenDetail: () => showWordDetailSheet(
              context,
              word: word,
              card: queueState.currentCard,
              desiredRetention: ref.read(settingsProvider).desiredRetention,
              onSpeak: notifier.speakCurrentWord,
            ),
            onSwipeRate: notifier.rateCurrentCard,
          ),
        ),
      ),
    );
  }

  Widget _buildBottomActionZone(
    BuildContext context,
    WidgetRef ref,
    StudyQueueState queueState,
    StudyQueueNotifier notifier,
  ) {
    final settings = ref.watch(settingsProvider);
    if (queueState.studyMode == StudyMode.spelling &&
        !queueState.isAnswerVisible) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 22),
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton.icon(
            onPressed: () {
              HapticsService.instance.selection();
              notifier.showAnswer();
              notifier.speakCurrentWord();
            },
            icon: const Icon(Icons.visibility_outlined, size: 18),
            label: const Text(
              '想不起来，查看答案',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
            ),
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
        ),
      );
    }

    return RatingBar(
      isAnswerVisible: queueState.isAnswerVisible,
      intervalPreviews: queueState.intervalPreviewsFor(
        algorithm: settings.schedulerAlgorithm,
        desiredRetention: settings.desiredRetention,
      ),
      onShowAnswer: notifier.showAnswer,
      onRate: notifier.rateCurrentCard,
    );
  }

  Widget _buildPracticeBanner(
    BuildContext context,
    StudyQueueState queueState,
    StudyQueueNotifier notifier,
  ) {
    final p = context.palette;
    final fg = p.ratingHard;
    final bg = fg.withValues(alpha: p.ratingBgAlpha);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(Icons.auto_awesome_outlined, size: 14, color: fg),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${queueState.practiceLabel ?? '巩固模式'} · 不覆盖记忆间隔',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () {
                HapticsService.instance.selection();
                notifier.exitPracticeMode();
              },
              child: Text(
                '退出',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 防雪崩温和提示胶囊：无数字压迫感地告知用户已精选最易忘 Top N，其余顺延
  Widget _buildDeferredReviewBanner(
    BuildContext context,
    StudyQueueState queueState,
  ) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: p.posTagBg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(Icons.shield_outlined, size: 14, color: p.posTagFg),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '已精选最易忘的 ${queueState.selectedReviewCount} 词，其余 ${queueState.deferredReviewCount} 词将自动顺延',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: p.posTagFg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPracticePickerSheet(
    BuildContext context,
    StudyQueueNotifier notifier,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '自由巩固复习',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                '巩固模式仅作为额外记忆强化，默认不覆盖、不污染原有 SM-2 / FSRS 调度间隔。',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 12),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: const Icon(Icons.today_rounded),
                title: const Text(
                  '复习今天刚学过的词',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('趁热打铁，快速过一遍今日已学单词'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () async {
                  Navigator.pop(ctx);
                  HapticsService.instance.selection();
                  final count = await notifier.startPracticeTodayReviewed();
                  if (count == 0 && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('当前词库今天还没有已学记录，可先加练一组新词'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                },
              ),
              const SizedBox(height: 6),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: const Icon(Icons.upcoming_rounded),
                title: const Text(
                  '提前复习未来 3 天内到期的词',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('提前熟悉即将遗忘的复习词，减轻明后天压力'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () async {
                  Navigator.pop(ctx);
                  HapticsService.instance.selection();
                  final count = await notifier.startPracticeUpcoming3Days();
                  if (count == 0 && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('未来 3 天内暂无待复习词条'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFinishedView(
    BuildContext context,
    StudyQueueState queueState,
    StudyQueueNotifier notifier,
  ) {
    return DailyCompleteCelebration(
      todayCompletedCount: queueState.completedCount,
      deferredReviewCount: queueState.deferredReviewCount,
      canUndo: queueState.canUndo,
      onAddExtraWords: () async {
        HapticsService.instance.selection();
        final added = await notifier.addExtraNewWords(10);
        if (added == 0 && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('当前词库暂无更多未学新词，可切换词库或导入新词表！'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      },
      onOpenPractice: () => _showPracticePickerSheet(context, notifier),
      onOpenStats: widget.onOpenStats,
      onUndo: queueState.canUndo ? () => _handleUndo(context, notifier) : null,
    );
  }
}

/// 轻盈无边框微缩模式切换胶囊（消除原生 SegmentedButton 粗边框模板感）
class _CompactModeSwitch extends StatelessWidget {
  final StudyMode currentMode;
  final ValueChanged<StudyMode> onChanged;

  const _CompactModeSwitch({
    required this.currentMode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      height: 32,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: p.chipBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSegment(
            context: context,
            label: '卡片',
            selected: currentMode == StudyMode.flashcard,
            isDark: isDark,
            onTap: () => onChanged(StudyMode.flashcard),
          ),
          _buildSegment(
            context: context,
            label: '刷词流',
            selected: currentMode == StudyMode.verticalFeed,
            isDark: isDark,
            onTap: () => onChanged(StudyMode.verticalFeed),
          ),
          _buildSegment(
            context: context,
            label: '拼写',
            selected: currentMode == StudyMode.spelling,
            isDark: isDark,
            onTap: () => onChanged(StudyMode.spelling),
          ),
        ],
      ),
    );
  }

  Widget _buildSegment({
    required BuildContext context,
    required String label,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final p = context.palette;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? p.cardSurface : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: selected && !isDark
              ? [
                  BoxShadow(
                    color: p.cardShadow,
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.accent : p.textSecondary,
          ),
        ),
      ),
    );
  }
}
