import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/fsrs.dart';
import '../data/database_helper.dart';
import '../providers/settings_provider.dart';
import '../providers/study_queue_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/heatmap_chart.dart';
import '../widgets/retrievability_chart.dart';

class StatsScreen extends ConsumerStatefulWidget {
  final bool isActive;

  const StatsScreen({
    super.key,
    this.isActive = false,
  });

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  StatsOverview? _stats;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _loadStats();
    }
  }

  @override
  void didUpdateWidget(covariant StatsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      _loadStats();
    }
  }

  Future<void> _loadStats() async {
    final rolloverHour = ref.read(settingsProvider).dayRolloverHour;
    final overview = await DatabaseHelper.instance.getStatsOverview(
      rolloverHour: rolloverHour,
    );
    if (mounted) {
      setState(() {
        _stats = overview;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // 仅在统计页激活可见时监听学习队列变动自动刷新，避免刷词时后台多余查询
    ref.listen<StudyQueueState>(studyQueueProvider, (prev, next) {
      if (widget.isActive &&
          (prev?.completedCount != next.completedCount ||
              prev?.undoStack.length != next.undoStack.length)) {
        _loadStats();
      }
    });

    final theme = Theme.of(context);
    final stats = _stats;

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _loadStats,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            Text(
              '数据统计',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '实时追踪你的记忆曲线与学习轨迹',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            if (_loading || stats == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 64),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              _buildTopOverviewCards(context, stats),
              const SizedBox(height: 16),
              _buildVocabularyBreakdownCard(context, stats),
              const SizedBox(height: 16),
              _buildHeatmapCard(context, stats),
              const SizedBox(height: 16),
              _buildRetrievabilityCurveCard(context, stats),
              const SizedBox(height: 16),
              _buildForecastBarChartCard(context, stats),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTopOverviewCards(BuildContext context, StatsOverview stats) {
    final p = context.palette;
    final retentionPct =
        '${(stats.todayRetentionRate * 100).toStringAsFixed(0)}%';
    return Row(
      children: [
        Expanded(
          child: _MetricCard(
            title: '今日已学',
            value: '${stats.todayUniqueWords}',
            subtitle: '共复习 ${stats.todayReviewedCount} 次',
            icon: Icons.check_circle_outline_rounded,
            accentColor: p.accent,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MetricCard(
            title: '今日正确率',
            value: retentionPct,
            subtitle: '回忆留存率',
            icon: Icons.psychology_alt_rounded,
            accentColor: p.ratingGood,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MetricCard(
            title: '连续打卡',
            value: '${stats.streakDays}天',
            subtitle: '坚持不中断',
            icon: Icons.local_fire_department_rounded,
            accentColor: p.ratingAgain,
          ),
        ),
      ],
    );
  }

  Widget _buildVocabularyBreakdownCard(
    BuildContext context,
    StatsOverview stats,
  ) {
    final theme = Theme.of(context);
    final p = context.palette;
    final unlearned = math.max(
      0,
      stats.totalWords - stats.masteredWords - stats.learningAndReviewWords,
    );
    final total = math.max(1, stats.totalWords);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '词库掌握概览',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '总计 ${stats.totalWords} 词',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: p.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: 12,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final totalW = constraints.maxWidth;
                    const double minVisible = 6.0;
                    double masteredW = stats.masteredWords > 0
                        ? math.max(
                            minVisible,
                            totalW * (stats.masteredWords / total),
                          )
                        : 0.0;
                    double learningW = stats.learningAndReviewWords > 0
                        ? math.max(
                            minVisible,
                            totalW * (stats.learningAndReviewWords / total),
                          )
                        : 0.0;
                    final used = masteredW + learningW;
                    if (used > totalW && used > 0) {
                      final scale = totalW / used;
                      masteredW *= scale;
                      learningW *= scale;
                    }
                    final remainW = math.max(0.0, totalW - masteredW - learningW);

                    return Row(
                      children: [
                        if (masteredW > 0)
                          SizedBox(
                            width: masteredW,
                            child: ColoredBox(color: p.ratingGood),
                          ),
                        if (learningW > 0)
                          SizedBox(
                            width: learningW,
                            child: ColoredBox(color: p.accent),
                          ),
                        if (remainW > 0 || stats.totalWords == 0)
                          Expanded(
                            child: ColoredBox(color: p.progressTrack),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _LegendDot(
                  color: p.ratingGood,
                  label:
                      '已掌握 ${stats.masteredWords} (${(stats.masteredWords * 100 / total).toStringAsFixed(0)}%)',
                ),
                _LegendDot(
                  color: p.accent,
                  label: '学习/复习 ${stats.learningAndReviewWords}',
                ),
                _LegendDot(
                  color: p.progressTrack,
                  label: '未学 $unlearned',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeatmapCard(BuildContext context, StatsOverview stats) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '近 90 天学习热力图',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '轻触方格可查看具体日期复习次数',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            HeatmapChart(dailyCounts: stats.heatmap90Days),
          ],
        ),
      ),
    );
  }

  Widget _buildRetrievabilityCurveCard(
    BuildContext context,
    StatsOverview stats,
  ) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final retentionPct = (settings.desiredRetention * 100).round();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'FSRS 记忆可提取性曲线',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '目标保留 $retentionPct%',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '当前平均记忆稳定性 S = ${stats.averageStability.toStringAsFixed(1)} 天（虚线为最佳复习触发阈值）',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            RetrievabilityChart(
              stability: stats.averageStability,
              desiredRetention: settings.desiredRetention,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildForecastBarChartCard(BuildContext context, StatsOverview stats) {
    final theme = Theme.of(context);
    final algo = ref.watch(settingsProvider).schedulerAlgorithm;
    final counts = stats.next7DaysForecast;
    final maxCount = counts.fold<int>(1, (prev, el) => math.max(prev, el));
    final now = DateTime.now();

    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '未来 7 天待复习量预测',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              algo == SchedulerAlgorithm.fsrs
                  ? '根据 FSRS 智能算法预估每日到期复习词数'
                  : '根据 SM-2 调度间隔预估每日到期复习词数',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 150,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (int i = 0; i < counts.length; i++)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final value = counts[i];
                          final ratio = (value / maxCount).clamp(0.0, 1.0);
                          final barHeight = value == 0 ? 4.0 : 12.0 + ratio * 84.0;
                          final day = now.add(Duration(days: i));
                          final label = i == 0
                              ? '今天'
                              : i == 1
                                  ? '明天'
                                  : '周${weekdays[day.weekday - 1]}';

                          return Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                '$value',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                  color: value > 0
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.outline,
                                ),
                              ),
                              const SizedBox(height: 6),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                width: 22,
                                height: barHeight,
                                decoration: BoxDecoration(
                                  color: i == 0
                                      ? theme.colorScheme.primary
                                      : value > 0
                                          ? theme.colorScheme.primary
                                              .withValues(alpha: 0.65)
                                          : theme.colorScheme
                                              .surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                label,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accentColor;

  const _MetricCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 22, color: accentColor),
            const SizedBox(height: 10),
            Text(
              value,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              title,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 10,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({
    required this.color,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
      ],
    );
  }
}
