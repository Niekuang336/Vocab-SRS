class WordbookSortType {
  static const String random = 'random';
  static const String freq = 'freq';
  static const String order = 'order';
  static const String alpha = 'alpha';

  static String labelOf(String sortType) {
    return switch (sortType) {
      random => '乱序优先',
      freq => '词频优先',
      alpha => '字母排序',
      _ => '词表原序',
    };
  }
}

class Wordbook {
  final int? id;
  final String code;
  final String name;
  final String groupName;
  final String? description;
  final String sortType; // 'freq' | 'order' | 'alpha'
  final bool isCustom;
  final int createdAt;

  const Wordbook({
    this.id,
    required this.code,
    required this.name,
    this.groupName = '核心词库',
    this.description,
    this.sortType = WordbookSortType.freq,
    this.isCustom = false,
    required this.createdAt,
  });

  Wordbook copyWith({
    int? id,
    String? code,
    String? name,
    String? groupName,
    String? description,
    String? sortType,
    bool? isCustom,
    int? createdAt,
  }) {
    return Wordbook(
      id: id ?? this.id,
      code: code ?? this.code,
      name: name ?? this.name,
      groupName: groupName ?? this.groupName,
      description: description ?? this.description,
      sortType: sortType ?? this.sortType,
      isCustom: isCustom ?? this.isCustom,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'code': code.trim(),
      'name': name.trim(),
      'group_name': groupName.trim(),
      'description': description,
      'sort_type': sortType,
      'is_custom': isCustom ? 1 : 0,
      'created_at': createdAt,
    };
  }

  factory Wordbook.fromMap(Map<String, dynamic> map) {
    final rawCustom = map['is_custom'];
    final isCustom = rawCustom is bool
        ? rawCustom
        : (rawCustom is num ? rawCustom.toInt() != 0 : false);
    return Wordbook(
      id: (map['id'] as num?)?.toInt(),
      code: (map['code'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      groupName: (map['group_name'] ?? '核心词库').toString(),
      description: map['description'] as String?,
      sortType: (map['sort_type'] ?? WordbookSortType.freq).toString(),
      isCustom: isCustom,
      createdAt: (map['created_at'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toJson() => toMap();

  factory Wordbook.fromJson(Map<String, dynamic> json) =>
      Wordbook.fromMap(json);
}

class WordbookSummary {
  final Wordbook wordbook;
  final int totalWords;
  final int masteredWords;
  final int learningWords;
  final int dueReviewWords;

  const WordbookSummary({
    required this.wordbook,
    required this.totalWords,
    required this.masteredWords,
    required this.learningWords,
    required this.dueReviewWords,
  });

  int get newWords =>
      (totalWords - masteredWords - learningWords).clamp(0, totalWords);

  double get masteryProgress =>
      totalWords <= 0 ? 0.0 : (masteredWords / totalWords).clamp(0.0, 1.0);
}
