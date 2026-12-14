import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_config.dart';
import '../core/fsrs.dart';
import '../core/haptics_service.dart';
import '../core/update_service.dart';
import '../providers/settings_provider.dart';
import '../providers/study_queue_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/update_dialog.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final p = context.palette;
    final themeMode = ref.watch(themeModeProvider);
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          Text(
            '偏好设置',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '纯本地离线存储，所有配置实时生效',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),

          // 1. 暗黑模式卡片
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.dark_mode_outlined,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '外观与护眼暗黑模式',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '深色模式采用低眩光午夜蓝灰底色，缓解睡前刷词眼部疲劳',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(Icons.brightness_auto_rounded, size: 16),
                          label: Text(
                            '自动',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                          ),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(Icons.light_mode_rounded, size: 16),
                          label: Text(
                            '浅色',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                          ),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(Icons.nights_stay_rounded, size: 16),
                          label: Text(
                            '深色',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                          ),
                        ),
                      ],
                      selected: {themeMode},
                      onSelectionChanged: (selected) {
                        HapticsService.instance.selection();
                        ref
                            .read(themeModeProvider.notifier)
                            .setThemeMode(selected.first);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 2. 记忆调度算法（FSRS / SM-2）
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.auto_graph_rounded,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '间隔重复调度算法',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'FSRS 基于稳定性 S 与难度 D 动态预测遗忘曲线，比传统 SM-2 更省复习量',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<SchedulerAlgorithm>(
                      segments: const [
                        ButtonSegment(
                          value: SchedulerAlgorithm.fsrs,
                          label: Text('FSRS 智能'),
                        ),
                        ButtonSegment(
                          value: SchedulerAlgorithm.sm2,
                          label: Text('经典 SM-2'),
                        ),
                      ],
                      selected: {settings.schedulerAlgorithm},
                      onSelectionChanged: (selected) {
                        HapticsService.instance.selection();
                        settingsNotifier.setSchedulerAlgorithm(selected.first);
                      },
                    ),
                  ),
                  if (settings.schedulerAlgorithm ==
                      SchedulerAlgorithm.fsrs) ...[
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          '目标记忆保留率',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '${(settings.desiredRetention * 100).round()}%',
                          style: TextStyle(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // 等宽三列平铺，彻底消除第三个按钮落单换行
                    Row(
                      children: [
                        for (int i = 0; i < 3; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Builder(
                            builder: (ctx) {
                              final preset = const [
                                (0.82, '省时 82%'),
                                (0.90, '标准 90%'),
                                (0.94, '强化 94%'),
                              ][i];
                              final selected =
                                  (settings.desiredRetention - preset.$1)
                                          .abs() <
                                      0.015;
                              return Expanded(
                                child: _EqualOptionButton(
                                  label: preset.$2,
                                  selected: selected,
                                  onTap: () {
                                    HapticsService.instance.selection();
                                    settingsNotifier
                                        .setDesiredRetention(preset.$1);
                                  },
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 3. 每日学习计划与音频设置
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.school_outlined,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '每日学习与发音',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '每日新词上限',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${settings.dailyNewLimit} 词 / 天',
                        style: TextStyle(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: settings.dailyNewLimit.toDouble(),
                    min: 5,
                    max: 100,
                    divisions: 19,
                    label: '${settings.dailyNewLimit}',
                    onChanged: (val) {
                      settingsNotifier.setDailyNewLimit(val.round());
                    },
                    onChangeEnd: (_) {
                      ref
                          .read(studyQueueProvider.notifier)
                          .loadOrRestoreTodayQueue(forceRebuild: true);
                    },
                  ),
                  const Divider(),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '每日复习上限（防雪崩）',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        settings.dailyReviewLimit == 0
                            ? '不限'
                            : '${settings.dailyReviewLimit} 词 / 天',
                        style: TextStyle(
                          color: p.accent,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '积压超出上限时，按紧迫度自动精选最易忘词条，其余温和顺延',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (int i = 0; i < 4; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Builder(
                          builder: (ctx) {
                            final opt = const [
                              (30, '30 词'),
                              (50, '50 词'),
                              (100, '100 词'),
                              (0, '不限'),
                            ][i];
                            return Expanded(
                              child: _EqualOptionButton(
                                label: opt.$2,
                                selected: settings.dailyReviewLimit == opt.$1,
                                onTap: () async {
                                  HapticsService.instance.selection();
                                  await settingsNotifier
                                      .setDailyReviewLimit(opt.$1);
                                  await ref
                                      .read(studyQueueProvider.notifier)
                                      .loadOrRestoreTodayQueue(
                                        forceRebuild: true,
                                      );
                                },
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Divider(),
                  const SizedBox(height: 8),
                  const Text(
                    '出词顺序',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '开启乱序后，新词随机抽取，复习词精选最易忘后随机打乱',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _EqualOptionButton(
                          label: '乱序优先（推荐）',
                          selected: settings.shuffleOrder,
                          onTap: () async {
                            if (settings.shuffleOrder) return;
                            HapticsService.instance.selection();
                            await settingsNotifier.setShuffleOrder(true);
                            await ref
                                .read(studyQueueProvider.notifier)
                                .loadOrRestoreTodayQueue(forceRebuild: true);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _EqualOptionButton(
                          label: '词表原序',
                          selected: !settings.shuffleOrder,
                          onTap: () async {
                            if (!settings.shuffleOrder) return;
                            HapticsService.instance.selection();
                            await settingsNotifier.setShuffleOrder(false);
                            await ref
                                .read(studyQueueProvider.notifier)
                                .loadOrRestoreTodayQueue(forceRebuild: true);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Divider(),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      '展示卡片时自动朗读',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('离线环境下自动切换本地语音朗读'),
                    value: settings.autoPlayAudio,
                    onChanged: (val) {
                      HapticsService.instance.selection();
                      settingsNotifier.setAutoPlayAudio(val);
                    },
                  ),
                  const Divider(),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      '触觉震动反馈',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('翻卡、滑动与不同评分提供有辨识度的轻触反馈'),
                    value: settings.hapticsEnabled,
                    onChanged: (val) {
                      settingsNotifier.setHapticsEnabled(val);
                      if (val) HapticsService.instance.selection();
                    },
                  ),
                  const Divider(),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '每日重置时间',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        settings.formattedRolloverTime,
                        style: TextStyle(
                          color: p.accent,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '在此时间前刷词仍归属前一个学习日，避免凌晨复习触发队列重置或断签',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (int i = 0; i < 4; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Builder(
                          builder: (ctx) {
                            final opt = const [
                              (0, '00:00'),
                              (2, '02:00'),
                              (4, '04:00'),
                              (5, '05:00'),
                            ][i];
                            return Expanded(
                              child: _EqualOptionButton(
                                label: opt.$2,
                                selected: settings.dayRolloverHour == opt.$1,
                                onTap: () async {
                                  HapticsService.instance.selection();
                                  await settingsNotifier
                                      .setDayRolloverHour(opt.$1);
                                  await ref
                                      .read(studyQueueProvider.notifier)
                                      .loadOrRestoreTodayQueue(
                                        forceRebuild: true,
                                      );
                                },
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 3. Android 本地定时推送提醒
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.notifications_active_outlined,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '每日复习定时提醒',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      '开启每日本地推送',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('无需联网，手机重启后自动恢复闹钟计划'),
                    value: settings.reminderEnabled,
                    onChanged: (enabled) async {
                      HapticsService.instance.selection();
                      final ok = await settingsNotifier.toggleReminder(enabled);
                      if (enabled && !ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('请在系统设置中授予通知权限以启用每日定时提醒'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    enabled: settings.reminderEnabled,
                    title: const Text(
                      '每日提醒时间',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('点击通知将直接唤醒进入今日刷词页'),
                    trailing: FilledButton.tonal(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: settings.reminderTime,
                        );
                        if (picked != null) {
                          await settingsNotifier.setReminderTime(
                            picked.hour,
                            picked.minute,
                          );
                          if (context.mounted && settings.reminderEnabled) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  '已设定每日 ${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')} 定时提醒',
                                ),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        }
                      },
                      child: Text(
                        settings.formattedReminderTime,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 4. 多格式词表导入说明（默认收起，释放底部空间）
          Card(
            clipBehavior: Clip.antiAlias,
            child: Theme(
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: false,
                tilePadding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                childrenPadding:
                    const EdgeInsets.fromLTRB(18, 0, 18, 16),
                leading: Icon(
                  Icons.description_outlined,
                  color: p.accent,
                ),
                title: Text(
                  'Word / Excel / TXT 导词指南',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                subtitle: Text(
                  '展开查看支持的离线导入格式与排版说明',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: p.textSecondary,
                    fontSize: 12,
                  ),
                ),
                children: [
                  Text(
                    '词库页支持直接离线导入以下文档格式：\n'
                    '• Word 文档 (.docx / .doc)：支持表格词表（自动识别单词、音标、词性、释义列），也支持段落词表\n'
                    '• Excel 表格 (.xlsx) 与 CSV (.csv)：自动识别词根词缀、派生词、词态变化、同反义词等增强列\n'
                    '• 纯文本 / Markdown (.txt / .tsv / .md) 及「粘贴文本导词」：兼容空格、Tab、冒号及表格排版',
                    style: theme.textTheme.bodySmall?.copyWith(
                      height: 1.55,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // 5. 检查更新入口 + 动态版本号落款水印
          const _UpdateAndVersionSection(),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// 检查更新列表项 + 动态读取 PackageInfo 版本号的底部落款
class _UpdateAndVersionSection extends StatefulWidget {
  const _UpdateAndVersionSection();

  @override
  State<_UpdateAndVersionSection> createState() =>
      _UpdateAndVersionSectionState();
}

class _UpdateAndVersionSectionState extends State<_UpdateAndVersionSection> {
  String _version = kFallbackAppVersion;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    final v = await UpdateService.instance.getCurrentVersion();
    if (mounted && v != _version) {
      setState(() => _version = v);
    }
  }

  Future<void> _handleCheckUpdate() async {
    if (_checking) return;
    HapticsService.instance.selection();
    setState(() => _checking = true);

    final result = await UpdateService.instance.checkForUpdate(
      currentVersionOverride: _version,
    );
    if (!mounted) return;
    setState(() => _checking = false);

    if (result.status == UpdateCheckStatus.updateAvailable &&
        result.info != null) {
      await showUpdateDialog(context, info: result.info!);
      return;
    }

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = context.palette;

    return Column(
      children: [
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            leading: Icon(
              Icons.system_update_outlined,
              color: p.accent,
            ),
            title: Text(
              '检查更新',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            subtitle: Text(
              '获取 GitHub Releases 最新正式版安装包',
              style: theme.textTheme.bodySmall?.copyWith(
                color: p.textSecondary,
                fontSize: 12,
              ),
            ),
            trailing: _checking
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: p.accent,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'v$_version',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: p.textMuted,
                      ),
                    ],
                  ),
            onTap: _handleCheckUpdate,
          ),
        ),
        const SizedBox(height: 28),
        Center(
          child: Column(
            children: [
              Text(
                '单词会 · v$_version',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: p.textSecondary,
                  fontWeight: FontWeight.w500,
                  height: 1.6,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                'Designed & Built by Gemini & Niekuang',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: p.textSecondary.withValues(alpha: 0.55),
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 等宽单行选项胶囊按钮（用于目标保留率、每日复习上限与出词顺序平铺）
class _EqualOptionButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _EqualOptionButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: selected ? p.posTagBg : p.cardSecondarySurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? p.accent.withValues(alpha: 0.55) : p.cardBorder,
          width: selected ? 1.2 : 1.0,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? p.accent : p.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
