/// 自定义「新的一天」逻辑学习日工具（默认凌晨 4:00 换日）
/// 当 time.hour < rolloverHour 时，逻辑日期归属前一天，
/// 彻底避免凌晨刷词触发队列重置、统计跳日或断签。
DateTime getLogicalStudyDate(DateTime time, {int rolloverHour = 4}) {
  final safeHour = rolloverHour.clamp(0, 12);
  final shifted = time.hour < safeHour
      ? time.subtract(const Duration(days: 1))
      : time;
  return DateTime(shifted.year, shifted.month, shifted.day);
}

/// 将任意时间戳格式化为逻辑学习日 Key（'yyyy-MM-dd'）
String formatLogicalStudyDateKey(DateTime time, {int rolloverHour = 4}) {
  final d = getLogicalStudyDate(time, rolloverHour: rolloverHour);
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// 返回该时刻所属逻辑学习日的真实起点（如逻辑日当天 04:00:00.000）
DateTime getLogicalDayStart(DateTime time, {int rolloverHour = 4}) {
  final safeHour = rolloverHour.clamp(0, 12);
  final logical = getLogicalStudyDate(time, rolloverHour: safeHour);
  return DateTime(logical.year, logical.month, logical.day, safeHour);
}

/// 返回该时刻所属逻辑学习日的真实终点（次日 rolloverHour:00:00 减 1 毫秒）
DateTime getLogicalDayEnd(DateTime time, {int rolloverHour = 4}) {
  final start = getLogicalDayStart(time, rolloverHour: rolloverHour);
  return start
      .add(const Duration(days: 1))
      .subtract(const Duration(milliseconds: 1));
}
