import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../core/document_word_parser.dart';
import '../core/study_day.dart';
import '../models/review_log.dart';
import '../models/user_card.dart';
import '../models/word.dart';
import '../models/wordbook.dart';
import 'seed_data.dart';
import 'web_memory_store.dart';

class WordWithCard {
  final Word word;
  final UserCard? card;

  const WordWithCard({
    required this.word,
    this.card,
  });

  String get effectiveState => card?.state ?? CardState.newCard;
}

class StatsOverview {
  final int todayReviewedCount;
  final int todayUniqueWords;
  final double todayRetentionRate; // 0.0 ~ 1.0
  final int streakDays;
  final int totalWords;
  final int masteredWords;
  final int learningAndReviewWords;
  final Map<String, int> heatmap90Days; // 'yyyy-MM-dd' -> review count
  final List<int> next7DaysForecast; // length 7: index 0 = today, 1 = tomorrow...
  final double averageStability; // 在学/复习卡片平均记忆稳定性（天），用于绘制遗忘曲线

  const StatsOverview({
    required this.todayReviewedCount,
    required this.todayUniqueWords,
    required this.todayRetentionRate,
    required this.streakDays,
    required this.totalWords,
    required this.masteredWords,
    required this.learningAndReviewWords,
    required this.heatmap90Days,
    required this.next7DaysForecast,
    this.averageStability = 3.0,
  });
}

class CsvImportResult {
  final int inserted;
  final int updated;
  final int skipped;
  final String detectedFormat;
  final int linkedToWordbook;
  final int? targetWordbookId;
  final String? targetWordbookName;

  const CsvImportResult({
    required this.inserted,
    this.updated = 0,
    required this.skipped,
    this.detectedFormat = 'CSV',
    this.linkedToWordbook = 0,
    this.targetWordbookId,
    this.targetWordbookName,
  });
}

class DatabaseHelper {
  DatabaseHelper._internal();
  static final DatabaseHelper instance = DatabaseHelper._internal();

  static const String _dbName = 'vocab_srs.db';
  static const int _dbVersion = 3;

  static const String _kDeletedBuiltinWordbooksKey =
      'pref_deleted_builtin_wordbooks';

  static const List<
      ({
        String code,
        String name,
        String group,
        String desc,
        String? tagFilter,
        bool allowEmpty,
      })> _builtinWordbookSpecs = [
    (
      code: 'kaoyan_core',
      name: '考研高频核心',
      group: '考研英语',
      desc: '精选考研阅读与完形高频核心词，默认按词频优先学习',
      tagFilter: '考研',
      allowEmpty: false,
    ),
    (
      code: 'ielts_core',
      name: '雅思核心词汇',
      group: '出国留学',
      desc: '雅思听读写作高频学术词汇，含词根助记与双语例句',
      tagFilter: 'IELTS',
      allowEmpty: false,
    ),
    (
      code: 'cet6_core',
      name: '大学英语六级核心',
      group: '大学英语',
      desc: 'CET-6 高频真题核心词汇',
      tagFilter: 'CET6',
      allowEmpty: false,
    ),
    (
      code: 'cet6_full',
      name: '六级全词库',
      group: '大学英语',
      desc: '大学英语六级完整词库（可导入 CSV 词表）',
      tagFilter: null,
      allowEmpty: true,
    ),
    (
      code: 'cet6_high_freq',
      name: '六级高频词汇',
      group: '大学英语',
      desc: '大学英语六级高频重点词汇（可导入 CSV 词表）',
      tagFilter: null,
      allowEmpty: true,
    ),
    (
      code: 'gre_core',
      name: 'GRE 进阶词汇',
      group: '出国留学',
      desc: 'GRE 填空与阅读高频高阶词',
      tagFilter: 'GRE',
      allowEmpty: false,
    ),
  ];

