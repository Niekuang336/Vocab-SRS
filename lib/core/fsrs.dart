import 'dart:math' as math;

import '../models/user_card.dart';
import 'sm2.dart';

enum SchedulerAlgorithm {
  sm2,
  fsrs,
}

/// FSRS-4.5 标准默认权重参数（w0..w16）
const List<double> kFsrsDefaultWeights = [
  0.4072, // w0: Again 初始稳定性
  1.1829, // w1: Hard 初始稳定性
  3.1262, // w2: Good 初始稳定性
  15.4722, // w3: Easy 初始稳定性
  7.2102, // w4: 初始难度基准
  0.5316, // w5: 初始难度斜率
  1.0651, // w6: 难度更新步长
  0.0234, // w7: 难度均值回归系数
  1.616, // w8: 稳定性增长底数
  0.1544, // w9: 稳定性幂次衰减
  1.0824, // w10: 遗忘增益系数
  1.9813, // w11: 遗忘后稳定性系数
  0.0953, // w12: 遗忘难度幂次
  0.2975, // w13: 遗忘稳定性幂次
  2.2042, // w14: 遗忘可提取性增益
  0.2407, // w15: Hard 惩罚系数
  2.9466, // w16: Easy 奖励系数
];

const double kFsrsDecay = -0.5;
const double kFsrsFactor = 19.0 / 81.0;

/// FSRS 遗忘曲线：经过 [elapsedDays] 天后，稳定性为 [stability] 时的记忆可提取性 R(t) ∈ (0, 1]
/// 满足 R(S, S) == 0.9
double fsrsRetrievability({
  required double elapsedDays,
  required double stability,
}) {
  if (stability <= 0) return 0.0;
  final t = math.max(0.0, elapsedDays);
  return math.pow(1.0 + kFsrsFactor * t / stability, kFsrsDecay).toDouble();
}

/// 根据稳定性 [stability] 和目标保留率 [desiredRetention] 计算下次复习间隔（天）
int fsrsNextInterval({
  required double stability,
  double desiredRetention = 0.90,
  int maxIntervalDays = 3650,
}) {
  final r = desiredRetention.clamp(0.70, 0.97);
  final raw = (stability / kFsrsFactor) *
      (math.pow(r, 1.0 / kFsrsDecay).toDouble() - 1.0);
  return raw.round().clamp(1, maxIntervalDays);
}

double _clampDifficulty(double d) => d.clamp(1.0, 10.0);

double _initialDifficulty(int rating) {
  return _clampDifficulty(
    kFsrsDefaultWeights[4] - (rating - 3) * kFsrsDefaultWeights[5],
  );
}

double _nextDifficulty(double prevD, int rating) {
  final d0Good = _initialDifficulty(3);
  final nextD = prevD - kFsrsDefaultWeights[6] * (rating - 3);
  final meanReverted = kFsrsDefaultWeights[7] * d0Good +
      (1.0 - kFsrsDefaultWeights[7]) * nextD;
  return _clampDifficulty(meanReverted);
}

