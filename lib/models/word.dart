import 'dart:convert';

class WordExample {
  final String en;
  final String zh;

  const WordExample({
    required this.en,
    required this.zh,
  });

  Map<String, dynamic> toJson() => {
        'en': en,
        'zh': zh,
      };

  factory WordExample.fromJson(Map<String, dynamic> json) {
    return WordExample(
      en: (json['en'] ?? '').toString(),
      zh: (json['zh'] ?? '').toString(),
    );
  }
}

/// 按词性分组的结构化释义（支持词性占比与 CEFR 等级）
class WordDefinition {
  final String partOfSpeech;
  final int? posPercent; // 如 75 表示该词性占比 75%
  final String? cefr; // 如 'B2' / 'C1'
  final List<String> meanings;

  const WordDefinition({
    required this.partOfSpeech,
    this.posPercent,
    this.cefr,
    required this.meanings,
  });

  Map<String, dynamic> toJson() => {
        'pos': partOfSpeech,
        if (posPercent != null) 'pos_percent': posPercent,
        if (cefr != null) 'cefr': cefr,
        'meanings': meanings,
      };

  factory WordDefinition.fromJson(Map<String, dynamic> json) {
    final rawMeanings = json['meanings'];
    final parsedMeanings = rawMeanings is List
        ? rawMeanings.map((e) => e.toString()).toList()
        : <String>[];
    return WordDefinition(
      partOfSpeech: (json['pos'] ?? json['partOfSpeech'] ?? '').toString(),
      posPercent: (json['pos_percent'] as num?)?.toInt(),
      cefr: json['cefr'] as String?,
      meanings: parsedMeanings,
    );
  }
}

class Word {
  final int? id;
  final String spelling;
  final String phonetic; // 默认美音音标
  final String? phoneticUk; // 英音音标
  final String meaning;
  final String partOfSpeech;
  final List<WordExample> examples;
  final String? etymology;
  final List<String> tags;
  final String? audioUrl;

  // v2 词库升级字段：权威分级、词频与多维助记
  final int? freq; // 词频排名（越小越核心）
  final String? cefr; // A1 / A2 / B1 / B2 / C1 / C2
  final int? collins; // 柯林斯星级 1~5
  final List<WordDefinition> definitions; // 分词性占比释义
  final Map<String, String> exchanges; // 词态变化，如 {'过去式': 'mitigated'}
  final List<String> derivatives; // 同根派生词
  final List<String> synonyms; // 同义词
  final List<String> antonyms; // 反义词

  const Word({
    this.id,
    required this.spelling,
    required this.phonetic,
    this.phoneticUk,
    required this.meaning,
    required this.partOfSpeech,
    required this.examples,
    this.etymology,
    required this.tags,
    this.audioUrl,
    this.freq,
    this.cefr,
    this.collins,
    this.definitions = const [],
    this.exchanges = const {},
    this.derivatives = const [],
    this.synonyms = const [],
    this.antonyms = const [],
  });

  Word copyWith({
    int? id,
    String? spelling,
    String? phonetic,
    String? phoneticUk,
    String? meaning,
    String? partOfSpeech,
    List<WordExample>? examples,
    String? etymology,
    List<String>? tags,
    String? audioUrl,
    int? freq,
    String? cefr,
    int? collins,
    List<WordDefinition>? definitions,
    Map<String, String>? exchanges,
    List<String>? derivatives,
    List<String>? synonyms,
    List<String>? antonyms,
  }) {
    return Word(
      id: id ?? this.id,
      spelling: spelling ?? this.spelling,
      phonetic: phonetic ?? this.phonetic,
      phoneticUk: phoneticUk ?? this.phoneticUk,
      meaning: meaning ?? this.meaning,
      partOfSpeech: partOfSpeech ?? this.partOfSpeech,
      examples: examples ?? this.examples,
      etymology: etymology ?? this.etymology,
      tags: tags ?? this.tags,
      audioUrl: audioUrl ?? this.audioUrl,
      freq: freq ?? this.freq,
      cefr: cefr ?? this.cefr,
      collins: collins ?? this.collins,
      definitions: definitions ?? this.definitions,
      exchanges: exchanges ?? this.exchanges,
      derivatives: derivatives ?? this.derivatives,
      synonyms: synonyms ?? this.synonyms,
      antonyms: antonyms ?? this.antonyms,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'spelling': spelling.trim(),
      'phonetic': phonetic.trim(),
      'phonetic_uk': phoneticUk?.trim(),
      'meaning': meaning.trim(),
      'part_of_speech': partOfSpeech.trim(),
      'examples_json': jsonEncode(examples.map((e) => e.toJson()).toList()),
      'etymology': etymology,
      'tags_json': jsonEncode(tags),
      'audio_url': audioUrl,
      'freq': freq,
      'cefr': cefr,
      'collins': collins,
      'definitions_json': definitions.isEmpty
          ? null
          : jsonEncode(definitions.map((d) => d.toJson()).toList()),
      'exchanges_json': exchanges.isEmpty ? null : jsonEncode(exchanges),
      'derivatives_json': derivatives.isEmpty ? null : jsonEncode(derivatives),
      'synonyms_json': synonyms.isEmpty ? null : jsonEncode(synonyms),
      'antonyms_json': antonyms.isEmpty ? null : jsonEncode(antonyms),
    };
  }