  Future<Set<String>> _getDeletedBuiltinCodes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(_kDeletedBuiltinWordbooksKey) ?? const [])
          .toSet();
    } catch (_) {
      return {};
    }
  }

  Future<void> _recordDeletedBuiltinCode(String code) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list =
          (prefs.getStringList(_kDeletedBuiltinWordbooksKey) ?? const [])
              .toSet();
      list.add(code);
      await prefs.setStringList(_kDeletedBuiltinWordbooksKey, list.toList());
    } catch (_) {}
  }

  Database? _database;
  final WebMemoryStore _webStore = WebMemoryStore();

  bool get _useWebStore => kIsWeb && _database == null;

  /// 仅供单元测试注入内存数据库使用
  Future<void> initForTesting(Database testDb) async {
    _database = testDb;
    await createSchema(testDb);
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, _dbName);

    final db = await openDatabase(
      fullPath,
      version: _dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await createSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await migrateV1ToV2(db);
        }
        if (oldVersion < 3) {
          await migrateV2ToV3(db);
        }
      },
    );
    return db;
  }

  static Future<void> createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS words (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        spelling TEXT NOT NULL UNIQUE,
        phonetic TEXT NOT NULL,
        phonetic_uk TEXT,
        meaning TEXT NOT NULL,
        part_of_speech TEXT NOT NULL,
        examples_json TEXT NOT NULL,
        etymology TEXT,
        tags_json TEXT NOT NULL,
        audio_url TEXT,
        freq INTEGER,
        cefr TEXT,
        collins INTEGER,
        definitions_json TEXT,
        exchanges_json TEXT,
        derivatives_json TEXT,
        synonyms_json TEXT,
        antonyms_json TEXT
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS wordbooks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        group_name TEXT NOT NULL DEFAULT '核心词库',
        description TEXT,
        sort_type TEXT NOT NULL DEFAULT 'freq',
        is_custom INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS wordbook_words (
        wordbook_id INTEGER NOT NULL,
        word_id INTEGER NOT NULL,
        seq INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (wordbook_id, word_id),
        FOREIGN KEY (wordbook_id) REFERENCES wordbooks (id) ON DELETE CASCADE,
        FOREIGN KEY (word_id) REFERENCES words (id) ON DELETE CASCADE
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_cards (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        word_id INTEGER NOT NULL UNIQUE,
        state TEXT NOT NULL,
        ease_factor REAL NOT NULL DEFAULT 2.5,
        interval_days INTEGER NOT NULL DEFAULT 0,
        repetitions INTEGER NOT NULL DEFAULT 0,
        lapses INTEGER NOT NULL DEFAULT 0,
        due_date INTEGER NOT NULL,
        last_review_date INTEGER,
        stability REAL,
        difficulty REAL,
        FOREIGN KEY (word_id) REFERENCES words (id) ON DELETE CASCADE
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS review_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        word_id INTEGER NOT NULL,
        rating INTEGER NOT NULL,
        review_time INTEGER NOT NULL,
        elapsed_days REAL NOT NULL,
        scheduled_days INTEGER NOT NULL,
        response_ms INTEGER NOT NULL
      );
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_user_cards_due ON user_cards (state, due_date);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_review_logs_time ON review_logs (review_time);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_words_freq ON words (freq);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_wordbook_words_book ON wordbook_words (wordbook_id, seq);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_wordbook_words_word ON wordbook_words (word_id);',
    );
  }

  /// v1 -> v2 无损数据库迁移：补齐 words 富词条列，新建 wordbooks / wordbook_words 表
  static Future<void> migrateV1ToV2(Database db) async {
    final tableInfo = await db.rawQuery('PRAGMA table_info(words)');
    final existingCols =
        tableInfo.map((r) => (r['name'] ?? '').toString()).toSet();

    const Map<String, String> newColumns = {
      'phonetic_uk': 'TEXT',
      'freq': 'INTEGER',
      'cefr': 'TEXT',
      'collins': 'INTEGER',
      'definitions_json': 'TEXT',
      'exchanges_json': 'TEXT',
      'derivatives_json': 'TEXT',
      'synonyms_json': 'TEXT',
      'antonyms_json': 'TEXT',
    };

    for (final entry in newColumns.entries) {
      if (!existingCols.contains(entry.key)) {
        await db.execute(
          'ALTER TABLE words ADD COLUMN ${entry.key} ${entry.value};',
        );
      }
    }

    await db.execute('''
      CREATE TABLE IF NOT EXISTS wordbooks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        group_name TEXT NOT NULL DEFAULT '核心词库',
        description TEXT,
        sort_type TEXT NOT NULL DEFAULT 'freq',
        is_custom INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS wordbook_words (
        wordbook_id INTEGER NOT NULL,
        word_id INTEGER NOT NULL,
        seq INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (wordbook_id, word_id),
        FOREIGN KEY (wordbook_id) REFERENCES wordbooks (id) ON DELETE CASCADE,
        FOREIGN KEY (word_id) REFERENCES words (id) ON DELETE CASCADE
      );
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_words_freq ON words (freq);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_wordbook_words_book ON wordbook_words (wordbook_id, seq);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_wordbook_words_word ON wordbook_words (word_id);',
    );
  }

  /// v2 -> v3 无损数据库迁移：为 user_cards 补齐 FSRS 的 stability 与 difficulty 列
  static Future<void> migrateV2ToV3(Database db) async {
    final tableInfo = await db.rawQuery('PRAGMA table_info(user_cards)');
    final existingCols =
        tableInfo.map((r) => (r['name'] ?? '').toString()).toSet();

    if (!existingCols.contains('stability')) {
      await db.execute('ALTER TABLE user_cards ADD COLUMN stability REAL;');
    }
    if (!existingCols.contains('difficulty')) {
      await db.execute('ALTER TABLE user_cards ADD COLUMN difficulty REAL;');
    }
  }

  /// 首次启动检测到 words 表为空时，自动静默导入内置词库，并幂等构建内置词书关联
  Future<int> ensureSeedData() async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      int inserted = 0;
      if (_webStore.words.isEmpty) {
        for (final word in kSeedWords) {
          if (_webStore.insertWordIgnoreDuplicate(word) > 0) {
            inserted++;
          }
        }
      }
      await _ensureBuiltinWordbooksWeb();
      await _webStore.persist();
      return inserted;
    }

    final db = await database;
    final countResult = await db.rawQuery('SELECT COUNT(*) AS cnt FROM words');
    final currentCount = Sqflite.firstIntValue(countResult) ?? 0;

    int inserted = 0;
    if (currentCount == 0) {
      await db.transaction((txn) async {
        for (final word in kSeedWords) {
          final id = await txn.insert(
            'words',
            word.toMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          if (id > 0) inserted++;
        }
      });
    }

    await _ensureBuiltinWordbooksSqlite(db);
    return inserted;
  }

  Future<void> _ensureBuiltinWordbooksWeb() async {
    final deletedCodes = await _getDeletedBuiltinCodes();
    final existingCodes = _webStore.wordbooks.map((b) => b.code).toSet();
    final now = DateTime.now().millisecondsSinceEpoch;

    for (final spec in _builtinWordbookSpecs) {
      if (existingCodes.contains(spec.code) ||
          deletedCodes.contains(spec.code)) {
        continue;
      }

      final List<int> matchedIds;
      if (spec.allowEmpty) {
        matchedIds = const [];
      } else {
        matchedIds = _webStore.words
            .where((w) =>
                w.id != null &&
                (spec.tagFilter == null || w.tags.contains(spec.tagFilter)))
            .map((w) => w.id!)
            .toList();
        if (matchedIds.isEmpty) continue;
      }

      final book = _webStore.upsertWordbook(
        Wordbook(
          code: spec.code,
          name: spec.name,
          groupName: spec.group,
          description: spec.desc,
          sortType: WordbookSortType.freq,
          isCustom: false,
          createdAt: now,
        ),
      );
      if (matchedIds.isNotEmpty) {
        _webStore.addWordsToWordbook(book.id!, matchedIds);
      }
    }
  }

  Future<void> _ensureBuiltinWordbooksSqlite(Database db) async {
    final deletedCodes = await _getDeletedBuiltinCodes();
    final existingRows = await db.query('wordbooks', columns: ['code']);
    final existingCodes =
        existingRows.map((r) => (r['code'] ?? '').toString()).toSet();

    final missingSpecs = _builtinWordbookSpecs
        .where(
          (s) =>
              !existingCodes.contains(s.code) && !deletedCodes.contains(s.code),
        )
        .toList();
    if (missingSpecs.isEmpty) return;

    final wordRows = await db.query(
      'words',
      columns: ['id', 'tags_json'],
      orderBy: 'id ASC',
    );

    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      for (final spec in missingSpecs) {
        final List<int> matchedIds = [];
        if (!spec.allowEmpty) {
          for (final row in wordRows) {
            final id = (row['id'] as num).toInt();
            final tagsRaw = (row['tags_json'] ?? '').toString();
            if (spec.tagFilter == null ||
                tagsRaw.contains('"${spec.tagFilter}"')) {
              matchedIds.add(id);
            }
          }
          if (matchedIds.isEmpty) continue;
        }

        final bookId = await txn.insert(
          'wordbooks',
          Wordbook(
            code: spec.code,
            name: spec.name,
            groupName: spec.group,
            description: spec.desc,
            sortType: WordbookSortType.freq,
            isCustom: false,
            createdAt: now,
          ).toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (bookId <= 0) continue;

        for (int i = 0; i < matchedIds.length; i++) {
          await txn.insert(
            'wordbook_words',
            {
              'wordbook_id': bookId,
              'word_id': matchedIds[i],
              'seq': i,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }
    });
  }

  /// 获取全部词书及每本词书的词数/已斩/学习中/今日待复习统计
  Future<List<WordbookSummary>> getWordbookSummaries({int? endOfTodayMs}) async {
    final now = DateTime.now();
    final effectiveEnd = endOfTodayMs ??
        DateTime(now.year, now.month, now.day)
            .add(const Duration(days: 1))
            .subtract(const Duration(milliseconds: 1))
            .millisecondsSinceEpoch;

    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final existingWordIds =
          _webStore.words.map((w) => w.id).whereType<int>().toSet();
      final List<WordbookSummary> result = [];
      for (final book in _webStore.wordbooks) {
        final linked = (_webStore.wordbookWordIds[book.id] ?? const [])
            .where(existingWordIds.contains)
            .toList();
        int mastered = 0;
        int learning = 0;
        int due = 0;
        for (final wid in linked) {
          final c = _webStore.cardsByWordId[wid];
          if (c == null || c.state == CardState.newCard) continue;
          if (c.state == CardState.mastered) {
            mastered++;
          } else {
            learning++;
            if (c.dueDate <= effectiveEnd) {
              due++;
            }
          }
        }
        result.add(
          WordbookSummary(
            wordbook: book,
            totalWords: linked.length,
            masteredWords: mastered,
            learningWords: learning,
            dueReviewWords: due,
          ),
        );
      }
      return result;
    }

    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT
        wb.*,
        COUNT(ww.word_id) AS total_words,
        SUM(CASE WHEN uc.state = ? THEN 1 ELSE 0 END) AS mastered_words,
        SUM(CASE WHEN uc.state IN (?, ?) THEN 1 ELSE 0 END) AS learning_words,
        SUM(CASE WHEN uc.state IN (?, ?) AND uc.due_date <= ? THEN 1 ELSE 0 END) AS due_review_words
      FROM wordbooks wb
      LEFT JOIN wordbook_words ww ON wb.id = ww.wordbook_id
      LEFT JOIN user_cards uc ON ww.word_id = uc.word_id
      GROUP BY wb.id
      ORDER BY wb.is_custom ASC, wb.id ASC
      ''',
      [
        CardState.mastered,
        CardState.learning,
        CardState.review,
        CardState.learning,
        CardState.review,
        effectiveEnd,
      ],
    );

    return rows.map((row) {
      return WordbookSummary(
        wordbook: Wordbook.fromMap(row),
        totalWords: (row['total_words'] as num?)?.toInt() ?? 0,
        masteredWords: (row['mastered_words'] as num?)?.toInt() ?? 0,
        learningWords: (row['learning_words'] as num?)?.toInt() ?? 0,
        dueReviewWords: (row['due_review_words'] as num?)?.toInt() ?? 0,
      );
    }).toList();
  }

  Future<Wordbook?> getWordbookById(int id) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      return _webStore.wordbooks.where((b) => b.id == id).firstOrNull;
    }

    final db = await database;
    final rows = await db.query(
      'wordbooks',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Wordbook.fromMap(rows.first);
  }

  /// 创建自定义词书
  Future<Wordbook> createCustomWordbook({
    required String name,
    String groupName = '自定义词本',
    String? description,
    String sortType = WordbookSortType.order,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final cleanName = name.trim().isEmpty ? '未命名词本' : name.trim();
    final code = 'custom_${now}_${cleanName.hashCode.abs()}';
    final book = Wordbook(
      code: code,
      name: cleanName,
      groupName: groupName,
      description: description,
      sortType: sortType,
      isCustom: true,
      createdAt: now,
    );

    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final saved = _webStore.upsertWordbook(book);
      await _webStore.persist();
      return saved;
    }

    final db = await database;
    final id = await db.insert('wordbooks', book.toMap());
    return book.copyWith(id: id);
  }

  /// 删除词库（支持删除任意词库，并一并清理仅属于该词库的孤立单词及其学习进度与日志）
  Future<int> deleteWordbook(int wordbookId) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final target =
          _webStore.wordbooks.where((b) => b.id == wordbookId).firstOrNull;
      if (target == null) return 0;
      if (!target.isCustom) {
        await _recordDeletedBuiltinCode(target.code);
      }
      final removedOrphans = _webStore.deleteWordbookWithOrphans(wordbookId);
      await _webStore.persist();
      return removedOrphans;
    }

    final db = await database;
    String? builtinCodeToRecord;
    int removedOrphans = 0;

    await db.transaction((txn) async {
      final bookRows = await txn.query(
        'wordbooks',
        columns: ['code', 'is_custom'],
        where: 'id = ?',
        whereArgs: [wordbookId],
        limit: 1,
      );
      if (bookRows.isEmpty) return;

      final isCustom = ((bookRows.first['is_custom'] as num?)?.toInt() ?? 0) != 0;
      if (!isCustom) {
        builtinCodeToRecord = (bookRows.first['code'] ?? '').toString();
      }

      // 1. 找出仅属于当前词库、未关联到其他词库的孤立单词
      final orphanRows = await txn.rawQuery(
        '''
        SELECT ww.word_id
        FROM wordbook_words ww
        WHERE ww.wordbook_id = ?
          AND NOT EXISTS (
            SELECT 1 FROM wordbook_words other
            WHERE other.word_id = ww.word_id AND other.wordbook_id != ?
          )
        ''',
        [wordbookId, wordbookId],
      );
      final orphanIds =
          orphanRows.map((r) => (r['word_id'] as num).toInt()).toList();

      // 2. 删除词书记录（ON DELETE CASCADE 自动清理 wordbook_words）
      await txn.delete('wordbooks', where: 'id = ?', whereArgs: [wordbookId]);

      // 3. 清理孤立单词及其 user_cards（级联）与 review_logs
      if (orphanIds.isNotEmpty) {
        final placeholders = List.filled(orphanIds.length, '?').join(',');
        await txn.delete(
          'review_logs',
          where: 'word_id IN ($placeholders)',
          whereArgs: orphanIds,
        );
        await txn.delete(
          'words',
          where: 'id IN ($placeholders)',
          whereArgs: orphanIds,
        );
        removedOrphans = orphanIds.length;
      }
    });

    if (builtinCodeToRecord != null && builtinCodeToRecord!.isNotEmpty) {
      await _recordDeletedBuiltinCode(builtinCodeToRecord!);
    }
    return removedOrphans;
  }

  /// 兼容旧调用：删除词书并清理孤立词条
  Future<void> deleteCustomWordbook(int wordbookId) async {
    await deleteWordbook(wordbookId);
  }

  /// 更新单个单词的拼写、音标、词性、释义、例句等字段
  Future<Word> updateWord(Word updated) async {
    final id = updated.id;
    if (id == null) {
      throw const FormatException('无法更新缺少 ID 的单词');
    }
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      _webStore.updateWord(updated);
      await _webStore.persist();
      return updated;
    }

    final db = await database;
    final trimmedSpelling = updated.spelling.trim();
    final dup = await db.query(
      'words',
      columns: ['id'],
      where: 'LOWER(spelling) = LOWER(?) AND id != ?',
      whereArgs: [trimmedSpelling, id],
      limit: 1,
    );
    if (dup.isNotEmpty) {
      throw FormatException('词库中已存在拼写为 "$trimmedSpelling" 的单词');
    }

    final map = updated.toMap()..remove('id');
    await db.update('words', map, where: 'id = ?', whereArgs: [id]);
    return updated;
  }

  /// 删除单个单词（同步级联清理 wordbook_words、user_cards 与 review_logs）
  Future<void> deleteWord(int wordId) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      _webStore.deleteWord(wordId);
      await _webStore.persist();
      return;
    }

    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('review_logs', where: 'word_id = ?', whereArgs: [wordId]);
      await txn.delete('words', where: 'id = ?', whereArgs: [wordId]);
    });
  }

  /// 获取今天刚学过/复习过的 word_id 列表（用于自由巩固复习模式）
  Future<List<int>> getTodayReviewedWordIds(
    int startOfTodayMs, {
    int? wordbookId,
  }) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final Set<int?> allowed = wordbookId == null
          ? _webStore.words.map((w) => w.id).toSet()
          : (_webStore.wordbookWordIds[wordbookId] ?? const []).toSet();
      final seen = <int>{};
      final result = <int>[];
      final sortedLogs = _webStore.logs
          .where(
            (l) =>
                l.reviewTime >= startOfTodayMs && allowed.contains(l.wordId),
          )
          .toList()
        ..sort((a, b) => b.reviewTime.compareTo(a.reviewTime));
      for (final log in sortedLogs) {
        if (seen.add(log.wordId)) {
          result.add(log.wordId);
        }
      }
      return result;
    }

    final db = await database;
    if (wordbookId != null) {
      final rows = await db.rawQuery(
        '''
        SELECT rl.word_id, MAX(rl.review_time) AS latest_time
        FROM review_logs rl
        INNER JOIN wordbook_words ww ON ww.word_id = rl.word_id
        INNER JOIN words w ON w.id = rl.word_id
        WHERE ww.wordbook_id = ? AND rl.review_time >= ?
        GROUP BY rl.word_id
        ORDER BY latest_time DESC
        ''',
        [wordbookId, startOfTodayMs],
      );
      return rows.map((r) => (r['word_id'] as num).toInt()).toList();
    }

    final rows = await db.rawQuery(
      '''
      SELECT rl.word_id, MAX(rl.review_time) AS latest_time
      FROM review_logs rl
      INNER JOIN words w ON w.id = rl.word_id
      WHERE rl.review_time >= ?
      GROUP BY rl.word_id
      ORDER BY latest_time DESC
      ''',
      [startOfTodayMs],
    );
    return rows.map((r) => (r['word_id'] as num).toInt()).toList();
  }

  /// 获取未来指定时间窗口内到期的复习词 ID（如未来 3 天内到期的词，用于自由巩固复习）
  Future<List<int>> getUpcomingDueWordIds(
    int upToMs, {
    int? wordbookId,
  }) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final Set<int?> allowed = wordbookId == null
          ? _webStore.words.map((w) => w.id).toSet()
          : (_webStore.wordbookWordIds[wordbookId] ?? const []).toSet();
      final cards = _webStore.cardsByWordId.values
          .where(
            (c) =>
                allowed.contains(c.wordId) &&
                (c.state == CardState.learning || c.state == CardState.review) &&
                c.dueDate <= upToMs,
          )
          .toList()
        ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
      return cards.map((c) => c.wordId).toList();
    }

    final db = await database;
    if (wordbookId != null) {
      final rows = await db.rawQuery(
        '''
        SELECT uc.word_id
        FROM user_cards uc
        INNER JOIN wordbook_words ww ON ww.word_id = uc.word_id
        WHERE ww.wordbook_id = ?
          AND uc.state IN (?, ?)
          AND uc.due_date <= ?
        ORDER BY uc.due_date ASC
        ''',
        [wordbookId, CardState.learning, CardState.review, upToMs],
      );
      return rows.map((r) => (r['word_id'] as num).toInt()).toList();
    }

    final rows = await db.rawQuery(
      '''
      SELECT uc.word_id
      FROM user_cards uc
      INNER JOIN words w ON w.id = uc.word_id
      WHERE uc.state IN (?, ?) AND uc.due_date <= ?
      ORDER BY uc.due_date ASC
      ''',
      [CardState.learning, CardState.review, upToMs],
    );
    return rows.map((r) => (r['word_id'] as num).toInt()).toList();
  }

  Future<void> updateWordbookSortType(int wordbookId, String sortType) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      _webStore.updateWordbookSortType(wordbookId, sortType);
      await _webStore.persist();
      return;
    }

    final db = await database;
    await db.update(
      'wordbooks',
      {'sort_type': sortType},
      where: 'id = ?',
      whereArgs: [wordbookId],
    );
  }

  Future<int> addWordsToWordbook(int wordbookId, List<int> wordIds) async {
    if (wordIds.isEmpty) return 0;
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final before = (_webStore.wordbookWordIds[wordbookId] ?? const []).length;
      _webStore.addWordsToWordbook(wordbookId, wordIds);
      final after = (_webStore.wordbookWordIds[wordbookId] ?? const []).length;
      await _webStore.persist();
      return after - before;
    }

    final db = await database;
    int added = 0;
    await db.transaction((txn) async {
      final maxSeqRows = await txn.rawQuery(
        'SELECT COALESCE(MAX(seq), -1) AS max_seq FROM wordbook_words WHERE wordbook_id = ?',
        [wordbookId],
      );
      int nextSeq =
          ((maxSeqRows.first['max_seq'] as num?)?.toInt() ?? -1) + 1;
      for (final wid in wordIds) {
        final res = await txn.insert(
          'wordbook_words',
          {
            'wordbook_id': wordbookId,
            'word_id': wid,
            'seq': nextSeq,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (res > 0) {
          added++;
          nextSeq++;
        }
      }
    });
    return added;
  }

  Future<Word?> getWordById(int id) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      return _webStore.words.where((w) => w.id == id).firstOrNull;
    }

    final db = await database;
    final rows = await db.query(
      'words',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Word.fromMap(rows.first);
  }

  Future<Map<int, Word>> getWordsByIds(List<int> ids) async {
    if (ids.isEmpty) return {};
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final idSet = ids.toSet();
      return {
        for (final w in _webStore.words)
          if (w.id != null && idSet.contains(w.id)) w.id!: w,
      };
    }

    final db = await database;
    final placeholders = List.filled(ids.length, '?').join(',');
    final rows = await db.rawQuery(
      'SELECT * FROM words WHERE id IN ($placeholders)',
      ids,
    );
    final Map<int, Word> result = {};
    for (final row in rows) {
      final w = Word.fromMap(row);
      if (w.id != null) {
        result[w.id!] = w;
      }
    }
    return result;
  }

  Future<UserCard?> getUserCardByWordId(int wordId) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      return _webStore.cardsByWordId[wordId];
    }

    final db = await database;
    final rows = await db.query(
      'user_cards',
      where: 'word_id = ?',
      whereArgs: [wordId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return UserCard.fromMap(rows.first);
  }

  Future<Map<int, UserCard>> getUserCardsByWordIds(List<int> wordIds) async {
    if (wordIds.isEmpty) return {};
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final Map<int, UserCard> map = {};
      for (final id in wordIds) {
        final c = _webStore.cardsByWordId[id];
        if (c != null) map[id] = c;
      }
      return map;
    }

    final db = await database;
    final placeholders = List.filled(wordIds.length, '?').join(',');
    final rows = await db.rawQuery(
      'SELECT * FROM user_cards WHERE word_id IN ($placeholders)',
      wordIds,
    );
    final Map<int, UserCard> result = {};
    for (final row in rows) {
      final card = UserCard.fromMap(row);
      result[card.wordId] = card;
    }
    return result;
  }

  /// 获取今日到期需复习的 word_id 列表（排除 mastered，可按词书筛选）
  Future<List<int>> getDueReviewWordIds(
    int endOfTodayMs, {
    int? wordbookId,
  }) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final Set<int?> allowedWordIds = wordbookId == null
          ? _webStore.words.map((w) => w.id).toSet()
          : (_webStore.wordbookWordIds[wordbookId] ?? const []).toSet();
      final dueCards = _webStore.cardsByWordId.values
          .where(
            (c) =>
                allowedWordIds.contains(c.wordId) &&
                c.state != CardState.mastered &&
                c.state != CardState.newCard &&
                c.dueDate <= endOfTodayMs,
          )
          .toList()
        ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
      return dueCards.map((c) => c.wordId).toList();
    }

    final db = await database;
    if (wordbookId != null) {
      final rows = await db.rawQuery(
        '''
        SELECT uc.word_id
        FROM user_cards uc
        INNER JOIN wordbook_words ww ON ww.word_id = uc.word_id
        WHERE ww.wordbook_id = ?
          AND uc.state != ?
          AND uc.state != ?
          AND uc.due_date <= ?
        ORDER BY uc.due_date ASC
        ''',
        [wordbookId, CardState.mastered, CardState.newCard, endOfTodayMs],
      );
      return rows.map((r) => (r['word_id'] as num).toInt()).toList();
    }

    final rows = await db.rawQuery(
      '''
      SELECT uc.word_id
      FROM user_cards uc
      INNER JOIN words w ON w.id = uc.word_id
      WHERE uc.state != ? AND uc.state != ? AND uc.due_date <= ?
      ORDER BY uc.due_date ASC
      ''',
      [CardState.mastered, CardState.newCard, endOfTodayMs],
    );
    return rows.map((r) => (r['word_id'] as num).toInt()).toList();
  }

  /// 获取尚未加入 user_cards（或处于 new 状态）的新词 ID 列表（支持词书与词频/原序/字母排序）
  Future<List<int>> getNewWordIds(
    int limit, {
    int? wordbookId,
    String sortType = WordbookSortType.freq,
  }) async {
    if (limit <= 0) return [];
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final Map<int, int> seqMap = {};
      List<Word> candidates;
      if (wordbookId != null) {
        final linked = _webStore.wordbookWordIds[wordbookId] ?? const [];
        for (int i = 0; i < linked.length; i++) {
          seqMap[linked[i]] = i;
        }
        final linkedSet = linked.toSet();
        candidates = _webStore.words
            .where((w) => w.id != null && linkedSet.contains(w.id))
            .toList();
      } else {
        candidates = List<Word>.from(_webStore.words);
      }

      candidates = candidates.where((w) {
        if (w.id == null) return false;
        final c = _webStore.cardsByWordId[w.id!];
        return c == null || c.state == CardState.newCard;
      }).toList();

      if (sortType == WordbookSortType.random) {
        candidates.shuffle();
      } else {
        candidates.sort((a, b) {
          if (sortType == WordbookSortType.freq) {
            final fa = a.freq ?? 1 << 30;
            final fb = b.freq ?? 1 << 30;
            final cmp = fa.compareTo(fb);
            if (cmp != 0) return cmp;
          } else if (sortType == WordbookSortType.alpha) {
            return a.spelling.toLowerCase().compareTo(b.spelling.toLowerCase());
          }
          if (wordbookId != null) {
            final sa = seqMap[a.id!] ?? 0;
            final sb = seqMap[b.id!] ?? 0;
            if (sa != sb) return sa.compareTo(sb);
          }
          return (a.id ?? 0).compareTo(b.id ?? 0);
        });
      }

      return candidates.take(limit).map((w) => w.id!).toList();
    }

    final db = await database;
    final String orderClause = switch (sortType) {
      WordbookSortType.random => 'RANDOM()',
      WordbookSortType.alpha => 'LOWER(w.spelling) ASC, w.id ASC',
      WordbookSortType.order =>
        wordbookId != null ? 'ww.seq ASC, w.id ASC' : 'w.id ASC',
      _ =>
        'CASE WHEN w.freq IS NULL THEN 1 ELSE 0 END ASC, w.freq ASC, ${wordbookId != null ? 'ww.seq ASC, ' : ''}w.id ASC',
    };

    if (wordbookId != null) {
      final rows = await db.rawQuery(
        '''
        SELECT w.id
        FROM words w
        INNER JOIN wordbook_words ww ON ww.word_id = w.id
        LEFT JOIN user_cards uc ON w.id = uc.word_id
        WHERE ww.wordbook_id = ?
          AND (uc.id IS NULL OR uc.state = ?)
        ORDER BY $orderClause
        LIMIT ?
        ''',
        [wordbookId, CardState.newCard, limit],
      );
      return rows.map((r) => (r['id'] as num).toInt()).toList();
    }

    final rows = await db.rawQuery(
      '''
      SELECT w.id
      FROM words w
      LEFT JOIN user_cards uc ON w.id = uc.word_id
      WHERE uc.id IS NULL OR uc.state = ?
      ORDER BY $orderClause
      LIMIT ?
      ''',
      [CardState.newCard, limit],
    );
    return rows.map((r) => (r['id'] as num).toInt()).toList();
  }

  /// 获取今日已学习的新词数量
  Future<int> getTodayLearnedNewWordsCount(int startOfTodayMs) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final Map<int, int> minReviewByWord = {};
      for (final log in _webStore.logs) {
        final prev = minReviewByWord[log.wordId];
        if (prev == null || log.reviewTime < prev) {
          minReviewByWord[log.wordId] = log.reviewTime;
        }
      }
      return minReviewByWord.values.where((t) => t >= startOfTodayMs).length;
    }

    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT COUNT(*) AS cnt
      FROM (
        SELECT word_id, MIN(review_time) AS first_review
        FROM review_logs
        GROUP BY word_id
        HAVING first_review >= ?
      )
      ''',
      [startOfTodayMs],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  /// 实时落盘事务：同时更新 user_cards 并写入 review_logs
  Future<(UserCard, int)> saveReviewTransaction({
    required UserCard updatedCard,
    required ReviewLog log,
  }) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final persisted = _webStore.upsertCard(updatedCard);
      final logId = _webStore.insertLog(log);
      await _webStore.persist();
      return (persisted, logId);
    }

    final db = await database;
    late UserCard persistedCard;
    late int logId;

    await db.transaction((txn) async {
      final existing = await txn.query(
        'user_cards',
        columns: ['id'],
        where: 'word_id = ?',
        whereArgs: [updatedCard.wordId],
        limit: 1,
      );

      if (existing.isEmpty) {
        final map = updatedCard.toMap()..remove('id');
        final newCardId = await txn.insert('user_cards', map);
        persistedCard = updatedCard.copyWith(id: newCardId);
      } else {
        final existingId = (existing.first['id'] as num).toInt();
        final map = updatedCard.toMap()..['id'] = existingId;
        await txn.update(
          'user_cards',
          map,
          where: 'id = ?',
          whereArgs: [existingId],
        );
        persistedCard = updatedCard.copyWith(id: existingId);
      }

      final logMap = log.toMap()..remove('id');
      logId = await txn.insert('review_logs', logMap);
    });

    return (persistedCard, logId);
  }

  /// 斩词操作：直接标记为 mastered
  Future<UserCard> markWordMastered(int wordId, int nowMs) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final prev = _webStore.cardsByWordId[wordId];
      final card = prev != null
          ? prev.copyWith(state: CardState.mastered, lastReviewDate: nowMs)
          : UserCard(
              wordId: wordId,
              state: CardState.mastered,
              easeFactor: 2.5,
              intervalDays: 3650,
              repetitions: 1,
              lapses: 0,
              dueDate: nowMs + 3650 * 86400000,
              lastReviewDate: nowMs,
            );
      final saved = _webStore.upsertCard(card);
      await _webStore.persist();
      return saved;
    }

    final db = await database;
    late UserCard persistedCard;

    await db.transaction((txn) async {
      final existing = await txn.query(
        'user_cards',
        where: 'word_id = ?',
        whereArgs: [wordId],
        limit: 1,
      );

      if (existing.isEmpty) {
        final card = UserCard(
          wordId: wordId,
          state: CardState.mastered,
          easeFactor: 2.5,
          intervalDays: 3650,
          repetitions: 1,
          lapses: 0,
          dueDate: nowMs + 3650 * 86400000,
          lastReviewDate: nowMs,
        );
        final id = await txn.insert('user_cards', card.toMap());
        persistedCard = card.copyWith(id: id);
      } else {
        final prev = UserCard.fromMap(existing.first);
        final updated = prev.copyWith(
          state: CardState.mastered,
          lastReviewDate: nowMs,
        );
        await txn.update(
          'user_cards',
          updated.toMap(),
          where: 'id = ?',
          whereArgs: [prev.id],
        );
        persistedCard = updated;
      }
    });

    return persistedCard;
  }

  /// 撤销回滚事务
  Future<void> rollbackOperation({
    required int wordId,
    required UserCard? previousCard,
    int? reviewLogIdToDelete,
  }) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      if (reviewLogIdToDelete != null) {
        _webStore.logs.removeWhere((l) => l.id == reviewLogIdToDelete);
      }
      if (previousCard == null) {
        _webStore.cardsByWordId.remove(wordId);
      } else {
        _webStore.upsertCard(previousCard);
      }
      await _webStore.persist();
      return;
    }

    final db = await database;
    await db.transaction((txn) async {
      if (reviewLogIdToDelete != null) {
        await txn.delete(
          'review_logs',
          where: 'id = ?',
          whereArgs: [reviewLogIdToDelete],
        );
      }

      if (previousCard == null) {
        await txn.delete(
          'user_cards',
          where: 'word_id = ?',
          whereArgs: [wordId],
        );
      } else {
        final existing = await txn.query(
          'user_cards',
          columns: ['id'],
          where: 'word_id = ?',
          whereArgs: [wordId],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert('user_cards', previousCard.toMap());
        } else {
          final existingId = (existing.first['id'] as num).toInt();
          final map = previousCard.toMap()..['id'] = existingId;
          await txn.update(
            'user_cards',
            map,
            where: 'id = ?',
            whereArgs: [existingId],
          );
        }
      }
    });
  }

  /// 词库页搜索与状态筛选（支持按词书筛选）
  Future<List<WordWithCard>> searchWordsWithStatus({
    String query = '',
    String? stateFilter,
    int? wordbookId,
  }) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final q = query.trim().toLowerCase();
      final Set<int>? bookWordSet = wordbookId != null
          ? (_webStore.wordbookWordIds[wordbookId] ?? const []).toSet()
          : null;
      final items = _webStore.words.reversed
          .where((w) => bookWordSet == null || bookWordSet.contains(w.id))
          .map((w) => WordWithCard(word: w, card: _webStore.cardsByWordId[w.id]))
          .where((item) {
        if (q.isNotEmpty) {
          final hitSpelling = item.word.spelling.toLowerCase().contains(q);
          final hitMeaning = item.word.meaning.toLowerCase().contains(q);
          final hitTag =
              item.word.tags.any((t) => t.toLowerCase().contains(q));
          if (!hitSpelling && !hitMeaning && !hitTag) return false;
        }
        if (stateFilter != null &&
            stateFilter.isNotEmpty &&
            stateFilter != 'all') {
          if (item.effectiveState != stateFilter) return false;
        }
        return true;
      }).toList();
      return items;
    }

    final db = await database;
    final trimmed = query.trim();
    final List<Object?> args = [];
    final StringBuffer sql = StringBuffer('''
      SELECT
        w.id AS w_id,
        w.spelling,
        w.phonetic,
        w.phonetic_uk,
        w.meaning,
        w.part_of_speech,
        w.examples_json,
        w.etymology,
        w.tags_json,
        w.audio_url,
        w.freq,
        w.cefr,
        w.collins,
        w.definitions_json,
        w.exchanges_json,
        w.derivatives_json,
        w.synonyms_json,
        w.antonyms_json,
        uc.id AS uc_id,
        uc.state AS uc_state,
        uc.ease_factor,
        uc.interval_days,
        uc.repetitions,
        uc.lapses,
        uc.due_date,
        uc.last_review_date,
        uc.stability,
        uc.difficulty
      FROM words w
    ''');

    if (wordbookId != null) {
      sql.write(' INNER JOIN wordbook_words ww ON ww.word_id = w.id');
    }
    sql.write(' LEFT JOIN user_cards uc ON w.id = uc.word_id WHERE 1 = 1');

    if (wordbookId != null) {
      sql.write(' AND ww.wordbook_id = ?');
      args.add(wordbookId);
    }

    if (trimmed.isNotEmpty) {
      sql.write(
        ' AND (w.spelling LIKE ? OR w.meaning LIKE ? OR w.tags_json LIKE ?)',
      );
      final pattern = '%$trimmed%';
      args.addAll([pattern, pattern, pattern]);
    }

    if (stateFilter != null && stateFilter.isNotEmpty && stateFilter != 'all') {
      if (stateFilter == CardState.newCard) {
        sql.write(' AND (uc.id IS NULL OR uc.state = ?)');
        args.add(CardState.newCard);
      } else {
        sql.write(' AND uc.state = ?');
        args.add(stateFilter);
      }
    }

    sql.write(wordbookId != null ? ' ORDER BY ww.seq ASC, w.id DESC' : ' ORDER BY w.id DESC');

    final rows = await db.rawQuery(sql.toString(), args);
    return rows.map((row) {
      final word = Word.fromMap({
        'id': row['w_id'],
        'spelling': row['spelling'],
        'phonetic': row['phonetic'],
        'phonetic_uk': row['phonetic_uk'],
        'meaning': row['meaning'],
        'part_of_speech': row['part_of_speech'],
        'examples_json': row['examples_json'],
        'etymology': row['etymology'],
        'tags_json': row['tags_json'],
        'audio_url': row['audio_url'],
        'freq': row['freq'],
        'cefr': row['cefr'],
        'collins': row['collins'],
        'definitions_json': row['definitions_json'],
        'exchanges_json': row['exchanges_json'],
        'derivatives_json': row['derivatives_json'],
        'synonyms_json': row['synonyms_json'],
        'antonyms_json': row['antonyms_json'],
      });

      UserCard? card;
      if (row['uc_id'] != null) {
        card = UserCard.fromMap({
          'id': row['uc_id'],
          'word_id': row['w_id'],
          'state': row['uc_state'],
          'ease_factor': row['ease_factor'],
          'interval_days': row['interval_days'],
          'repetitions': row['repetitions'],
          'lapses': row['lapses'],
          'due_date': row['due_date'],
          'last_review_date': row['last_review_date'],
          'stability': row['stability'],
          'difficulty': row['difficulty'],
        });
      }

      return WordWithCard(word: word, card: card);
    }).toList();
  }

  /// 手动添加单个词条（可选自动关联到指定词书）
  Future<int> insertWord(Word word, {int? wordbookId}) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final id = _webStore.upsertWord(word);
      if (wordbookId != null) {
        _webStore.addWordsToWordbook(wordbookId, [id]);
      }
      await _webStore.persist();
      return id;
    }

    final db = await database;
    final id = await db.insert(
      'words',
      word.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (wordbookId != null && id > 0) {
      await addWordsToWordbook(wordbookId, [id]);
    }
    return id;
  }

  /// 重置已斩词条回学习队列
  Future<void> resetWordProgress(int wordId) async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      _webStore.cardsByWordId.remove(wordId);
      await _webStore.persist();
      return;
    }

    final db = await database;
    await db.delete('user_cards', where: 'word_id = ?', whereArgs: [wordId]);
  }

  /// 获取数据统计全量概览（统一按逻辑学习日换日起点 rolloverHour 计算）
  Future<StatsOverview> getStatsOverview({
    DateTime? nowOverride,
    int rolloverHour = 4,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final logicalToday = getLogicalStudyDate(now, rolloverHour: rolloverHour);
    final todayStart = getLogicalDayStart(now, rolloverHour: rolloverHour);
    final todayEnd = getLogicalDayEnd(now, rolloverHour: rolloverHour);
    final seventhDayEnd = todayStart
        .add(const Duration(days: 7))
        .subtract(const Duration(milliseconds: 1));
    final start365 = todayStart.subtract(const Duration(days: 365));

    int totalWords;
    int masteredWords;
    int learningAndReviewWords;
    double averageStability = 3.0;
    List<Map<String, dynamic>> todayLogs;
    List<int> logTimestamps;
    List<int> dueTimestamps;

    if (_useWebStore) {
      await _webStore.ensureLoaded();
      totalWords = _webStore.words.length;
      masteredWords = _webStore.cardsByWordId.values
          .where((c) => c.state == CardState.mastered)
          .length;
      final activeCards = _webStore.cardsByWordId.values
          .where(
            (c) =>
                c.state == CardState.learning || c.state == CardState.review,
          )
          .toList();
      learningAndReviewWords = activeCards.length;
      if (activeCards.isNotEmpty) {
        final sumS = activeCards.fold<double>(
          0.0,
          (acc, c) => acc + c.effectiveStability,
        );
        averageStability = sumS / activeCards.length;
      }
      todayLogs = _webStore.logs
          .where(
            (l) =>
                l.reviewTime >= todayStart.millisecondsSinceEpoch &&
                l.reviewTime <= todayEnd.millisecondsSinceEpoch,
          )
          .map((l) => {'word_id': l.wordId, 'rating': l.rating})
          .toList();
      logTimestamps = _webStore.logs
          .where((l) => l.reviewTime >= start365.millisecondsSinceEpoch)
          .map((l) => l.reviewTime)
          .toList();
      dueTimestamps = _webStore.cardsByWordId.values
          .where(
            (c) =>
                (c.state == CardState.learning ||
                    c.state == CardState.review) &&
                c.dueDate <= seventhDayEnd.millisecondsSinceEpoch,
          )
          .map((c) => c.dueDate)
          .toList();
    } else {
      final db = await database;
      totalWords = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM words'),
          ) ??
          0;
      masteredWords = Sqflite.firstIntValue(
            await db.rawQuery(
              'SELECT COUNT(*) FROM user_cards WHERE state = ?',
              [CardState.mastered],
            ),
          ) ??
          0;
      learningAndReviewWords = Sqflite.firstIntValue(
            await db.rawQuery(
              'SELECT COUNT(*) FROM user_cards WHERE state IN (?, ?)',
              [CardState.learning, CardState.review],
            ),
          ) ??
          0;
      final avgRows = await db.rawQuery(
        '''
        SELECT AVG(COALESCE(stability, CASE WHEN interval_days > 0 THEN interval_days ELSE 1.0 END)) AS avg_s
        FROM user_cards
        WHERE state IN (?, ?)
        ''',
        [CardState.learning, CardState.review],
      );
      final rawAvg = avgRows.first['avg_s'];
      if (rawAvg is num && rawAvg > 0) {
        averageStability = rawAvg.toDouble();
      }

      todayLogs = await db.query(
        'review_logs',
        columns: ['word_id', 'rating'],
        where: 'review_time >= ? AND review_time <= ?',
        whereArgs: [
          todayStart.millisecondsSinceEpoch,
          todayEnd.millisecondsSinceEpoch,
        ],
      );

      final logRows = await db.query(
        'review_logs',
        columns: ['review_time'],
        where: 'review_time >= ?',
        whereArgs: [start365.millisecondsSinceEpoch],
      );
      logTimestamps =
          logRows.map((r) => (r['review_time'] as num).toInt()).toList();

      final dueRows = await db.rawQuery(
        '''
        SELECT due_date
        FROM user_cards
        WHERE state IN (?, ?) AND due_date <= ?
        ''',
        [
          CardState.learning,
          CardState.review,
          seventhDayEnd.millisecondsSinceEpoch,
        ],
      );
      dueTimestamps =
          dueRows.map((r) => (r['due_date'] as num).toInt()).toList();
    }

    final int todayReviewedCount = todayLogs.length;
    final Set<int> uniqueWordIds = {};
    int passCount = 0;
    for (final row in todayLogs) {
      uniqueWordIds.add((row['word_id'] as num).toInt());
      final rating = (row['rating'] as num).toInt();
      if (rating >= 2) {
        passCount++;
      }
    }
    final double todayRetentionRate =
        todayReviewedCount == 0 ? 1.0 : passCount / todayReviewedCount;

    final Map<String, int> dailyCounts = {};
    for (final ts in logTimestamps) {
      final dt = DateTime.fromMillisecondsSinceEpoch(ts);
      final key = formatLogicalStudyDateKey(dt, rolloverHour: rolloverHour);
      dailyCounts[key] = (dailyCounts[key] ?? 0) + 1;
    }

    final Map<String, int> heatmap90 = {};
    for (int i = 89; i >= 0; i--) {
      final d = logicalToday.subtract(Duration(days: i));
      final key = formatDateKey(d);
      heatmap90[key] = dailyCounts[key] ?? 0;
    }

    int streak = 0;
    DateTime cursor = logicalToday;
    if ((dailyCounts[formatDateKey(cursor)] ?? 0) == 0) {
      cursor = logicalToday.subtract(const Duration(days: 1));
    }
    while ((dailyCounts[formatDateKey(cursor)] ?? 0) > 0) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }

    final List<int> forecast = List<int>.filled(7, 0);
    for (final dueMs in dueTimestamps) {
      if (dueMs <= todayEnd.millisecondsSinceEpoch) {
        forecast[0]++;
      } else {
        final dueDate = DateTime.fromMillisecondsSinceEpoch(dueMs);
        final dueLogicalDay =
            getLogicalStudyDate(dueDate, rolloverHour: rolloverHour);
        final diffDays = dueLogicalDay.difference(logicalToday).inDays;
        if (diffDays >= 0 && diffDays < 7) {
          forecast[diffDays]++;
        }
      }
    }

    return StatsOverview(
      todayReviewedCount: todayReviewedCount,
      todayUniqueWords: uniqueWordIds.length,
      todayRetentionRate: todayRetentionRate,
      streakDays: streak,
      totalWords: totalWords,
      masteredWords: masteredWords,
      learningAndReviewWords: learningAndReviewWords,
      heatmap90Days: heatmap90,
      next7DaysForecast: forecast,
      averageStability: averageStability,
    );
  }

  /// 多格式词库文件导入：原生支持 Word (.docx/.doc)、Excel (.xlsx)、TXT/TSV、Markdown (.md) 与 CSV (.csv)
  /// 可指定目标词书 [targetWordbookId]，或开启 [createWordbookFromFile] 自动按文件名建自定义词书
  Future<CsvImportResult> importDocumentBytes({
    required Uint8List bytes,
    required String fileName,
    int? targetWordbookId,
    bool createWordbookFromFile = false,
  }) async {
    final parsed = DocumentWordParser.parseBytes(
      bytes: bytes,
      fileName: fileName,
    );
    int? effectiveBookId = targetWordbookId;
    String? effectiveBookName;

    if (parsed.words.isNotEmpty &&
        effectiveBookId == null &&
        createWordbookFromFile) {
      final baseName = p.basenameWithoutExtension(fileName).trim();
      final bookName = baseName.isEmpty ? '导入词本' : baseName;
      final created = await createCustomWordbook(
        name: bookName,
        description: '从 $fileName (${parsed.detectedFormat}) 导入',
        sortType: WordbookSortType.order,
      );
      effectiveBookId = created.id;
      effectiveBookName = created.name;
    }

    return _batchInsertParsedWords(
      words: parsed.words,
      initialSkipped: parsed.skippedLines,
      detectedFormat: parsed.detectedFormat,
      targetWordbookId: effectiveBookId,
      targetWordbookName: effectiveBookName,
    );
  }

  /// 自由文本粘贴导入（直接从 Word / PDF / 网页复制整段单词表一键入库）
  Future<CsvImportResult> importFreeformText(
    String rawText, {
    String fileNameHint = 'paste.txt',
    int? targetWordbookId,
    String? createWordbookName,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(rawText));
    final parsed = DocumentWordParser.parseBytes(
      bytes: bytes,
      fileName: fileNameHint,
    );

    int? effectiveBookId = targetWordbookId;
    String? effectiveBookName;
    if (parsed.words.isNotEmpty &&
        effectiveBookId == null &&
        createWordbookName != null &&
        createWordbookName.trim().isNotEmpty) {
      final created = await createCustomWordbook(
        name: createWordbookName.trim(),
        description: '通过粘贴文本导入',
        sortType: WordbookSortType.order,
      );
      effectiveBookId = created.id;
      effectiveBookName = created.name;
    }

    return _batchInsertParsedWords(
      words: parsed.words,
      initialSkipped: parsed.skippedLines,
      detectedFormat: parsed.detectedFormat,
      targetWordbookId: effectiveBookId,
      targetWordbookName: effectiveBookName,
    );
  }

  /// 兼容原有 CSV 字符串批量导入接口
  Future<CsvImportResult> importCsvContent(
    String csvContent, {
    int? targetWordbookId,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(csvContent));
    return importDocumentBytes(
      bytes: bytes,
      fileName: 'import.csv',
      targetWordbookId: targetWordbookId,
    );
  }

  Future<CsvImportResult> _batchInsertParsedWords({
    required List<Word> words,
    required int initialSkipped,
    required String detectedFormat,
    int? targetWordbookId,
    String? targetWordbookName,
  }) async {
    if (words.isEmpty) {
      return CsvImportResult(
        inserted: 0,
        skipped: initialSkipped,
        detectedFormat: detectedFormat,
        targetWordbookId: targetWordbookId,
        targetWordbookName: targetWordbookName,
      );
    }

    if (_useWebStore) {
      await _webStore.ensureLoaded();
      int inserted = 0;
      int updated = 0;
      int skipped = initialSkipped;
      final List<int> linkedIds = [];
      for (final word in words) {
        final existingId = _webStore.findWordIdBySpelling(word.spelling);
        if (existingId != null) {
          final idx = _webStore.words.indexWhere((w) => w.id == existingId);
          if (idx >= 0) {
            final merged = _mergeEnrichedWord(_webStore.words[idx], word);
            if (merged != null) {
              _webStore.words[idx] = merged;
              updated++;
            } else {
              skipped++;
            }
          } else {
            skipped++;
          }
          linkedIds.add(existingId);
        } else {
          final newId = _webStore.insertWordIgnoreDuplicate(word);
          if (newId > 0) {
            inserted++;
            linkedIds.add(newId);
          } else {
            skipped++;
          }
        }
      }
      int linkedCount = 0;
      if (targetWordbookId != null && linkedIds.isNotEmpty) {
        final before =
            (_webStore.wordbookWordIds[targetWordbookId] ?? const []).length;
        _webStore.addWordsToWordbook(targetWordbookId, linkedIds);
        final after =
            (_webStore.wordbookWordIds[targetWordbookId] ?? const []).length;
        linkedCount = after - before;
      }
      await _webStore.persist();
      return CsvImportResult(
        inserted: inserted,
        updated: updated,
        skipped: skipped,
        detectedFormat: detectedFormat,
        linkedToWordbook: linkedCount,
        targetWordbookId: targetWordbookId,
        targetWordbookName: targetWordbookName,
      );
    }

    final db = await database;
    int inserted = 0;
    int updated = 0;
    int skipped = initialSkipped;
    int linkedCount = 0;

    await db.transaction((txn) async {
      int nextSeq = 0;
      if (targetWordbookId != null) {
        final maxSeqRows = await txn.rawQuery(
          'SELECT COALESCE(MAX(seq), -1) AS max_seq FROM wordbook_words WHERE wordbook_id = ?',
          [targetWordbookId],
        );
        nextSeq =
            ((maxSeqRows.first['max_seq'] as num?)?.toInt() ?? -1) + 1;
      }

      for (final word in words) {
        final rowId = await txn.insert(
          'words',
          word.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        int? resolvedWordId;
        if (rowId > 0) {
          inserted++;
          resolvedWordId = rowId;
        } else {
          final existingRows = await txn.query(
            'words',
            where: 'LOWER(spelling) = LOWER(?)',
            whereArgs: [word.spelling.trim()],
            limit: 1,
          );
          if (existingRows.isNotEmpty) {
            final existingWord = Word.fromMap(existingRows.first);
            resolvedWordId = existingWord.id;
            final merged = _mergeEnrichedWord(existingWord, word);
            if (merged != null && existingWord.id != null) {
              await txn.update(
                'words',
                merged.toMap(),
                where: 'id = ?',
                whereArgs: [existingWord.id],
              );
              updated++;
            } else {
              skipped++;
            }
          } else {
            skipped++;
          }
        }

        if (targetWordbookId != null && resolvedWordId != null) {
          final linkRes = await txn.insert(
            'wordbook_words',
            {
              'wordbook_id': targetWordbookId,
              'word_id': resolvedWordId,
              'seq': nextSeq,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          if (linkRes > 0) {
            linkedCount++;
            nextSeq++;
          }
        }
      }
    });

    return CsvImportResult(
      inserted: inserted,
      updated: updated,
      skipped: skipped,
      detectedFormat: detectedFormat,
      linkedToWordbook: linkedCount,
      targetWordbookId: targetWordbookId,
      targetWordbookName: targetWordbookName,
    );
  }

  /// 将新导入单词中的富文本字段（词根词缀、派生词、词态变化、同反义词等）
  /// 补全到已存在的同名单词中；若无需更新则返回 null。
  Word? _mergeEnrichedWord(Word existing, Word incoming) {
    bool changed = false;

    String phonetic = existing.phonetic;
    if (phonetic.trim().isEmpty && incoming.phonetic.trim().isNotEmpty) {
      phonetic = incoming.phonetic.trim();
      changed = true;
    }

    String? phoneticUk = existing.phoneticUk;
    if ((phoneticUk == null || phoneticUk.trim().isEmpty) &&
        incoming.phoneticUk != null &&
        incoming.phoneticUk!.trim().isNotEmpty) {
      phoneticUk = incoming.phoneticUk!.trim();
      changed = true;
    }

    String meaning = existing.meaning;
    if (meaning.trim().isEmpty && incoming.meaning.trim().isNotEmpty) {
      meaning = incoming.meaning.trim();
      changed = true;
    }

    String partOfSpeech = existing.partOfSpeech;
    if (partOfSpeech.trim().isEmpty &&
        incoming.partOfSpeech.trim().isNotEmpty) {
      partOfSpeech = incoming.partOfSpeech.trim();
      changed = true;
    }

    List<WordExample> examples = existing.examples;
    if (examples.isEmpty && incoming.examples.isNotEmpty) {
      examples = incoming.examples;
      changed = true;
    }

    String? etymology = existing.etymology;
    if ((etymology == null || etymology.trim().isEmpty) &&
        incoming.etymology != null &&
        incoming.etymology!.trim().isNotEmpty) {
      etymology = incoming.etymology!.trim();
      changed = true;
    }

    List<String> mergedTags = existing.tags;
    if (existing.tags.isEmpty && incoming.tags.isNotEmpty) {
      mergedTags = incoming.tags
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList();
      if (mergedTags.isNotEmpty) {
        changed = true;
      }
    }

    int? freq = existing.freq;
    if (freq == null && incoming.freq != null) {
      freq = incoming.freq;
      changed = true;
    }

    String? cefr = existing.cefr;
    if ((cefr == null || cefr.trim().isEmpty) &&
        incoming.cefr != null &&
        incoming.cefr!.trim().isNotEmpty) {
      cefr = incoming.cefr!.trim();
      changed = true;
    }

    int? collins = existing.collins;
    if (collins == null && incoming.collins != null) {
      collins = incoming.collins;
      changed = true;
    }

    Map<String, String> exchanges = existing.exchanges;
    if (exchanges.isEmpty && incoming.exchanges.isNotEmpty) {
      exchanges = incoming.exchanges;
      changed = true;
    }

    List<String> derivatives = existing.derivatives;
    if (derivatives.isEmpty && incoming.derivatives.isNotEmpty) {
      derivatives = incoming.derivatives;
      changed = true;
    }

    List<String> synonyms = existing.synonyms;
    if (synonyms.isEmpty && incoming.synonyms.isNotEmpty) {
      synonyms = incoming.synonyms;
      changed = true;
    }

    List<String> antonyms = existing.antonyms;
    if (antonyms.isEmpty && incoming.antonyms.isNotEmpty) {
      antonyms = incoming.antonyms;
      changed = true;
    }

    if (!changed) return null;

    return existing.copyWith(
      phonetic: phonetic,
      phoneticUk: phoneticUk,
      meaning: meaning,
      partOfSpeech: partOfSpeech,
      examples: examples,
      etymology: etymology,
      tags: mergedTags,
      freq: freq,
      cefr: cefr,
      collins: collins,
      exchanges: exchanges,
      derivatives: derivatives,
      synonyms: synonyms,
      antonyms: antonyms,
    );
  }

  /// 导出全量学习进度、词库与词书关联为 JSON（schema_version: 2）
  Future<String> exportFullBackupJson() async {
    if (_useWebStore) {
      await _webStore.ensureLoaded();
      final List<Map<String, dynamic>> links = [];
      _webStore.wordbookWordIds.forEach((bookId, wordIds) {
        for (int i = 0; i < wordIds.length; i++) {
          links.add({
            'wordbook_id': bookId,
            'word_id': wordIds[i],
            'seq': i,
          });
        }
      });
      final payload = {
        'schema_version': 2,
        'app': 'vocab_srs',
        'exported_at': DateTime.now().toIso8601String(),
        'words': _webStore.words.map((w) => w.toJson()).toList(),
        'wordbooks': _webStore.wordbooks.map((b) => b.toJson()).toList(),
        'wordbook_words': links,
        'user_cards':
            _webStore.cardsByWordId.values.map((c) => c.toJson()).toList(),
        'review_logs': _webStore.logs.map((l) => l.toJson()).toList(),
      };
      return const JsonEncoder.withIndent('  ').convert(payload);
    }

    final db = await database;
    final wordRows = await db.query('words', orderBy: 'id ASC');
    final bookRows = await db.query('wordbooks', orderBy: 'id ASC');
    final linkRows = await db.query(
      'wordbook_words',
      orderBy: 'wordbook_id ASC, seq ASC',
    );
    final cardRows = await db.query('user_cards', orderBy: 'id ASC');
    final logRows = await db.query('review_logs', orderBy: 'id ASC');

    final payload = {
      'schema_version': 2,
      'app': 'vocab_srs',
      'exported_at': DateTime.now().toIso8601String(),
      'words': wordRows.map((r) => Word.fromMap(r).toJson()).toList(),
      'wordbooks': bookRows.map((r) => Wordbook.fromMap(r).toJson()).toList(),
      'wordbook_words': linkRows,
      'user_cards': cardRows.map((r) => UserCard.fromMap(r).toJson()).toList(),
      'review_logs': logRows.map((r) => ReviewLog.fromMap(r).toJson()).toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// 从 JSON 备份恢复全部词库、词书与学习进度（兼容 v1 与 v2 备份）
  Future<void> importFullBackupJson(String jsonContent) async {
    final decoded = jsonDecode(jsonContent);
    if (decoded is! Map) {
      throw const FormatException('无效的备份 JSON 格式');
    }

    final rawWords = decoded['words'];
    final rawBooks = decoded['wordbooks'];
    final rawLinks = decoded['wordbook_words'];
    final rawCards = decoded['user_cards'];
    final rawLogs = decoded['review_logs'];

    if (rawWords is! List) {
      throw const FormatException('备份文件中缺少 words 数组');
    }

    final words = rawWords
        .whereType<Map>()
        .map((m) => Word.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    final books = rawBooks is List
        ? rawBooks
            .whereType<Map>()
            .map((m) => Wordbook.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : <Wordbook>[];
    final links = rawLinks is List
        ? rawLinks
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList()
        : <Map<String, dynamic>>[];
    final cards = rawCards is List
        ? rawCards
            .whereType<Map>()
            .map((m) => UserCard.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : <UserCard>[];
    final logs = rawLogs is List
        ? rawLogs
            .whereType<Map>()
            .map((m) => ReviewLog.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : <ReviewLog>[];

    if (_useWebStore) {
      await _webStore.ensureLoaded();
      _webStore.clearAll();
      final Map<int, int> oldWordIdToNewId = {};
      for (final word in words) {
        final oldId = word.id;
        final newId = _webStore.upsertWord(word);
        if (oldId != null) oldWordIdToNewId[oldId] = newId;
      }
      final Map<int, int> oldBookIdToNewId = {};
      for (final book in books) {
        final oldId = book.id;
        final saved = _webStore.upsertWordbook(book.copyWith(id: null));
        if (oldId != null && saved.id != null) {
          oldBookIdToNewId[oldId] = saved.id!;
        }
      }
      for (final link in links) {
        final oldBookId = (link['wordbook_id'] as num?)?.toInt();
        final oldWordId = (link['word_id'] as num?)?.toInt();
        if (oldBookId == null || oldWordId == null) continue;
        final mappedBookId = oldBookIdToNewId[oldBookId];
        final mappedWordId = oldWordIdToNewId[oldWordId] ?? oldWordId;
        if (mappedBookId != null) {
          _webStore.addWordsToWordbook(mappedBookId, [mappedWordId]);
        }
      }
      if (books.isEmpty) {
        _ensureBuiltinWordbooksWeb();
      }
      for (final card in cards) {
        final mappedId = oldWordIdToNewId[card.wordId] ?? card.wordId;
        _webStore.upsertCard(card.copyWith(wordId: mappedId));
      }
      for (final log in logs) {
        final mappedId = oldWordIdToNewId[log.wordId] ?? log.wordId;
        _webStore.insertLog(log.copyWith(wordId: mappedId));
      }
      await _webStore.persist();
      return;
    }

    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('review_logs');
      await txn.delete('user_cards');
      await txn.delete('wordbook_words');
      await txn.delete('wordbooks');
      await txn.delete('words');

      final Map<int, int> oldWordIdToNewId = {};
      for (final word in words) {
        final oldId = word.id;
        final map = word.toMap();
        final newId = await txn.insert(
          'words',
          map,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        if (oldId != null) {
          oldWordIdToNewId[oldId] = newId;
        }
      }

      final Map<int, int> oldBookIdToNewId = {};
      for (final book in books) {
        final oldId = book.id;
        final map = book.toMap()..remove('id');
        final newId = await txn.insert(
          'wordbooks',
          map,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        if (oldId != null) {
          oldBookIdToNewId[oldId] = newId;
        }
      }

      for (final link in links) {
        final oldBookId = (link['wordbook_id'] as num?)?.toInt();
        final oldWordId = (link['word_id'] as num?)?.toInt();
        final seq = (link['seq'] as num?)?.toInt() ?? 0;
        if (oldBookId == null || oldWordId == null) continue;
        final mappedBookId = oldBookIdToNewId[oldBookId];
        final mappedWordId = oldWordIdToNewId[oldWordId] ?? oldWordId;
        if (mappedBookId != null) {
          await txn.insert(
            'wordbook_words',
            {
              'wordbook_id': mappedBookId,
              'word_id': mappedWordId,
              'seq': seq,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }

      for (final card in cards) {
        final mappedWordId = oldWordIdToNewId[card.wordId] ?? card.wordId;
        final map = card.copyWith(wordId: mappedWordId).toMap()..remove('id');
        await txn.insert(
          'user_cards',
          map,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      for (final log in logs) {
        final mappedWordId = oldWordIdToNewId[log.wordId] ?? log.wordId;
        final map = log.copyWith(wordId: mappedWordId).toMap()..remove('id');
        await txn.insert('review_logs', map);
      }
    });

    if (books.isEmpty) {
      await _ensureBuiltinWordbooksSqlite(db);
    }
  }

  static String formatDateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}