/// FSRS-4.5 核心调度纯函数
UserCard scheduleCardFsrs(
  UserCard card,
  int rating,
  int nowMs, {
  double desiredRetention = 0.90,
}) {
  if (rating < 1 || rating > 4) {
    throw ArgumentError.value(rating, 'rating', 'Rating must be 1, 2, 3, or 4');
  }

  final bool isFirstReview =
      card.state == CardState.newCard || card.lastReviewDate == null;

  double nextStability;
  double nextDifficulty;

  if (isFirstReview) {
    nextStability = kFsrsDefaultWeights[rating - 1];
    nextDifficulty = _initialDifficulty(rating);
  } else {
    // 若老卡片从 SM-2 迁移而来，按已有 intervalDays / easeFactor 平滑推算 S 与 D
    final double prevS = math.max(
      0.1,
      card.stability ?? math.max(1.0, card.intervalDays.toDouble()),
    );
    final double prevD = _clampDifficulty(
      card.difficulty ?? (11.0 - card.easeFactor * 2.4),
    );
    final double elapsedDays = math.max(
      0.0,
      (nowMs - card.lastReviewDate!) / kMillisPerDay,
    );
    final double r = fsrsRetrievability(
      elapsedDays: elapsedDays,
      stability: prevS,
    );

    nextDifficulty = _nextDifficulty(prevD, rating);

    if (rating == 1) {
      // 遗忘后稳定性衰减
      final sForget = kFsrsDefaultWeights[11] *
          math.pow(nextDifficulty, -kFsrsDefaultWeights[12]) *
          (math.pow(prevS + 1.0, kFsrsDefaultWeights[13]) - 1.0) *
          math.exp(kFsrsDefaultWeights[14] * (1.0 - r));
      nextStability = math.max(0.1, math.min(prevS, sForget));
    } else {
      final double hardPenalty =
          rating == 2 ? kFsrsDefaultWeights[15] : 1.0;
      final double easyBonus =
          rating == 4 ? kFsrsDefaultWeights[16] : 1.0;
      final double growth = 1.0 +
          math.exp(kFsrsDefaultWeights[8]) *
              (11.0 - nextDifficulty) *
              math.pow(prevS, -kFsrsDefaultWeights[9]) *
              (math.exp(kFsrsDefaultWeights[10] * (1.0 - r)) - 1.0) *
              hardPenalty *
              easyBonus;
      nextStability = math.max(prevS, prevS * growth);
    }
  }

  nextStability = double.parse(nextStability.toStringAsFixed(4));
  nextDifficulty = double.parse(nextDifficulty.toStringAsFixed(4));

  if (rating == 1) {
    return card.copyWith(
      state: CardState.learning,
      intervalDays: 0,
      repetitions: 0,
      lapses: card.lapses + 1,
      dueDate: nowMs,
      lastReviewDate: nowMs,
      stability: nextStability,
      difficulty: nextDifficulty,
    );
  }

  final int nextInterval = fsrsNextInterval(
    stability: nextStability,
    desiredRetention: desiredRetention,
  );
  final int nextDueDate = nowMs + nextInterval * kMillisPerDay;

  return card.copyWith(
    state: CardState.review,
    intervalDays: nextInterval,
    repetitions: card.repetitions + 1,
    dueDate: nextDueDate,
    lastReviewDate: nowMs,
    stability: nextStability,
    difficulty: nextDifficulty,
  );
}

/// 统一双引擎调度入口（支持在 SM-2 与 FSRS 间无缝切换）
UserCard scheduleCardWithAlgorithm(
  UserCard card,
  int rating,
  int nowMs, {
  SchedulerAlgorithm algorithm = SchedulerAlgorithm.fsrs,
  double desiredRetention = 0.90,
}) {
  if (algorithm == SchedulerAlgorithm.sm2) {
    return scheduleCard(card, rating, nowMs);
  }
  return scheduleCardFsrs(
    card,
    rating,
    nowMs,
    desiredRetention: desiredRetention,
  );
}

/// 统一双引擎四档评分间隔预览
Map<int, String> getIntervalPreviewsWithAlgorithm(
  UserCard card, {
  SchedulerAlgorithm algorithm = SchedulerAlgorithm.fsrs,
  double desiredRetention = 0.90,
  int? nowMs,
}) {
  if (algorithm == SchedulerAlgorithm.sm2) {
    return getIntervalPreviews(card);
  }
  final effectiveNow = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  final Map<int, String> previews = {};
  for (int rating = 1; rating <= 4; rating++) {
    if (rating == 1) {
      previews[1] = '重来';
    } else {
      final scheduled = scheduleCardFsrs(
        card,
        rating,
        effectiveNow,
        desiredRetention: desiredRetention,
      );
      previews[rating] = '${scheduled.intervalDays}天';
    }
  }
  return previews;
}
