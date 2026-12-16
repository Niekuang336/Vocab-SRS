import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/backup_exporter.dart';
import '../core/fsrs.dart';
import '../core/haptics_service.dart';
import '../core/update_service.dart';
import '../data/database_helper.dart';
import '../providers/settings_provider.dart';
import '../providers/study_queue_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/ink_controls.dart';
import '../widgets/update_dialog.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String _version = '1.0.2';
  bool _checkingUpdate = false;
  bool _busyBackup = false;

  @override
  void initState() {
    super.initState();
    _loadCurrentVersion();
  }

  Future<void> _loadCurrentVersion() async {
    try {
      final v = await UpdateService.instance.getCurrentVersion();
      if (mounted && v.isNotEmpty) {
        setState(() => _version = v);
      }
    } catch (_) {}
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _showConceptSheet({
    required String title,
    required String description,
  }) {
    HapticsService.instance.selection();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final palette = InkControlPalette.of(ctx);
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            decoration: BoxDecoration(
              color: palette.cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: palette.hairline, width: 1),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 34,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: palette.hairline,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: palette.inkPrimary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: palette.inkPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.6,
                    color: palette.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleCheckUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final result = await UpdateService.instance.checkForUpdate(
        currentVersionOverride: _version,
      );
      if (!mounted) return;
      if (result.status == UpdateCheckStatus.updateAvailable &&
          result.info != null) {
        await showUpdateDialog(context, info: result.info!);
      } else {
        _showSnackBar(result.message);
      }
    } finally {
      if (mounted) {
        setState(() => _checkingUpdate = false);
      }
    }
  }

  Future<void> _handleExportBackupJson() async {
    if (_busyBackup) return;
    setState(() => _busyBackup = true);
    try {
      final jsonStr = await DatabaseHelper.instance.exportFullBackupJson();
      final dateStr =
          DatabaseHelper.formatDateKey(DateTime.now()).replaceAll('-', '');
      await shareBackupJsonFile(
        jsonContent: jsonStr,
        fileName: 'vocab_srs_backup_$dateStr.json',
        subject: '单词会词库与学习进度备份 ($dateStr)',
      );
      if (mounted) {
        _showSnackBar('备份文件已准备好分享或保存');
      }
    } catch (e) {
      if (mounted) {
        _showSnackBar('导出备份失败：$e');
      }
    } finally {
      if (mounted) {
        setState(() => _busyBackup = false);
      }
    }
  }

  Future<void> _handleRestoreBackupJson() async {
    if (_busyBackup) return;
    setState(() => _busyBackup = true);
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: '选择单词会备份 JSON 文件',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (file == null || !mounted) return;

      final palette = InkControlPalette.of(context);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: palette.cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: palette.hairline),
          ),
          title: Text(
            '确认恢复备份？',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: palette.inkPrimary,
            ),
          ),
          content: Text(
            '恢复将覆盖当前的词库与学习记忆记录，建议先导出一次当前备份。',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: palette.inkSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                '取消',
                style: TextStyle(color: palette.inkSecondary),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                '确认恢复',
                style: TextStyle(
                  color: palette.inkPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) return;

      final bytes = await file.readAsBytes();
      final content = utf8.decode(bytes, allowMalformed: true);
      await DatabaseHelper.instance.importFullBackupJson(content);
      await ref
          .read(studyQueueProvider.notifier)
          .loadOrRestoreTodayQueue(forceRebuild: true);

      if (mounted) {
        _showSnackBar('已从备份恢复词库与记忆进度');
      }
    } catch (e) {
      if (mounted) {
        _showSnackBar('恢复备份失败：$e');
      }
    } finally {
      if (mounted) {
        setState(() => _busyBackup = false);
      }
    }
  }

  Future<void> _pickReminderTime(AppSettings settings) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: settings.reminderTime,
      helpText: '选择每日复习提醒时间',
    );
    if (picked != null) {
      HapticsService.instance.selection();
      await ref
          .read(settingsProvider.notifier)
          .setReminderTime(picked.hour, picked.minute);
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final settings = ref.watch(settingsProvider);
    final palette = InkControlPalette.of(context);
    final scaffoldBg =
        Theme.of(context).extension<AppPalette>()?.scaffoldBg ??
        Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: scaffoldBg,
      appBar: AppBar(
        backgroundColor: scaffoldBg,
        surfaceTintColor: Colors.transparent,
        title: Text(
          '偏好设置',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: palette.inkPrimary,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 36),
        children: [
          // 卡片一：学习计划与算法
          const _CardSectionTitle('学习计划与算法'),
          _InkSettingsCard(
            palette: palette,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _InkControlBlock(
                  title: '记忆算法',
                  infoTitle: '间隔重复算法（FSRS / SM-2）',
                  infoDescription:
                      'FSRS（推荐）：基于现代记忆衰退与提取模型，实时估算稳定性 S 与难度 D，相比经典算法通常可减少约 20%~30% 的无效重复。\n\n'
                      'SM-2：经典固定易度系数调度算法，逻辑直观稳定，适合偏好传统复习节奏的用户。',
                  onInfoTap: _showConceptSheet,
                  control: InkSegmentedBar<SchedulerAlgorithm>(
                    value: settings.schedulerAlgorithm,
                    options: const [
                      InkSegmentOption(
                        value: SchedulerAlgorithm.fsrs,
                        label: 'FSRS 智能',
                      ),
                      InkSegmentOption(
                        value: SchedulerAlgorithm.sm2,
                        label: '经典 SM-2',
                      ),
                    ],
                    onChanged: (algo) {
                      HapticsService.instance.selection();
                      ref
                          .read(settingsProvider.notifier)
                          .setSchedulerAlgorithm(algo);
                    },
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: settings.schedulerAlgorithm == SchedulerAlgorithm.fsrs
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _InkDivider(palette: palette),
                            _InkControlBlock(
                              title: '目标记忆保留率',
                              infoTitle: 'FSRS 目标记忆保留率',
                              infoDescription:
                                  '决定系统在卡片遗忘概率降到多少时安排下一次复习：\n'
                                  '• 省时 82%：复习间隔更长，每日任务更轻；\n'
                                  '• 标准 90%：记忆效率与时间投入的最佳平衡（默认）；\n'
                                  '• 强化 94%：考前冲刺推荐，回忆准确率更高但复习量增加。',
                              onInfoTap: _showConceptSheet,
                              control: InkSegmentedBar<double>(
                                value: settings.desiredRetention,
                                options: const [
                                  InkSegmentOption(value: 0.82, label: '省时 82%'),
                                  InkSegmentOption(value: 0.90, label: '标准 90%'),
                                  InkSegmentOption(value: 0.94, label: '强化 94%'),
                                ],
                                onChanged: (ret) {
                                  HapticsService.instance.selection();
                                  ref
                                      .read(settingsProvider.notifier)
                                      .setDesiredRetention(ret);
                                },
                              ),
                            ),
                          ],
                        )
                      : const SizedBox.shrink(),
                ),
                _InkDivider(palette: palette),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '每日新词上限',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: palette.inkPrimary,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${settings.dailyNewLimit} 词/天',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: palette.inkPrimary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      InkSlider(
                        value: settings.dailyNewLimit.toDouble(),
                        min: 5,
                        max: 100,
                        divisions: 19,
                        onChanged: (v) {
                          ref
                              .read(settingsProvider.notifier)
                              .setDailyNewLimit(v.round());
                        },
                        onChangeEnd: (_) {
                          ref
                              .read(studyQueueProvider.notifier)
                              .loadOrRestoreTodayQueue(forceRebuild: true);
                        },
                      ),
                    ],
                  ),
                ),
                _InkDivider(palette: palette),
                _InkControlBlock(
                  title: '每日复习上限',
                  infoTitle: '防雪崩每日复习上限',
                  infoDescription:
                      '当几天未刷词导致到期积压过多时，系统会按记忆紧迫度（可提取性 R 从低到高 / 逾期率从高到低）精选最容易遗忘的前 N 个词优先复习，其余词温和顺延至后续学习日，避免数字压迫感。',
                  onInfoTap: _showConceptSheet,
                  control: InkSegmentedBar<int>(
                    value: settings.dailyReviewLimit,
                    options: const [
                      InkSegmentOption(value: 30, label: '30'),
                      InkSegmentOption(value: 50, label: '50'),
                      InkSegmentOption(value: 100, label: '100'),
                      InkSegmentOption(value: 0, label: '不限'),
                    ],
                    onChanged: (limit) async {
                      HapticsService.instance.selection();
                      await ref
                          .read(settingsProvider.notifier)
                          .setDailyReviewLimit(limit);
                      await ref
                          .read(studyQueueProvider.notifier)
                          .loadOrRestoreTodayQueue(forceRebuild: true);
                    },
                  ),
                ),
                _InkDivider(palette: palette),
                _InkControlBlock(
                  title: '出词顺序',
                  infoTitle: '乱序优先与词表原序',
                  infoDescription:
                      '乱序优先（推荐）：从词库随机抽取今日新词，并对筛选出的高紧迫度复习词进行洗牌打乱，打破 A–Z 字母顺序的位置记忆幻觉。\n\n'
                      '词表原序：按照词库导入顺序依次学习与复习。',
                  onInfoTap: _showConceptSheet,
                  control: InkSegmentedBar<bool>(
                    value: settings.shuffleOrder,
                    options: const [
                      InkSegmentOption(value: true, label: '乱序优先'),
                      InkSegmentOption(value: false, label: '词表原序'),
                    ],
                    onChanged: (shuffle) async {
                      HapticsService.instance.selection();
                      await ref
                          .read(settingsProvider.notifier)
                          .setShuffleOrder(shuffle);
                      await ref
                          .read(studyQueueProvider.notifier)
                          .loadOrRestoreTodayQueue(forceRebuild: true);
                    },
                  ),
                ),
                _InkDivider(palette: palette),
                _InkControlBlock(
                  title: '每日重置时间',
                  infoTitle: '逻辑学习日换日起点',
                  infoDescription:
                      '在设定的重置时间之前（例如凌晨 01:30，默认重置点为 04:00），刷词仍归属于前一个学习日，保证跨夜学习时今日任务不被提前清空、连续打卡天数不断签。',
                  onInfoTap: _showConceptSheet,
                  control: InkSegmentedBar<int>(
                    value: settings.dayRolloverHour,
                    options: const [
                      InkSegmentOption(value: 0, label: '00:00'),
                      InkSegmentOption(value: 2, label: '02:00'),
                      InkSegmentOption(value: 4, label: '04:00'),
                      InkSegmentOption(value: 5, label: '05:00'),
                    ],
                    onChanged: (hour) async {
                      HapticsService.instance.selection();
                      await ref
                          .read(settingsProvider.notifier)
                          .setDayRolloverHour(hour);
                      await ref
                          .read(studyQueueProvider.notifier)
                          .loadOrRestoreTodayQueue(forceRebuild: true);
                    },
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),

          // 卡片二：刷词交互与外观
          const _CardSectionTitle('刷词交互与外观'),
          _InkSettingsCard(
            palette: palette,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _InkControlBlock(
                  title: '外观主题',
                  infoTitle: '纸墨书房与深夜台灯',
                  infoDescription:
                      '自动：跟随系统外观自动切换；\n'
                      '浅色（纸墨书房）：温润暖纸白底色，降低长时间刷词的刺眼对比；\n'
                      '深色（深夜台灯）：低眩光午夜蓝灰底色，缓解夜间眼部疲劳。',
                  onInfoTap: _showConceptSheet,
                  control: InkSegmentedBar<ThemeMode>(
                    value: themeMode,
                    options: const [
                      InkSegmentOption(value: ThemeMode.system, label: '自动'),
                      InkSegmentOption(value: ThemeMode.light, label: '浅色'),
                      InkSegmentOption(value: ThemeMode.dark, label: '深色'),
                    ],
                    onChanged: (mode) {
                      HapticsService.instance.selection();
                      ref.read(themeModeProvider.notifier).setThemeMode(mode);
                    },
                  ),
                ),
                _InkDivider(palette: palette),
                _InkSwitchRow(
                  palette: palette,
                  title: '展示卡片时自动朗读',
                  infoTitle: '自动朗读发音',
                  infoDescription:
                      '开启后翻开新词卡时自动播放发音（离线环境下自动切换本地语音朗读）；关闭时可随时点击音标旁的喇叭图标手动发音。',
                  onInfoTap: _showConceptSheet,
                  value: settings.autoPlayAudio,
                  onChanged: (val) {
                    HapticsService.instance.selection();
                    ref.read(settingsProvider.notifier).setAutoPlayAudio(val);
                  },
                ),
                _InkDivider(palette: palette),
                _InkSwitchRow(
                  palette: palette,
                  title: '触觉震动反馈',
                  value: settings.hapticsEnabled,
                  onChanged: (val) {
                    ref.read(settingsProvider.notifier).setHapticsEnabled(val);
                    if (val) {
                      HapticsService.instance.selection();
                    }
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),

          // 卡片三：每日复习提醒
          const _CardSectionTitle('每日复习提醒'),
          _InkSettingsCard(
            palette: palette,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _InkSwitchRow(
                  palette: palette,
                  title: '开启每日本地推送',
                  value: settings.reminderEnabled,
                  onChanged: (val) async {
                    HapticsService.instance.selection();
                    final ok = await ref
                        .read(settingsProvider.notifier)
                        .toggleReminder(val);
                    if (!ok && val && context.mounted) {
                      _showSnackBar('请允许通知权限以开启每日定时复习提醒');
                    }
                  },
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: settings.reminderEnabled
                      ? Column(
                          children: [
                            _InkDivider(palette: palette),
                            SizedBox(
                              height: 52,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      '每日提醒时间',
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w500,
                                        color: palette.inkPrimary,
                                      ),
                                    ),
                                    const Spacer(),
                                    InkTimeBadge(
                                      text: settings.formattedReminderTime,
                                      onTap: () => _pickReminderTime(settings),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),

          // 卡片四：数据与关于
          const _CardSectionTitle('数据与关于'),
          _InkSettingsCard(
            palette: palette,
            child: Column(
              children: [
                _InkActionRow(
                  palette: palette,
                  icon: Icons.upload_file_outlined,
                  title: '导出数据备份',
                  trailing: _busyBackup
                      ? _InkSmallSpinner(color: palette.inkSecondary)
                      : Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: palette.inkSecondary,
                        ),
                  onTap: _handleExportBackupJson,
                ),
                _InkDivider(palette: palette),
                _InkActionRow(
                  palette: palette,
                  icon: Icons.restore_rounded,
                  title: '从备份恢复数据',
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: palette.inkSecondary,
                  ),
                  onTap: _handleRestoreBackupJson,
                ),
                _InkDivider(palette: palette),
                _InkActionRow(
                  palette: palette,
                  icon: Icons.system_update_outlined,
                  title: '检查更新',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'v$_version',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: palette.inkSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (_checkingUpdate)
                        _InkSmallSpinner(color: palette.inkPrimary)
                      else
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: palette.inkSecondary,
                        ),
                    ],
                  ),
                  onTap: _handleCheckUpdate,
                ),
              ],
            ),
          ),

          const SizedBox(height: 28),

          // 底部居中版本与个人落款
          Column(
            children: [
              Text(
                '单词会 · v$_version',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.inkSecondary,
                  letterSpacing: 0.3,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Designed & Built by Gemini & Niekuang',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: palette.inkSecondary.withValues(alpha: 0.6),
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CardSectionTitle extends StatelessWidget {
  final String text;

  const _CardSectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    final palette = InkControlPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
          color: palette.inkSecondary,
        ),
      ),
    );
  }
}