  static List<String> _decodeStringList(dynamic raw) {
    if (raw is List) {
      return raw.map((e) => e.toString()).toList();
    }
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return decoded.map((e) => e.toString()).toList();
        }
      } catch (_) {}
    }
    return const [];
  }

  static Map<String, String> _decodeStringMap(dynamic raw) {
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v.toString()));
    }
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
        }
      } catch (_) {}
    }
    return const {};
  }

  static List<WordDefinition> _decodeDefinitions(dynamic raw) {
    dynamic listData = raw;
    if (raw is String && raw.isNotEmpty) {
      try {
        listData = jsonDecode(raw);
      } catch (_) {
        return const [];
      }
    }
    if (listData is List) {
      return listData
          .whereType<Map>()
          .map((e) => WordDefinition.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    return const [];
  }

  factory Word.fromMap(Map<String, dynamic> map) {
    List<WordExample> parsedExamples = [];
    final rawExamples = map['examples_json'];
    if (rawExamples is String && rawExamples.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawExamples);
        if (decoded is List) {
          parsedExamples = decoded
              .whereType<Map>()
              .map((e) => WordExample.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      } catch (_) {}
    }

    return Word(
      id: (map['id'] as num?)?.toInt(),
      spelling: (map['spelling'] ?? '').toString(),
      phonetic: (map['phonetic'] ?? '').toString(),
      phoneticUk: map['phonetic_uk'] as String?,
      meaning: (map['meaning'] ?? '').toString(),
      partOfSpeech: (map['part_of_speech'] ?? '').toString(),
      examples: parsedExamples,
      etymology: map['etymology'] as String?,
      tags: _decodeStringList(map['tags_json']),
      audioUrl: map['audio_url'] as String?,
      freq: (map['freq'] as num?)?.toInt(),
      cefr: map['cefr'] as String?,
      collins: (map['collins'] as num?)?.toInt(),
      definitions: _decodeDefinitions(map['definitions_json']),
      exchanges: _decodeStringMap(map['exchanges_json']),
      derivatives: _decodeStringList(map['derivatives_json']),
      synonyms: _decodeStringList(map['synonyms_json']),
      antonyms: _decodeStringList(map['antonyms_json']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'spelling': spelling,
      'phonetic': phonetic,
      if (phoneticUk != null) 'phonetic_uk': phoneticUk,
      'meaning': meaning,
      'part_of_speech': partOfSpeech,
      'examples': examples.map((e) => e.toJson()).toList(),
      'etymology': etymology,
      'tags': tags,
      'audio_url': audioUrl,
      if (freq != null) 'freq': freq,
      if (cefr != null) 'cefr': cefr,
      if (collins != null) 'collins': collins,
      if (definitions.isNotEmpty)
        'definitions': definitions.map((d) => d.toJson()).toList(),
      if (exchanges.isNotEmpty) 'exchanges': exchanges,
      if (derivatives.isNotEmpty) 'derivatives': derivatives,
      if (synonyms.isNotEmpty) 'synonyms': synonyms,
      if (antonyms.isNotEmpty) 'antonyms': antonyms,
    };
  }

  factory Word.fromJson(Map<String, dynamic> json) {
    if (json.containsKey('examples_json') || json.containsKey('tags_json')) {
      return Word.fromMap(json);
    }
    final rawExamples = json['examples'];
    final examples = rawExamples is List
        ? rawExamples
            .whereType<Map>()
            .map((e) => WordExample.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <WordExample>[];

    return Word(
      id: (json['id'] as num?)?.toInt(),
      spelling: (json['spelling'] ?? '').toString(),
      phonetic: (json['phonetic'] ?? '').toString(),
      phoneticUk: json['phonetic_uk'] as String?,
      meaning: (json['meaning'] ?? '').toString(),
      partOfSpeech: (json['part_of_speech'] ?? '').toString(),
      examples: examples,
      etymology: json['etymology'] as String?,
      tags: _decodeStringList(json['tags']),
      audioUrl: json['audio_url'] as String?,
      freq: (json['freq'] as num?)?.toInt(),
      cefr: json['cefr'] as String?,
      collins: (json['collins'] as num?)?.toInt(),
      definitions: _decodeDefinitions(json['definitions']),
      exchanges: _decodeStringMap(json['exchanges']),
      derivatives: _decodeStringList(json['derivatives']),
      synonyms: _decodeStringList(json['synonyms']),
      antonyms: _decodeStringList(json['antonyms']),
    );
  }
}
