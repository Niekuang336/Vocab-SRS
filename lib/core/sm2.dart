import 'dart:math' as math;
import '../models/user_card.dart';

const int kMillisPerDay = 86400000;

/// 将 4 档按钮评分映射为 SM-2 质量分 q
int _mapRatingToQuality(int rating) {
  switch (rating) {
    case 1: // Again / 忘记
      return 1;
    case 2: // Hard / 模糊
      return 3;
    case 3: // Good / 认识
      return 4;
    case 4: // Easy / 太简单
      return 5;
    default:
      throw ArgumentError.value(rating, 'rating', 'Rating must be 1, 2, 3, or 4');
  }
}

/// SM-2 改进版核心调度纯函数
UserCard scheduleCard(UserCard card, int rating, int nowMs) {
  final int q = _mapRatingToQuality(rating);

  // 1. 更新简易度因子 EF'
  final double diff = (5 - q).toDouble();
  final double rawEf =
      card.easeFactor + (0.1 - diff * (0.08 + diff * 0.02));
  final double nextEf = math.max(1.3, double.parse(rawEf.toStringAsFixed(4)));

  // 2. 更新间隔天数 I、连续次数 n、失误次数 lapses 与状态 state
  if (rating == 1) {
    return card.copyWith(
      state: CardState.learning,
      easeFactor: nextEf,
      intervalDays: 0,
      repetitions: 0,
      lapses: card.lapses + 1,
      dueDate: nowMs,
      lastReviewDate: nowMs,
    );
  }

  int nextInterval;
  if (card.repetitions == 0) {
    if (rating == 4) {
      nextInterval = 4;
    } else {
      nextInterval = 1;
    }
  } else if (card.repetitions == 1) {
    nextInterval = 6;
  } else {
    final int basePrev = math.max(1, card.intervalDays);
    nextInterval = (basePrev * nextEf).round();
  }

  if (rating == 2) {
    nextInterval = math.max(1, (nextInterval * 0.8).round());
  } else if (rating == 4 && card.repetitions > 0) {
    nextInterval = math.max(1, (nextInterval * 1.3).round());
  }

  nextInterval = math.max(1, nextInterval);
  final int nextDueDate = nowMs + nextInterval * kMillisPerDay;

  return card.copyWith(
    state: CardState.review,
    easeFactor: nextEf,
    intervalDays: nextInterval,
    repetitions: card.repetitions + 1,
    dueDate: nextDueDate,
    lastReviewDate: nowMs,
  );
}

/// 实时计算四档评分按钮下方的预计复习间隔文案
Map<int, String> getIntervalPreviews(UserCard card) {
  const int dummyNow = 0;
  final Map<int, String> previews = {};
  for (int rating = 1; rating <= 4; rating++) {
    if (rating == 1) {
      previews[1] = '重来';
    } else {
      final scheduled = scheduleCard(card, rating, dummyNow);
      previews[rating] = '${scheduled.intervalDays}天';
    }
  }
  return previews;
}