class _InkSettingsCard extends StatelessWidget {
  final InkControlPalette palette;
  final Widget child;

  const _InkSettingsCard({
    required this.palette,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.hairline, width: 1.0),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _InkDivider extends StatelessWidget {
  final InkControlPalette palette;

  const _InkDivider({required this.palette});

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 0.5,
      thickness: 0.5,
      indent: 16,
      endIndent: 16,
      color: palette.hairline,
    );
  }
}

class _InkControlBlock extends StatelessWidget {
  final String title;
  final String? infoTitle;
  final String? infoDescription;
  final void Function({required String title, required String description})?
      onInfoTap;
  final Widget control;

  const _InkControlBlock({
    required this.title,
    this.infoTitle,
    this.infoDescription,
    this.onInfoTap,
    required this.control,
  });

  @override
  Widget build(BuildContext context) {
    final palette = InkControlPalette.of(context);
    final hasInfo =
        infoTitle != null && infoDescription != null && onInfoTap != null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: palette.inkPrimary,
                ),
              ),
              if (hasInfo) ...[
                const SizedBox(width: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onInfoTap!(
                    title: infoTitle!,
                    description: infoDescription!,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.info_outline,
                      size: 16,
                      color: palette.inkSecondary.withValues(alpha: 0.78),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          control,
        ],
      ),
    );
  }
}

