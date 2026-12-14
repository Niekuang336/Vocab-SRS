import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/fsrs.dart';
import '../core/haptics_service.dart';
import '../core/notification_service.dart';
import 'theme_provider.dart';

const String kPrefDailyNewLimit = 'pref_daily_new_limit';
const String kPrefDailyReviewLimit = 'pref_daily_review_limit';
const String kPrefShuffleOrder = 'pref_shuffle_order';
const String kPrefDayRolloverHour = 'pref_day_rollover_hour';
const String kPrefHapticsEnabled = 'pref_haptics_enabled';
const String kPrefReminderEnabled = 'pref_reminder_enabled';
const String kPrefReminderHour = 'pref_reminder_hour';
const String kPrefReminderMinute = 'pref_reminder_minute';
const String kPrefAutoPlayAudio = 'pref_auto_play_audio';
const String kPrefActiveWordbookId = 'pref_active_wordbook_id';
const String kPrefSchedulerAlgorithm = 'pref_scheduler_algorithm';
const String kPrefDesiredRetention = 'pref_desired_retention';

class AppSettings {
  final int dailyNewLimit;
  final int dailyReviewLimit; // 30 / 50(默认) / 100 / 0(不限)
  final bool shuffleOrder; // true: 乱序优先（默认推荐）, false: 词表原序
  final int dayRolloverHour; // 自定义「新的一天」换日起点：0 / 2 / 4(默认) / 5
  final bool hapticsEnabled; // 触觉震动反馈总开关
  final bool reminderEnabled;
  final int reminderHour;
  final int reminderMinute;
  final bool autoPlayAudio; // 默认关闭自动朗读，按需手动开启
  final int? activeWordbookId; // null 表示学习全部词库
  final SchedulerAlgorithm schedulerAlgorithm;
  final double desiredRetention; // FSRS 目标保留率：0.82 省时 / 0.90 标准 / 0.94 强化

  const AppSettings({
    this.dailyNewLimit = 20,
    this.dailyReviewLimit = 50,
    this.shuffleOrder = true,
    this.dayRolloverHour = 4,
    this.hapticsEnabled = true,
    this.reminderEnabled = false,
    this.reminderHour = 21,
    this.reminderMinute = 0,
    this.autoPlayAudio = false,
    this.activeWordbookId,
    this.schedulerAlgorithm = SchedulerAlgorithm.fsrs,
    this.desiredRetention = 0.90,
  });

  TimeOfDay get reminderTime =>
      TimeOfDay(hour: reminderHour, minute: reminderMinute);

  String get formattedReminderTime =>
      '${reminderHour.toString().padLeft(2, '0')}:${reminderMinute.toString().padLeft(2, '0')}';

  String get formattedRolloverTime =>
      '${dayRolloverHour.toString().padLeft(2, '0')}:00';

  AppSettings copyWith({
    int? dailyNewLimit,
    int? dailyReviewLimit,
    bool? shuffleOrder,
    int? dayRolloverHour,
    bool? hapticsEnabled,
    bool? reminderEnabled,
    int? reminderHour,
    int? reminderMinute,
    bool? autoPlayAudio,
    int? activeWordbookId,
    bool clearActiveWordbookId = false,
    SchedulerAlgorithm? schedulerAlgorithm,
    double? desiredRetention,
  }) {
    return AppSettings(
      dailyNewLimit: dailyNewLimit ?? this.dailyNewLimit,
      dailyReviewLimit: dailyReviewLimit ?? this.dailyReviewLimit,
      shuffleOrder: shuffleOrder ?? this.shuffleOrder,
      dayRolloverHour: dayRolloverHour ?? this.dayRolloverHour,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      reminderHour: reminderHour ?? this.reminderHour,
      reminderMinute: reminderMinute ?? this.reminderMinute,
      autoPlayAudio: autoPlayAudio ?? this.autoPlayAudio,
      activeWordbookId: clearActiveWordbookId
          ? null
          : (activeWordbookId ?? this.activeWordbookId),
      schedulerAlgorithm: schedulerAlgorithm ?? this.schedulerAlgorithm,
      desiredRetention: desiredRetention ?? this.desiredRetention,
    );
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final rawBookId = prefs.getInt(kPrefActiveWordbookId);
    final rawAlgo = prefs.getString(kPrefSchedulerAlgorithm);
    final algo = rawAlgo == 'sm2'
        ? SchedulerAlgorithm.sm2
        : SchedulerAlgorithm.fsrs;
    final retention =
        (prefs.getDouble(kPrefDesiredRetention) ?? 0.90).clamp(0.75, 0.96);
    final rawReviewLimit = prefs.getInt(kPrefDailyReviewLimit) ?? 50;
    final rolloverHour = (prefs.getInt(kPrefDayRolloverHour) ?? 4).clamp(0, 12);
    final hapticsEnabled = prefs.getBool(kPrefHapticsEnabled) ?? true;
    HapticsService.instance.enabled = hapticsEnabled;
    return AppSettings(
      dailyNewLimit: prefs.getInt(kPrefDailyNewLimit) ?? 20,
      dailyReviewLimit: rawReviewLimit < 0 ? 50 : rawReviewLimit,
      shuffleOrder: prefs.getBool(kPrefShuffleOrder) ?? true,
      dayRolloverHour: rolloverHour,
      hapticsEnabled: hapticsEnabled,
      reminderEnabled: prefs.getBool(kPrefReminderEnabled) ?? false,
      reminderHour: prefs.getInt(kPrefReminderHour) ?? 21,
      reminderMinute: prefs.getInt(kPrefReminderMinute) ?? 0,
      autoPlayAudio: prefs.getBool(kPrefAutoPlayAudio) ?? false,
      activeWordbookId: (rawBookId != null && rawBookId > 0) ? rawBookId : null,
      schedulerAlgorithm: algo,
      desiredRetention: retention,
    );
  }

