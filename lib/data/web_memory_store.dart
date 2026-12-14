import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/review_log.dart';
import '../models/user_card.dart';
import '../models/word.dart';
import '../models/wordbook.dart';

/// 仅用于电脑端浏览器预览模式（kIsWeb == true）的本地持久化存储后备，
/// Android 正式版 APK 始终使用原生 sqflite (vocab_srs.db)。
class WebMemoryStore {
  static const String _kWordsKey = 'web_preview_words_v1';
  static const String _kCardsKey = 'web_preview_cards_v1';
  static const String _kLogsKey = 'web_preview_logs_v1';
  static const String _kWordbooksKey = 'web_preview_wordbooks_v2';
  static const String _kWordbookLinksKey = 'web_preview_wordbook_links_v2';

  bool _loaded = false;
  int _nextWordId = 1;
  int _nextCardId = 1;
  int _nextLogId = 1;
  int _nextWordbookId = 1;

  final List<Word> words = [];
  final Map<int, UserCard> cardsByWordId = {};
  final List<ReviewLog> logs = [];
  final List<Wordbook> wordbooks = [];

  /// wordbookId -> 按导入/关联顺序排列的 wordId 列表（无重复）
  final Map<int, List<int>> wordbookWordIds = {};

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();

    final rawWords = prefs.getString(_kWordsKey);
    if (rawWords != null && rawWords.isNotEmpty) {
      final list = jsonDecode(rawWords) as List;
      for (final item in list.whereType<Map>()) {
        final w = Word.fromJson(Map<String, dynamic>.from(item));
        words.add(w);
        if ((w.id ?? 0) >= _nextWordId) {
          _nextWordId = w.id! + 1;
        }
      }
    }

    final rawCards = prefs.getString(_kCardsKey);
    if (rawCards != null && rawCards.isNotEmpty) {
      final list = jsonDecode(rawCards) as List;
      for (final item in list.whereType<Map>()) {
        final c = UserCard.fromJson(Map<String, dynamic>.from(item));
        cardsByWordId[c.wordId] = c;
        if ((c.id ?? 0) >= _nextCardId) {
          _nextCardId = c.id! + 1;
        }
      }
    }

    final rawLogs = prefs.getString(_kLogsKey);
    if (rawLogs != null && rawLogs.isNotEmpty) {
      final list = jsonDecode(rawLogs) as List;
      for (final item in list.whereType<Map>()) {
        final l = ReviewLog.fromJson(Map<String, dynamic>.from(item));
        logs.add(l);
        if ((l.id ?? 0) >= _nextLogId) {
          _nextLogId = l.id! + 1;
        }
      }
    }

    final rawBooks = prefs.getString(_kWordbooksKey);
    if (rawBooks != null && rawBooks.isNotEmpty) {
      final list = jsonDecode(rawBooks) as List;
      for (final item in list.whereType<Map>()) {
        final b = Wordbook.fromJson(Map<String, dynamic>.from(item));
        wordbooks.add(b);
        if ((b.id ?? 0) >= _nextWordbookId) {
          _nextWordbookId = b.id! + 1;
        }
      }
    }

    final rawLinks = prefs.getString(_kWordbookLinksKey);
    if (rawLinks != null && rawLinks.isNotEmpty) {
      final map = jsonDecode(rawLinks);
      if (map is Map) {
        map.forEach((k, v) {
          final bookId = int.tryParse(k.toString());
          if (bookId != null && v is List) {
            wordbookWordIds[bookId] =
                v.map((e) => (e as num).toInt()).toList();
          }
        });
      }
    }