class _InkSwitchRow extends StatelessWidget {
  final InkControlPalette palette;
  final String title;
  final String? infoTitle;
  final String? infoDescription;
  final void Function({required String title, required String description})?
      onInfoTap;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _InkSwitchRow({
    required this.palette,
    required this.title,
    this.infoTitle,
    this.infoDescription,
    this.onInfoTap,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final hasInfo =
        infoTitle != null && infoDescription != null && onInfoTap != null;

    return InkWell(
      onTap: () => onChanged(!value),
      child: SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: palette.inkPrimary,
                ),
              ),
              if (hasInfo) ...[
                const SizedBox(width: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onInfoTap!(
                    title: infoTitle!,
                    description: infoDescription!,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.info_outline,
                      size: 16,
                      color: palette.inkSecondary.withValues(alpha: 0.78),
                    ),
                  ),
                ),
              ],
              const Spacer(),
              InkSwitch(
                value: value,
                onChanged: onChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InkActionRow extends StatelessWidget {
  final InkControlPalette palette;
  final IconData icon;
  final String title;
  final Widget trailing;
  final VoidCallback onTap;

  const _InkActionRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Icon(icon, size: 19, color: palette.inkSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: palette.inkPrimary,
                  ),
                ),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _InkSmallSpinner extends StatelessWidget {
  final Color color;

  const _InkSmallSpinner({required this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 16,
      height: 16,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: color,
      ),
    );
  }
}
