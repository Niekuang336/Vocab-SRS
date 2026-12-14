import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  NotificationService._internal();
  static final NotificationService instance = NotificationService._internal();

  static const int _dailyReminderId = 1001;
  static const String _channelId = 'vocab_daily_reminder';
  static const String _channelName = '每日背词提醒';
  static const String _channelDesc = '每日定时提醒完成今日间隔重复单词复习';
  static const String payloadOpenStudy = 'open_study_screen';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  final StreamController<String> _tapStreamController =
      StreamController<String>.broadcast();
  Stream<String> get onNotificationTap => _tapStreamController.stream;

  bool _initialized = false;
  bool launchedFromNotification = false;

  Future<void> init() async {
    if (_initialized) return;
    _initTimeZone();

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);

    try {
      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          _tapStreamController.add(response.payload ?? payloadOpenStudy);
        },
      );

      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp ?? false) {
        launchedFromNotification = true;
      }
      _initialized = true;
    } on MissingPluginException {
      // 单元测试无平台通道时静默跳过
    } catch (_) {}
  }

  void _initTimeZone() {
    tz_data.initializeTimeZones();
    final localOffset = DateTime.now().timeZoneOffset;

    // 优先匹配东八区 Asia/Shanghai，若设备在其他时区则按偏移匹配对应时区
    if (localOffset.inHours == 8 && localOffset.inMinutes == 480) {
      tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
      return;
    }

    for (final loc in tz.timeZoneDatabase.locations.values) {
      if (loc.currentTimeZone.offset == localOffset) {
        tz.setLocalLocation(loc);
        return;
      }
    }
    tz.setLocalLocation(tz.UTC);
  }

  /// 申请 Android 13+ 通知权限与精确闹钟权限
  Future<bool> requestPermissions() async {
    await init();
    try {
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin == null) return false;

      final notifGranted =
          await androidPlugin.requestNotificationsPermission() ?? true;
      try {
        await androidPlugin.requestExactAlarmsPermission();
      } catch (_) {}
      return notifGranted;
    } catch (_) {
      return false;
    }
  }

  /// 设定每日固定时间（默认 21:00）重复推送提醒
  Future<bool> scheduleDailyReminder({
    required int hour,
    required int minute,
  }) async {
    await init();
    try {
      await _plugin.cancel(id: _dailyReminderId);

      final now = tz.TZDateTime.now(tz.local);
      var scheduled = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day,
        hour,
        minute,
      );
      if (!scheduled.isAfter(now)) {
        scheduled = scheduled.add(const Duration(days: 1));
      }

      const androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.high,
        priority: Priority.high,
        enableVibration: true,
      );
      const details = NotificationDetails(android: androidDetails);

      try {
        await _plugin.zonedSchedule(
          id: _dailyReminderId,
          title: '今日单词复习时间到',
          body: '花几分钟完成今日间隔重复卡片，巩固长期记忆！',
          scheduledDate: scheduled,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.time,
          payload: payloadOpenStudy,
        );
      } catch (_) {
        // 若系统未开启精确闹钟权限，自动降级为非精确省电闹钟确保推送生效
        await _plugin.zonedSchedule(
          id: _dailyReminderId,
          title: '今日单词复习时间到',
          body: '花几分钟完成今日间隔重复卡片，巩固长期记忆！',
          scheduledDate: scheduled,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.time,
          payload: payloadOpenStudy,
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancelDailyReminder() async {
    await init();
    try {
      await _plugin.cancel(id: _dailyReminderId);
    } catch (_) {}
  }
}