    _loaded = true;
  }

  Future<void> persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kWordsKey,
      jsonEncode(words.map((w) => w.toJson()).toList()),
    );
    await prefs.setString(
      _kCardsKey,
      jsonEncode(cardsByWordId.values.map((c) => c.toJson()).toList()),
    );
    await prefs.setString(
      _kLogsKey,
      jsonEncode(logs.map((l) => l.toJson()).toList()),
    );
    await prefs.setString(
      _kWordbooksKey,
      jsonEncode(wordbooks.map((b) => b.toJson()).toList()),
    );
    final encodedLinks = {
      for (final entry in wordbookWordIds.entries)
        entry.key.toString(): entry.value,
    };
    await prefs.setString(_kWordbookLinksKey, jsonEncode(encodedLinks));
  }

  int? findWordIdBySpelling(String spelling) {
    final lower = spelling.trim().toLowerCase();
    for (final w in words) {
      if (w.spelling.trim().toLowerCase() == lower) {
        return w.id;
      }
    }
    return null;
  }

  int insertWordIgnoreDuplicate(Word word) {
    if (findWordIdBySpelling(word.spelling) != null) {
      return 0;
    }
    final assigned = word.copyWith(id: _nextWordId++);
    words.add(assigned);
    return assigned.id!;
  }

  int upsertWord(Word word) {
    final lower = word.spelling.trim().toLowerCase();
    final idx =
        words.indexWhere((w) => w.spelling.trim().toLowerCase() == lower);
    if (idx >= 0) {
      final keepId = words[idx].id!;
      words[idx] = word.copyWith(id: keepId);
      return keepId;
    }
    final assigned = word.copyWith(id: _nextWordId++);
    words.add(assigned);
    return assigned.id!;
  }

  Wordbook upsertWordbook(Wordbook book) {
    final idx = wordbooks.indexWhere((b) => b.code == book.code);
    if (idx >= 0) {
      final keepId = wordbooks[idx].id!;
      final updated = book.copyWith(id: keepId);
      wordbooks[idx] = updated;
      return updated;
    }
    final id = book.id ?? _nextWordbookId++;
    if (id >= _nextWordbookId) {
      _nextWordbookId = id + 1;
    }
    final assigned = book.copyWith(id: id);
    wordbooks.add(assigned);
    wordbookWordIds.putIfAbsent(id, () => []);
    return assigned;
  }

  void addWordsToWordbook(int wordbookId, Iterable<int> wordIds) {
    final list = wordbookWordIds.putIfAbsent(wordbookId, () => []);
    final existing = list.toSet();
    for (final wid in wordIds) {
      if (existing.add(wid)) {
        list.add(wid);
      }
    }
  }

  /// 删除词书并清理仅属于该词书的孤立单词及其学习进度/日志
  int deleteWordbookWithOrphans(int wordbookId) {
    final targetIds = (wordbookWordIds[wordbookId] ?? const <int>[]).toSet();
    wordbooks.removeWhere((b) => b.id == wordbookId);
    wordbookWordIds.remove(wordbookId);

    final remainingLinkedIds = <int>{};
    for (final list in wordbookWordIds.values) {
      remainingLinkedIds.addAll(list);
    }

    final orphanIds =
        targetIds.where((id) => !remainingLinkedIds.contains(id)).toSet();
    if (orphanIds.isNotEmpty) {
      words.removeWhere((w) => w.id != null && orphanIds.contains(w.id));
      for (final oid in orphanIds) {
        cardsByWordId.remove(oid);
      }
      logs.removeWhere((l) => orphanIds.contains(l.wordId));
    }
    return orphanIds.length;
  }

  void deleteWordbook(int wordbookId) {
    deleteWordbookWithOrphans(wordbookId);
  }

  void updateWord(Word updated) {
    final id = updated.id;
    if (id == null) {
      throw const FormatException('无法更新缺少 ID 的单词');
    }
    final lower = updated.spelling.trim().toLowerCase();
    final conflict = words.any(
      (w) => w.id != id && w.spelling.trim().toLowerCase() == lower,
    );
    if (conflict) {
      throw FormatException('词库中已存在拼写为 "${updated.spelling.trim()}" 的单词');
    }
    final idx = words.indexWhere((w) => w.id == id);
    if (idx >= 0) {
      words[idx] = updated;
    }
  }

  void deleteWord(int wordId) {
    words.removeWhere((w) => w.id == wordId);
    cardsByWordId.remove(wordId);
    logs.removeWhere((l) => l.wordId == wordId);
    for (final list in wordbookWordIds.values) {
      list.removeWhere((id) => id == wordId);
    }
  }

  void updateWordbookSortType(int wordbookId, String sortType) {
    final idx = wordbooks.indexWhere((b) => b.id == wordbookId);
    if (idx >= 0) {
      wordbooks[idx] = wordbooks[idx].copyWith(sortType: sortType);
    }
  }

  UserCard upsertCard(UserCard card) {
    final existing = cardsByWordId[card.wordId];
    final id = existing?.id ?? _nextCardId++;
    final saved = card.copyWith(id: id);
    cardsByWordId[card.wordId] = saved;
    return saved;
  }

  int insertLog(ReviewLog log) {
    final id = _nextLogId++;
    logs.add(log.copyWith(id: id));
    return id;
  }

  void clearAll() {
    words.clear();
    cardsByWordId.clear();
    logs.clear();
    wordbooks.clear();
    wordbookWordIds.clear();
    _nextWordId = 1;
    _nextCardId = 1;
    _nextLogId = 1;
    _nextWordbookId = 1;
  }
}