  Future<void> setSchedulerAlgorithm(SchedulerAlgorithm algorithm) async {
    state = state.copyWith(schedulerAlgorithm: algorithm);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(
      kPrefSchedulerAlgorithm,
      algorithm == SchedulerAlgorithm.sm2 ? 'sm2' : 'fsrs',
    );
  }

  Future<void> setDesiredRetention(double retention) async {
    final clamped = retention.clamp(0.75, 0.96);
    state = state.copyWith(desiredRetention: clamped);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setDouble(kPrefDesiredRetention, clamped);
  }

  Future<void> setActiveWordbookId(int? wordbookId) async {
    final prefs = ref.read(sharedPreferencesProvider);
    if (wordbookId == null) {
      state = state.copyWith(clearActiveWordbookId: true);
      await prefs.remove(kPrefActiveWordbookId);
    } else {
      state = state.copyWith(activeWordbookId: wordbookId);
      await prefs.setInt(kPrefActiveWordbookId, wordbookId);
    }
  }

  Future<void> setDailyNewLimit(int limit) async {
    final clamped = limit.clamp(5, 100);
    state = state.copyWith(dailyNewLimit: clamped);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setInt(kPrefDailyNewLimit, clamped);
  }

  /// 设置每日复习上限（0 表示不限）
  Future<void> setDailyReviewLimit(int limit) async {
    final normalized = limit <= 0 ? 0 : limit.clamp(10, 500);
    state = state.copyWith(dailyReviewLimit: normalized);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setInt(kPrefDailyReviewLimit, normalized);
  }

  /// 设置是否开启乱序学习与复习
  Future<void> setShuffleOrder(bool enabled) async {
    state = state.copyWith(shuffleOrder: enabled);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(kPrefShuffleOrder, enabled);
  }

  /// 设置每日「新的一天」换日起点（0 / 2 / 4 / 5）
  Future<void> setDayRolloverHour(int hour) async {
    final clamped = hour.clamp(0, 12);
    state = state.copyWith(dayRolloverHour: clamped);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setInt(kPrefDayRolloverHour, clamped);
  }

  /// 设置触觉震动反馈总开关
  Future<void> setHapticsEnabled(bool enabled) async {
    HapticsService.instance.enabled = enabled;
    state = state.copyWith(hapticsEnabled: enabled);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(kPrefHapticsEnabled, enabled);
  }

  Future<void> setAutoPlayAudio(bool enabled) async {
    state = state.copyWith(autoPlayAudio: enabled);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(kPrefAutoPlayAudio, enabled);
  }

  Future<bool> toggleReminder(bool enabled) async {
    final prefs = ref.read(sharedPreferencesProvider);
    if (enabled) {
      final granted = await NotificationService.instance.requestPermissions();
      if (!granted) {
        state = state.copyWith(reminderEnabled: false);
        await prefs.setBool(kPrefReminderEnabled, false);
        return false;
      }
      final ok = await NotificationService.instance.scheduleDailyReminder(
        hour: state.reminderHour,
        minute: state.reminderMinute,
      );
      state = state.copyWith(reminderEnabled: ok);
      await prefs.setBool(kPrefReminderEnabled, ok);
      return ok;
    } else {
      await NotificationService.instance.cancelDailyReminder();
      state = state.copyWith(reminderEnabled: false);
      await prefs.setBool(kPrefReminderEnabled, false);
      return true;
    }
  }

  Future<void> setReminderTime(int hour, int minute) async {
    final prefs = ref.read(sharedPreferencesProvider);
    state = state.copyWith(reminderHour: hour, reminderMinute: minute);
    await prefs.setInt(kPrefReminderHour, hour);
    await prefs.setInt(kPrefReminderMinute, minute);

    if (state.reminderEnabled) {
      await NotificationService.instance.scheduleDailyReminder(
        hour: hour,
        minute: minute,
      );
    }
  }
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
