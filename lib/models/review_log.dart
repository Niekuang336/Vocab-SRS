class ReviewLog {
  final int? id;
  final int wordId;
  final int rating; // 1: Again, 2: Hard, 3: Good, 4: Easy
  final int reviewTime; // millisecondsSinceEpoch
  final double elapsedDays;
  final int scheduledDays;
  final int responseMs;

  const ReviewLog({
    this.id,
    required this.wordId,
    required this.rating,
    required this.reviewTime,
    required this.elapsedDays,
    required this.scheduledDays,
    required this.responseMs,
  });

  ReviewLog copyWith({
    int? id,
    int? wordId,
    int? rating,
    int? reviewTime,
    double? elapsedDays,
    int? scheduledDays,
    int? responseMs,
  }) {
    return ReviewLog(
      id: id ?? this.id,
      wordId: wordId ?? this.wordId,
      rating: rating ?? this.rating,
      reviewTime: reviewTime ?? this.reviewTime,
      elapsedDays: elapsedDays ?? this.elapsedDays,
      scheduledDays: scheduledDays ?? this.scheduledDays,
      responseMs: responseMs ?? this.responseMs,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'word_id': wordId,
      'rating': rating,
      'review_time': reviewTime,
      'elapsed_days': elapsedDays,
      'scheduled_days': scheduledDays,
      'response_ms': responseMs,
    };
  }

  factory ReviewLog.fromMap(Map<String, dynamic> map) {
    return ReviewLog(
      id: map['id'] as int?,
      wordId: (map['word_id'] as num).toInt(),
      rating: (map['rating'] as num).toInt(),
      reviewTime: (map['review_time'] as num).toInt(),
      elapsedDays: (map['elapsed_days'] as num).toDouble(),
      scheduledDays: (map['scheduled_days'] as num).toInt(),
      responseMs: (map['response_ms'] as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() => toMap();

  factory ReviewLog.fromJson(Map<String, dynamic> json) =>
      ReviewLog.fromMap(json);
}
