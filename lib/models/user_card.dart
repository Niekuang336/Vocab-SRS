class CardState {
  static const String newCard = 'new';
  static const String learning = 'learning';
  static const String review = 'review';
  static const String mastered = 'mastered';
}

class UserCard {
  final int? id;
  final int wordId;
  final String state; // 'new' | 'learning' | 'review' | 'mastered'
  final double easeFactor;
  final int intervalDays;
  final int repetitions;
  final int lapses;
  final int dueDate; // millisecondsSinceEpoch
  final int? lastReviewDate; // millisecondsSinceEpoch

  // v3 算法层升级：FSRS 核心记忆状态（可空，兼容 SM-2 老数据）
  final double? stability; // 记忆稳定性 S（单位：天）
  final double? difficulty; // 记忆难度 D ∈ [1.0, 10.0]

  const UserCard({
    this.id,
    required this.wordId,
    required this.state,
    this.easeFactor = 2.5,
    this.intervalDays = 0,
    this.repetitions = 0,
    this.lapses = 0,
    required this.dueDate,
    this.lastReviewDate,
    this.stability,
    this.difficulty,
  });

  factory UserCard.initial(int wordId, {int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    return UserCard(
      wordId: wordId,
      state: CardState.newCard,
      easeFactor: 2.5,
      intervalDays: 0,
      repetitions: 0,
      lapses: 0,
      dueDate: now,
      lastReviewDate: null,
      stability: null,
      difficulty: null,
    );
  }

  /// 用于曲线展示的有效稳定性（未启用 FSRS 时按当前间隔平滑估算）
  double get effectiveStability {
    if (stability != null && stability! > 0) return stability!;
    if (intervalDays > 0) return intervalDays.toDouble();
    return 1.0;
  }

  UserCard copyWith({
    int? id,
    int? wordId,
    String? state,
    double? easeFactor,
    int? intervalDays,
    int? repetitions,
    int? lapses,
    int? dueDate,
    int? lastReviewDate,
    bool clearLastReviewDate = false,
    double? stability,
    double? difficulty,
  }) {
    return UserCard(
      id: id ?? this.id,
      wordId: wordId ?? this.wordId,
      state: state ?? this.state,
      easeFactor: easeFactor ?? this.easeFactor,
      intervalDays: intervalDays ?? this.intervalDays,
      repetitions: repetitions ?? this.repetitions,
      lapses: lapses ?? this.lapses,
      dueDate: dueDate ?? this.dueDate,
      lastReviewDate:
          clearLastReviewDate ? null : (lastReviewDate ?? this.lastReviewDate),
      stability: stability ?? this.stability,
      difficulty: difficulty ?? this.difficulty,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'word_id': wordId,
      'state': state,
      'ease_factor': easeFactor,
      'interval_days': intervalDays,
      'repetitions': repetitions,
      'lapses': lapses,
      'due_date': dueDate,
      'last_review_date': lastReviewDate,
      'stability': stability,
      'difficulty': difficulty,
    };
  }

  factory UserCard.fromMap(Map<String, dynamic> map) {
    return UserCard(
      id: (map['id'] as num?)?.toInt(),
      wordId: (map['word_id'] as num).toInt(),
      state: (map['state'] ?? CardState.newCard).toString(),
      easeFactor: (map['ease_factor'] as num?)?.toDouble() ?? 2.5,
      intervalDays: (map['interval_days'] as num?)?.toInt() ?? 0,
      repetitions: (map['repetitions'] as num?)?.toInt() ?? 0,
      lapses: (map['lapses'] as num?)?.toInt() ?? 0,
      dueDate: (map['due_date'] as num).toInt(),
      lastReviewDate: (map['last_review_date'] as num?)?.toInt(),
      stability: (map['stability'] as num?)?.toDouble(),
      difficulty: (map['difficulty'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() => toMap();

  factory UserCard.fromJson(Map<String, dynamic> json) =>
      UserCard.fromMap(json);
}
