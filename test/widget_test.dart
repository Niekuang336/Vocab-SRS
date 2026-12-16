import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:vocab_srs/core/document_word_parser.dart';
import 'package:vocab_srs/core/example_highlighter.dart';
import 'package:vocab_srs/core/fsrs.dart';
import 'package:vocab_srs/core/sm2.dart';
import 'package:vocab_srs/core/study_day.dart';
import 'package:vocab_srs/core/update_service.dart';
import 'package:vocab_srs/data/database_helper.dart';
import 'package:vocab_srs/main.dart';
import 'package:vocab_srs/models/user_card.dart';
import 'package:vocab_srs/models/wordbook.dart';
import 'package:vocab_srs/providers/settings_provider.dart';
import 'package:vocab_srs/providers/study_queue_provider.dart';
import 'package:vocab_srs/providers/theme_provider.dart';
import 'package:vocab_srs/screens/settings_screen.dart';
import 'package:vocab_srs/screens/splash_screen.dart';
import 'package:vocab_srs/widgets/daily_complete_celebration.dart';
import 'package:vocab_srs/widgets/flashcard_widget.dart';
import 'package:vocab_srs/widgets/ink_controls.dart';
import 'package:vocab_srs/widgets/update_dialog.dart';
import 'package:vocab_srs/widgets/vertical_word_feed.dart';

void main() {
  sqfliteFfiInit();

  Future<Database> openFreshTestDb() async {
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        singleInstance: false,
      ),
    );
    await DatabaseHelper.instance.initForTesting(db);
    return db;
  }

  group('SM-2 核心调度算法测试', () {
    test('新词四档评分预览与连续复习间隔符合改进版 SM-2 公式', () {
      final initial = UserCard.initial(1, nowMs: 1000000);
      final previews = getIntervalPreviews(initial);
      expect(previews[1], '重来');
      expect(previews[2], '1天');
      expect(previews[3], '1天');
      expect(previews[4], '4天');

      // 第 1 次 Good (q=4): n=0 -> I=1, n=1, EF'=2.5
      final step1 = scheduleCard(initial, 3, 1000000);
      expect(step1.state, CardState.review);
      expect(step1.intervalDays, 1);
      expect(step1.repetitions, 1);
      expect(step1.easeFactor, closeTo(2.5, 0.001));
      expect(step1.dueDate, 1000000 + 86400000);

      // 第 2 次 Good (q=4): n=1 -> I=6, n=2, EF'=2.5
      final step2 = scheduleCard(step1, 3, 2000000);
      expect(step2.intervalDays, 6);
      expect(step2.repetitions, 2);

      // 第 3 次 Good (q=4): n=2 -> round(6 * 2.5) = 15
      final step3 = scheduleCard(step2, 3, 3000000);
      expect(step3.intervalDays, 15);
      expect(step3.repetitions, 3);

      // 忘记 Again (q=1): n->0, I->0, lapses+1, state='learning', EF >= 1.3
      final forgotten = scheduleCard(step3, 1, 4000000);
      expect(forgotten.state, CardState.learning);
      expect(forgotten.intervalDays, 0);
      expect(forgotten.repetitions, 0);
      expect(forgotten.lapses, 1);
      expect(forgotten.easeFactor, greaterThanOrEqualTo(1.3));
    });
  });

  group('SQLite 种子数据、CSV 导入与 JSON 备份恢复测试', () {
    test('首次自动静默导入至少 30 个内置词条，并支持 CSV 与 JSON 备份恢复', () async {
      final db = await openFreshTestDb();
      addTearDown(() async => db.close());

      final seeded = await DatabaseHelper.instance.ensureSeedData();
      expect(seeded, greaterThanOrEqualTo(30));

      // 再次调用不应重复插入
      final seededAgain = await DatabaseHelper.instance.ensureSeedData();
      expect(seededAgain, 0);

      // CSV 批量导入测试
      const csvSample = 'spelling,phonetic,meaning,part_of_speech\n'
          'serendipity,/ˌserənˈdɪpəti/,意外发现珍宝的机缘,n.\n'
          'ubiquitous,/juːˈbɪkwɪtəs/,重复词应跳过,adj.\n';
      final csvResult =
          await DatabaseHelper.instance.importCsvContent(csvSample);
      expect(csvResult.inserted, 1);
      expect(csvResult.skipped, 1);

      // JSON 全量导出与恢复验证
      final backupJson = await DatabaseHelper.instance.exportFullBackupJson();
      expect(backupJson.contains('serendipity'), isTrue);

      await DatabaseHelper.instance.importFullBackupJson(backupJson);
      final afterRestore =
          await DatabaseHelper.instance.searchWordsWithStatus(query: 'serendip');
      expect(afterRestore.length, 1);
      expect(afterRestore.first.word.spelling, 'serendipity');
    });

    test('原生离线解析 Word (.docx 表格+段落)、Excel (.xlsx) 与自由文本粘贴', () async {
      final db = await openFreshTestDb();
      addTearDown(() async => db.close());

      // 1. 构造真实 Word (.docx) ZIP 二进制（同时包含 Word 表格与带序号自由段落行）
      const docxXml = '''<?xml version="1.0" encoding="UTF-8"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>Unit 1 核心词表标题应自动跳过</w:t></w:r></w:p>
    <w:tbl>
      <w:tr>
        <w:tc><w:p><w:r><w:t>单词</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>音标</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>释义</w:t></w:r></w:p></w:tc>
      </w:tr>
      <w:tr>
        <w:tc><w:p><w:r><w:t>magnanimous</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>/mæɡˈnænɪməs/</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>adj. 宽宏大量的</w:t></w:r></w:p></w:tc>
      </w:tr>
    </w:tbl>
    <w:p><w:r><w:t>1. juxtapose /ˌdʒʌkstəˈpəʊz/ v. 并列对照</w:t></w:r></w:p>
    <w:p><w:r><w:t>2. auspicious - adj. 吉兆的，有利的</w:t></w:r></w:p>
  </w:body>
</w:document>''';

      final docxArchive = Archive()
        ..addFile(ArchiveFile.string('word/document.xml', docxXml));
      final docxBytes = Uint8List.fromList(ZipEncoder().encode(docxArchive));

      final docxRes = await DatabaseHelper.instance.importDocumentBytes(
        bytes: docxBytes,
        fileName: 'vocab_list.docx',
      );
      expect(docxRes.detectedFormat, 'Word (.docx)');
      expect(docxRes.inserted, 3);

      final hitJuxta = await DatabaseHelper.instance
          .searchWordsWithStatus(query: 'juxtapose');
      expect(hitJuxta.length, 1);
      expect(hitJuxta.first.word.partOfSpeech, 'v.');
      expect(hitJuxta.first.word.meaning, '并列对照');

      // 2. 构造真实 Excel (.xlsx) ZIP 二进制（含 sharedStrings.xml 与 sheet1.xml）
      const sharedXml = '''<?xml version="1.0" encoding="UTF-8"?>
<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <si><t>clandestine</t></si>
  <si><t>/klænˈdestɪn/</t></si>
  <si><t>adj. 秘密的，暗中进行的</t></si>
</sst>''';
      const sheetXml = '''<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1">
      <c r="A1" t="s"><v>0</v></c>
      <c r="B1" t="s"><v>1</v></c>
      <c r="C1" t="s"><v>2</v></c>
    </row>
  </sheetData>
</worksheet>''';
      final xlsxArchive = Archive()
        ..addFile(ArchiveFile.string('xl/workbook.xml', '<workbook/>'))
        ..addFile(ArchiveFile.string('xl/sharedStrings.xml', sharedXml))
        ..addFile(
          ArchiveFile.string('xl/worksheets/sheet1.xml', sheetXml),
        );
      final xlsxBytes = Uint8List.fromList(ZipEncoder().encode(xlsxArchive));

      final xlsxRes = await DatabaseHelper.instance.importDocumentBytes(
        bytes: xlsxBytes,
        fileName: 'ielts.xlsx',
      );
      expect(xlsxRes.detectedFormat, 'Excel (.xlsx)');
      expect(xlsxRes.inserted, 1);

      // 3. 粘贴自由排版与 Markdown 表格混合文本
      const pasteText = '''
| 单词 | 释义 |
| --- | --- |
| quintessential | adj. 典型的，精髓的 |

recalcitrant [rɪˈkælsɪtrənt] adj. 顽抗的
''';
      final pasteRes = await DatabaseHelper.instance
          .importFreeformText(pasteText, fileNameHint: 'paste.md');
      expect(pasteRes.inserted, 2);
    });
  });

  group('队列状态机：错词重插、撤销回滚与杀后台恢复测试', () {
    test('点击忘记重插第 3 位之后、Undo 完整回滚数据库、重启容器无缝恢复队列', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await openFreshTestDb();
      addTearDown(() async => db.close());

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(container.dispose);

      // 初始化今日队列
      final notifier = container.read(studyQueueProvider.notifier);
      await notifier.loadOrRestoreTodayQueue();

      final initialState = container.read(studyQueueProvider);
      expect(initialState.isLoading, isFalse);
      expect(initialState.queueIds.length, 20); // 默认每日新词上限 20

      final firstWordId = initialState.queueIds[0];
      final secondWordId = initialState.queueIds[1];

      // 1. 点击 Again (1): 错词应重插在剩余队列索引 3 处
      await notifier.rateCurrentCard(1);
      final afterAgain = container.read(studyQueueProvider);
      expect(afterAgain.queueIds.first, secondWordId);
      expect(afterAgain.queueIds[3], firstWordId);
      expect(afterAgain.completedCount, 0);

      // 数据库中已实时落盘
      final savedAfterAgain =
          await DatabaseHelper.instance.getUserCardByWordId(firstWordId);
      expect(savedAfterAgain?.state, CardState.learning);

      // 2. 点击 Undo: 完整回滚数据库与队列
      final undone = await notifier.undoLastAction();
      expect(undone, isTrue);
      final afterUndo = container.read(studyQueueProvider);
      expect(afterUndo.queueIds.first, firstWordId);
      final rolledBackCard =
          await DatabaseHelper.instance.getUserCardByWordId(firstWordId);
      expect(rolledBackCard, isNull);

      // 3. 正常评分 Good (3) 攻克第一词，然后模拟安卓杀后台重启
      await notifier.rateCurrentCard(3);
      final beforeKillQueue =
          List<int>.from(container.read(studyQueueProvider).queueIds);
      expect(beforeKillQueue.length, 19);

      // 新建第二个 ProviderContainer 模拟 App 被杀进程后冷启动恢复
      final restartedContainer = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(restartedContainer.dispose);

      await restartedContainer
          .read(studyQueueProvider.notifier)
          .loadOrRestoreTodayQueue();
      final restoredState = restartedContainer.read(studyQueueProvider);
      expect(restoredState.completedCount, 1);
      expect(restoredState.queueIds, equals(beforeKillQueue));
    });
  });

  testWidgets('单手刷词首页、翻面与评分栏 UI 正常渲染', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    late SharedPreferences prefs;
    late Database db;
    await tester.runAsync(() async {
      prefs = await SharedPreferences.getInstance();
      db = await openFreshTestDb();
    });
    addTearDown(() async {
      await tester.runAsync(() async => db.close());
    });

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(container.dispose);

    await tester.runAsync(() async {
      await container
          .read(studyQueueProvider.notifier)
          .loadOrRestoreTodayQueue();
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const VocabSrsApp(showSplash: false),
      ),
    );
    await tester.pump();

    expect(find.text('今日学习'), findsOneWidget);
    expect(find.text('显示答案'), findsOneWidget);

    // 点击底部「显示答案」大按钮翻面，出现四档评分栏
    await tester.tap(find.text('显示答案'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('忘记'), findsOneWidget);
    expect(find.text('模糊'), findsOneWidget);
    expect(find.text('认识'), findsOneWidget);
    expect(find.text('简单'), findsOneWidget);

    // 切换到深色模式并验证卡片底部撤销胶囊与窄屏无溢出
    await tester.runAsync(() async {
      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      await container.read(studyQueueProvider.notifier).rateCurrentCard(3);
    });
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('撤销'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('v2 词库层升级：多词书、词频排序与 v1->v2 无损迁移测试', () {
    test('内置词书自动初始化、词频优先排序、多词书共享进度与文档自动成书', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await openFreshTestDb();
      addTearDown(() async => db.close());

      await DatabaseHelper.instance.ensureSeedData();
      final summaries = await DatabaseHelper.instance.getWordbookSummaries();
      expect(summaries.length, greaterThanOrEqualTo(3));

      // 1. 词频优先排序验证：resilient (freq=2100) 应排在 mitigate (2400) 和 ubiquitous (3800) 之前
      final topFreqIds = await DatabaseHelper.instance.getNewWordIds(
        3,
        sortType: WordbookSortType.freq,
      );
      final topWords = await DatabaseHelper.instance.getWordsByIds(topFreqIds);
      expect(topWords[topFreqIds[0]]?.spelling, 'resilient');
      expect(topWords[topFreqIds[1]]?.spelling, 'mitigate');
      expect(topWords[topFreqIds[2]]?.spelling, 'pragmatic');

      // 2. 文档导入自动建自定义词本，且已存在的词（ubiquitous）仍会被关联并共享全局进度
      final ubiqHit = await DatabaseHelper.instance
          .searchWordsWithStatus(query: 'ubiquitous');
      final ubiqId = ubiqHit.first.word.id!;
      await DatabaseHelper.instance
          .markWordMastered(ubiqId, DateTime.now().millisecondsSinceEpoch);

      const csvBytesStr = 'spelling,phonetic,meaning,part_of_speech\n'
          'ubiquitous,/juːˈbɪkwɪtəs/,无处不在的,adj.\n'
          'epiphany,/ɪˈpɪfəni/,顿悟,n.\n';
      final importRes = await DatabaseHelper.instance.importDocumentBytes(
        bytes: Uint8List.fromList(utf8.encode(csvBytesStr)),
        fileName: 'my_reading_notes.csv',
        createWordbookFromFile: true,
      );
      expect(importRes.inserted, 1); // epiphany 新增
      expect(importRes.skipped, 1); // ubiquitous 已存在
      expect(importRes.linkedToWordbook, 2); // 两词均已收录到新词本
      expect(importRes.targetWordbookName, 'my_reading_notes');
      expect(importRes.targetWordbookId, isNotNull);

      // 切换到新词本后，ubiquitous 的已斩状态自动继承，队列只出未学的 epiphany
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      await container
          .read(settingsProvider.notifier)
          .setActiveWordbookId(importRes.targetWordbookId);
      await container
          .read(studyQueueProvider.notifier)
          .loadOrRestoreTodayQueue(forceRebuild: true);

      final bookQueue = container.read(studyQueueProvider);
      expect(bookQueue.queueIds.length, 1);
      expect(bookQueue.currentWord?.spelling, 'epiphany');

      // 3. 删除自定义词本：共用词 ubiquitous 已斩记录保留，仅属于该词本的独有词 epiphany 一并清理
      await DatabaseHelper.instance
          .deleteCustomWordbook(importRes.targetWordbookId!);
      final stillMastered =
          await DatabaseHelper.instance.getUserCardByWordId(ubiqId);
      expect(stillMastered?.state, CardState.mastered);
      final stillHasEpiphany = await DatabaseHelper.instance
          .searchWordsWithStatus(query: 'epiphany');
      expect(stillHasEpiphany, isEmpty);
    });

    test('v1 老表无损迁移至 v2，并验证 v2 JSON 备份含词书与富词条字段', () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(version: 1, singleInstance: false),
      );
      addTearDown(() async => db.close());

      // 模拟旧版 v1 Schema 与存量词条
      await db.execute('''
        CREATE TABLE words (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          spelling TEXT NOT NULL UNIQUE,
          phonetic TEXT NOT NULL,
          meaning TEXT NOT NULL,
          part_of_speech TEXT NOT NULL,
          examples_json TEXT NOT NULL,
          etymology TEXT,
          tags_json TEXT NOT NULL,
          audio_url TEXT
        );
      ''');
      await db.execute('''
        CREATE TABLE user_cards (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          word_id INTEGER NOT NULL UNIQUE,
          state TEXT NOT NULL,
          ease_factor REAL NOT NULL DEFAULT 2.5,
          interval_days INTEGER NOT NULL DEFAULT 0,
          repetitions INTEGER NOT NULL DEFAULT 0,
          lapses INTEGER NOT NULL DEFAULT 0,
          due_date INTEGER NOT NULL,
          last_review_date INTEGER
        );
      ''');
      await db.execute('''
        CREATE TABLE review_logs (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          word_id INTEGER NOT NULL,
          rating INTEGER NOT NULL,
          review_time INTEGER NOT NULL,
          elapsed_days REAL NOT NULL,
          scheduled_days INTEGER NOT NULL,
          response_ms INTEGER NOT NULL
        );
      ''');
      await db.insert('words', {
        'spelling': 'legacyword',
        'phonetic': '/ˈleɡəsi/',
        'meaning': '老版本存量词条',
        'part_of_speech': 'n.',
        'examples_json': '[]',
        'etymology': null,
        'tags_json': '["考研"]',
        'audio_url': null,
      });

      // 执行 v1 -> v2 -> v3 无损迁移
      await DatabaseHelper.migrateV1ToV2(db);
      await DatabaseHelper.migrateV2ToV3(db);
      await DatabaseHelper.instance.initForTesting(db);

      final seeded = await DatabaseHelper.instance.ensureSeedData();
      expect(seeded, 0); // 已有存量词条，不覆盖

      final books = await DatabaseHelper.instance.getWordbookSummaries();
      expect(books.any((b) => b.wordbook.code == 'kaoyan_core'), isTrue);

      final legacyHit = await DatabaseHelper.instance
          .searchWordsWithStatus(query: 'legacyword');
      expect(legacyHit.length, 1);

      // 导出 v2 JSON 备份并验证包含 wordbooks & wordbook_words
      final backupV2 = await DatabaseHelper.instance.exportFullBackupJson();
      final parsed = jsonDecode(backupV2) as Map<String, dynamic>;
      expect(parsed['schema_version'], 2);
      expect(parsed['wordbooks'], isA<List>());
      expect(parsed['wordbook_words'], isA<List>());
    });
  });

  group('交互层升级：无痛上滑单词流与多 Tab 详情抽屉测试', () {
    test('停留时长熟悉度自动评分映射准确', () {
      expect(computeDwellRating(800), 4); // 秒过 -> 简单
      expect(computeDwellRating(2000), 4);
      expect(computeDwellRating(3200), 3); // 熟悉 -> 认识
      expect(computeDwellRating(5500), 2); // 模糊
      expect(computeDwellRating(8000), 1); // 陌生 -> 重记
    });

    testWidgets('切换到刷词流模式、打开多 Tab 单词详情抽屉并切换下一词无溢出',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 880);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({});
      late SharedPreferences prefs;
      late Database db;
      await tester.runAsync(() async {
        prefs = await SharedPreferences.getInstance();
        db = await openFreshTestDb();
      });
      addTearDown(() async {
        await tester.runAsync(() async => db.close());
      });

      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      await tester.runAsync(() async {
        await container
            .read(studyQueueProvider.notifier)
            .loadOrRestoreTodayQueue();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const VocabSrsApp(showSplash: false),
        ),
      );
      await tester.pump();

      // 1. 切换到「刷词流」模式
      expect(find.text('刷词流'), findsOneWidget);
      await tester.tap(find.text('刷词流'));
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('上滑切换下一个单词'), findsOneWidget);
      expect(find.text('单词详情'), findsOneWidget);
      expect(find.text('下一个词'), findsOneWidget);

      // 2. 点击「单词详情」拉起 5 Tab 底部抽屉并切换 Tab
      await tester.tap(find.text('单词详情'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('释义例句'), findsOneWidget);
      expect(find.text('词根词缀'), findsOneWidget);
      expect(find.text('派生词'), findsOneWidget);
      expect(find.text('词态变化'), findsOneWidget);
      expect(find.text('同反义词'), findsOneWidget);

      await tester.tap(find.text('派生词'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 关闭抽屉
      Navigator.of(tester.element(find.text('释义例句'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // 3. 点击「下一个词」触发无感结算并推进队列
      final firstId = container.read(studyQueueProvider).queueIds.first;
      await tester.tap(find.text('下一个词'));
      for (int i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      // 交替推进 FakeAsync 微任务与 sqflite_common_ffi 真实 Isolate I/O
      for (int i = 0; i < 6; i++) {
        if (container.read(studyQueueProvider).completedCount == 1) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(container.read(studyQueueProvider).completedCount, 1);
      expect(container.read(studyQueueProvider).queueIds.first, isNot(firstId));
      expect(tester.takeException(), isNull);
    });
  });

  group('算法层升级：FSRS-4.5 调度引擎、可提取性公式与 v2->v3 迁移测试', () {
    test('FSRS 遗忘曲线 R(S, S) == 0.9、四档间隔递增、遗忘衰减与目标保留率调节', () {
      // 1. 核心恒等式：t == S 时记忆可提取性精确等于 0.90
      expect(
        fsrsRetrievability(elapsedDays: 5.0, stability: 5.0),
        closeTo(0.90, 0.0001),
      );
      expect(
        fsrsRetrievability(elapsedDays: 0.0, stability: 5.0),
        closeTo(1.0, 0.0001),
      );

      // 2. 新词首次评分：Again/Hard/Good/Easy 间隔单调递增
      final initial = UserCard.initial(1, nowMs: 1000000);
      final sAgain = scheduleCardFsrs(initial, 1, 1000000);
      final sHard = scheduleCardFsrs(initial, 2, 1000000);
      final sGood = scheduleCardFsrs(initial, 3, 1000000);
      final sEasy = scheduleCardFsrs(initial, 4, 1000000);

      expect(sAgain.state, CardState.learning);
      expect(sAgain.intervalDays, 0);
      expect(sHard.intervalDays, greaterThanOrEqualTo(1));
      expect(sGood.intervalDays, greaterThanOrEqualTo(sHard.intervalDays));
      expect(sEasy.intervalDays, greaterThan(sGood.intervalDays));
      expect(sGood.stability, isNotNull);
      expect(sGood.difficulty, isNotNull);

      // 3. 连续答对稳定性增长，遗忘后稳定性衰减
      final after3Days = 1000000 + 3 * kMillisPerDay;
      final review2 = scheduleCardFsrs(sGood, 3, after3Days);
      expect(review2.stability!, greaterThan(sGood.stability!));
      expect(review2.intervalDays, greaterThan(sGood.intervalDays));

      final afterForget = scheduleCardFsrs(
        review2,
        1,
        after3Days + review2.intervalDays * kMillisPerDay,
      );
      expect(afterForget.state, CardState.learning);
      expect(afterForget.stability!, lessThan(review2.stability!));
      expect(afterForget.lapses, 1);

      // 4. 省时模式 (82%) 间隔应明显大于考前强化模式 (94%)
      final intervalRelaxed =
          fsrsNextInterval(stability: 10.0, desiredRetention: 0.82);
      final intervalStrict =
          fsrsNextInterval(stability: 10.0, desiredRetention: 0.94);
      expect(intervalRelaxed, greaterThan(intervalStrict));
    });

    test('v2 -> v3 无损迁移补齐 stability/difficulty 列且兼容双引擎调度', () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(version: 2, singleInstance: false),
      );
      addTearDown(() async => db.close());

      // 模拟 v2 表结构（user_cards 尚无 stability / difficulty 列）
      await db.execute('''
        CREATE TABLE user_cards (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          word_id INTEGER NOT NULL UNIQUE,
          state TEXT NOT NULL,
          ease_factor REAL NOT NULL DEFAULT 2.5,
          interval_days INTEGER NOT NULL DEFAULT 0,
          repetitions INTEGER NOT NULL DEFAULT 0,
          lapses INTEGER NOT NULL DEFAULT 0,
          due_date INTEGER NOT NULL,
          last_review_date INTEGER
        );
      ''');

      await DatabaseHelper.migrateV2ToV3(db);
      final cols = (await db.rawQuery('PRAGMA table_info(user_cards)'))
          .map((r) => r['name'].toString())
          .toSet();
      expect(cols.contains('stability'), isTrue);
      expect(cols.contains('difficulty'), isTrue);
    });
  });

  group('v3.0 需求升级：空词库、删除词库、编辑单词与自由巩固模式测试', () {
    test('内置新增「六级全词库」与「六级高频词汇」两个空词库', () async {
      SharedPreferences.setMockInitialValues({});
      final db = await openFreshTestDb();
      addTearDown(() async => db.close());

      await DatabaseHelper.instance.ensureSeedData();
      final books = await DatabaseHelper.instance.getWordbookSummaries();
      final fullCet6 =
          books.where((b) => b.wordbook.name == '六级全词库').firstOrNull;
      final highCet6 =
          books.where((b) => b.wordbook.name == '六级高频词汇').firstOrNull;

      expect(fullCet6, isNotNull);
      expect(fullCet6!.totalWords, 0);
      expect(highCet6, isNotNull);
      expect(highCet6!.totalWords, 0);
    });

    test('删除词库清理独有单词及进度、保留共用单词，且支持编辑/删除单词同步刷新队列', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await openFreshTestDb();
      addTearDown(() async => db.close());

      await DatabaseHelper.instance.ensureSeedData();

      // 创建自定义词本并导入 1 个独有词 + 1 个与内置词库共用的词
      final customBook = await DatabaseHelper.instance.createCustomWordbook(
        name: '临时测试词本',
      );
      await DatabaseHelper.instance.importCsvContent(
        'spelling,phonetic,meaning,part_of_speech\n'
        'quixotic,/kwɪkˈsɒtɪk/,独有测试词,adj.\n'
        'ubiquitous,/juːˈbɪkwɪtəs/,共用词,adj.\n',
        targetWordbookId: customBook.id,
      );

      final beforeOrphan = await DatabaseHelper.instance
          .searchWordsWithStatus(query: 'quixotic');
      expect(beforeOrphan.length, 1);

      // 删除临时词本：独有词 quixotic 应被一并清理，共用词 ubiquitous 应保留
      final removedOrphans =
          await DatabaseHelper.instance.deleteWordbook(customBook.id!);
      expect(removedOrphans, 1);

      final afterOrphan = await DatabaseHelper.instance
          .searchWordsWithStatus(query: 'quixotic');
      expect(afterOrphan, isEmpty);
      final sharedWord = await DatabaseHelper.instance
          .searchWordsWithStatus(query: 'ubiquitous');
      expect(sharedWord.length, 1);

      // 测试编辑单词并同步刷词队列缓存
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(studyQueueProvider.notifier);
      await notifier.loadOrRestoreTodayQueue(forceRebuild: true);

      final currentWord = container.read(studyQueueProvider).currentWord!;
      final edited = currentWord.copyWith(meaning: '修改后的精准中文释义');
      await DatabaseHelper.instance.updateWord(edited);
      notifier.syncEditedWord(edited);

      expect(
        container.read(studyQueueProvider).currentWord!.meaning,
        '修改后的精准中文释义',
      );

      // 测试自由巩固模式不覆盖/不污染卡片原有调度间隔
      await notifier.rateCurrentCard(3); // 正式评分 Good
      final persistedAfterFormal =
          await DatabaseHelper.instance.getUserCardByWordId(currentWord.id!);
      expect(persistedAfterFormal, isNotNull);
      final savedInterval = persistedAfterFormal!.intervalDays;
      final savedDue = persistedAfterFormal.dueDate;

      final practiceCount = await notifier.startPracticeTodayReviewed();
      expect(practiceCount, greaterThanOrEqualTo(1));
      expect(container.read(studyQueueProvider).isPracticeMode, isTrue);

      await notifier.rateCurrentCard(1); // 巩固模式点 Again 不应污染原卡片
      final persistedAfterPractice =
          await DatabaseHelper.instance.getUserCardByWordId(currentWord.id!);
      expect(persistedAfterPractice!.intervalDays, savedInterval);
      expect(persistedAfterPractice.dueDate, savedDue);
    });
  });

  group('增强版 CSV 富文本字段解析与已有词条自动补全测试', () {
    test('解析词根词缀、派生词、词态变化、同反义词并过滤无值占位符，且重导可补全已有词条', () async {
      SharedPreferences.setMockInitialValues({});
      final db = await openFreshTestDb();
      addTearDown(() async => db.close());

      // 先导入一条不含富文本字段的旧记录
      const bareCsv = '单词,音标,词性,中文释义\n'
          'abandon,/əˈbændən/,vt.;n.,放弃\n';
      final firstRes = await DatabaseHelper.instance.importCsvContent(bareCsv);
      expect(firstRes.inserted, 1);

      final beforeList = await DatabaseHelper.instance
          .searchWordsWithStatus(query: 'abandon');
      expect(beforeList.length, 1);
      expect(beforeList.first.word.etymology, isNull);
      expect(beforeList.first.word.derivatives, isEmpty);
      expect(beforeList.first.word.exchanges, isEmpty);
      expect(beforeList.first.word.synonyms, isEmpty);
      expect(beforeList.first.word.antonyms, isEmpty);

      // 重新导入包含完整增强字段的 CSV（与六级高频词汇表_增强版.csv 一致）
      const enhancedCsv = '序号,单词,音标,词性,中文释义,词根词缀,派生词,词态变化,同反义词\n'
          '1,abandon,/əˈbændən/,vt.;n.,"放弃, 抛弃",a-(去) + band(束缚) + -on(后缀) → 解除束缚,abandonment (n. 放弃); abandoned (adj. 被遗弃的),过去式: abandoned; 过去分词: abandoned; 现在分词: abandoning,"同义词: desert, forsake, give up | 反义词: keep, retain, maintain"\n'
          '2,ability,/əˈbɪləti/,n.,能力,able(能干的) + -ity(名词后缀),无,复数: abilities,"同义词: capability, capacity | 反义词: 无"\n';

      final secondRes = await DatabaseHelper.instance.importDocumentBytes(
        bytes: Uint8List.fromList(utf8.encode(enhancedCsv)),
        fileName: '六级高频词汇表_增强版.csv',
      );
      expect(secondRes.inserted, 1); // ability 新增
      expect(secondRes.updated, 1); // abandon 补全富文本字段

      final abandonHit = await DatabaseHelper.instance
          .searchWordsWithStatus(query: 'abandon');
      final abandon = abandonHit.first.word;
      expect(abandon.etymology, contains('a-(去)'));
      expect(abandon.derivatives, hasLength(2));
      expect(abandon.derivatives.first, contains('abandonment'));
      expect(abandon.exchanges['过去式'], 'abandoned');
      expect(abandon.exchanges['现在分词'], 'abandoning');
      expect(abandon.synonyms, containsAll(['desert', 'forsake', 'give up']));
      expect(abandon.antonyms, containsAll(['keep', 'retain', 'maintain']));

      final abilityHit = await DatabaseHelper.instance
          .searchWordsWithStatus(query: 'ability');
      final ability = abilityHit.first.word;
      expect(ability.etymology, contains('able'));
      expect(ability.derivatives, isEmpty); // "无" 被正确过滤
      expect(ability.exchanges['复数'], 'abilities');
      expect(ability.synonyms, containsAll(['capability', 'capacity']));
      expect(ability.antonyms, isEmpty); // "反义词: 无" 被正确过滤
    });

    test('真实文件 六级高频词汇表_增强版.csv 全量解析覆盖率校验', () {
      final csvFile = File(r'E:\背单词软件\手机版\六级高频词汇表_增强版.csv');
      if (!csvFile.existsSync()) return;

      final bytes = csvFile.readAsBytesSync();
      final parsed = DocumentWordParser.parseBytes(
        bytes: bytes,
        fileName: '六级高频词汇表_增强版.csv',
      );

      expect(parsed.words.length, greaterThanOrEqualTo(2950));
      final withEtymology = parsed.words
          .where((w) => w.etymology != null && w.etymology!.isNotEmpty)
          .length;
      final withDerivatives =
          parsed.words.where((w) => w.derivatives.isNotEmpty).length;
      final withExchanges =
          parsed.words.where((w) => w.exchanges.isNotEmpty).length;
      final withSynOrAnt = parsed.words
          .where((w) => w.synonyms.isNotEmpty || w.antonyms.isNotEmpty)
          .length;

      expect(withEtymology, greaterThan(2000));
      expect(withDerivatives, greaterThan(1500));
      expect(withExchanges, greaterThan(1500));
      expect(withSynOrAnt, greaterThan(2000));
      // ignore: avoid_print
      print(
        'CSV全量解析统计: 总词数=${parsed.words.length}, '
        '词根词缀=$withEtymology, 派生词=$withDerivatives, '
        '词态变化=$withExchanges, 同反义词=$withSynOrAnt, '
        '跳过=${parsed.skippedLines}',
      );
    });
  });

  group('3D Y轴翻转、连续快滑 10 张无闪现与 SplashScreen 测试', () {
    testWidgets('连续正反 3D 翻转、翻面后直接左/右滑、以及连续快速滑出 10 张卡片无闪现', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      late SharedPreferences prefs;
      late Database db;
      await tester.runAsync(() async {
        prefs = await SharedPreferences.getInstance();
        db = await openFreshTestDb();
      });
      addTearDown(() async {
        await tester.runAsync(() async => db.close());
      });

      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      await tester.runAsync(() async {
        await container
            .read(studyQueueProvider.notifier)
            .loadOrRestoreTodayQueue();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const VocabSrsApp(showSplash: false),
        ),
      );
      await tester.pump();

      // 1. 连续点击正反 3D 翻转（正面 -> 背面 -> 正面 -> 背面）
      final firstSpelling = container.read(studyQueueProvider).currentWord!.spelling;
      expect(find.text(firstSpelling), findsOneWidget);

      await tester.tap(find.byType(FlashcardWidget));
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pump(const Duration(milliseconds: 250));
      expect(container.read(studyQueueProvider).isAnswerVisible, isTrue);

      await tester.tap(find.byType(FlashcardWidget));
      await tester.pump(const Duration(milliseconds: 450));
      expect(container.read(studyQueueProvider).isAnswerVisible, isFalse);

      // 2. 翻到背面后直接右滑出屏切词，确认立即切换为下一个词且为正面（isAnswerVisible == false）
      await tester.tap(find.text('显示答案'));
      await tester.pump(const Duration(milliseconds: 450));
      expect(container.read(studyQueueProvider).isAnswerVisible, isTrue);

      await tester.fling(
        find.byType(FlashcardWidget),
        const Offset(260, 0),
        1200,
      );
      await tester.pump(); // 启动飞出动画 t=0
      // 飞出动画中途（isAnimatingOut == true）点击卡片应被锁定，不影响切词
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.byType(FlashcardWidget));
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump(); // 渲染切词后的同步帧
      final secondSpelling =
          container.read(studyQueueProvider).currentWord!.spelling;
      expect(secondSpelling, isNot(equals(firstSpelling)));
      expect(container.read(studyQueueProvider).isAnswerVisible, isFalse);

      // 3. 连续快速左右滑动 10 张卡片，验证无状态错乱、无异常、每次均干净重置为正面
      for (int i = 0; i < 10; i++) {
        final beforeId = container.read(studyQueueProvider).currentWord!.id;
        final dx = i.isEven ? 240.0 : -240.0;
        await tester.fling(
          find.byType(FlashcardWidget),
          Offset(dx, 0),
          1400,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));
        await tester.pump();
        final afterState = container.read(studyQueueProvider);
        expect(afterState.currentWord!.id, isNot(equals(beforeId)));
        expect(afterState.isAnswerVisible, isFalse);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('SplashScreen 亮/暗黑模式渲染、落款水印与点击跳过无缝进入首页', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      late SharedPreferences prefs;
      late Database db;
      await tester.runAsync(() async {
        prefs = await SharedPreferences.getInstance();
        db = await openFreshTestDb();
      });
      addTearDown(() async {
        await tester.runAsync(() async => db.close());
      });

      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      await tester.runAsync(() async {
        await container
            .read(studyQueueProvider.notifier)
            .loadOrRestoreTodayQueue();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppThemes.lightTheme(),
            darkTheme: AppThemes.darkTheme(),
            themeMode: ThemeMode.dark,
            home: SplashScreen(
              onPreloadOverride: (_) async {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 520));

      expect(find.text('单词会'), findsOneWidget);
      expect(find.text('Crafted by Niekuang'), findsOneWidget);

      // 点击屏幕任意位置跳过剩余动画，无缝淡入进入主页面
      await tester.tap(find.byType(SplashScreen));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('今日学习'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('v4.0.0 防雪崩紧迫度排序、乱序与每日清零庆祝动画测试', () {
    test('FSRS 与 SM-2 紧迫度排序准确精选最易遗忘 Top N 并计算顺延数', () {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      const dayMs = 86400 * 1000;

      // 构造 3 张到期卡：
      // word 1: S=2, 已过 10 天 -> R 最低（最急）
      // word 2: S=10, 已过 10 天 -> R = 0.90（最稳）
      // word 3: S=5, 已过 10 天 -> R 居中
      final cards = <int, UserCard>{
        1: UserCard(
          wordId: 1,
          state: CardState.review,
          intervalDays: 2,
          easeFactor: 2.0,
          lapses: 3,
          stability: 2.0,
          difficulty: 7.0,
          lastReviewDate: nowMs - 10 * dayMs,
          dueDate: nowMs - 8 * dayMs,
        ),
        2: UserCard(
          wordId: 2,
          state: CardState.review,
          intervalDays: 10,
          easeFactor: 2.5,
          lapses: 0,
          stability: 10.0,
          difficulty: 4.0,
          lastReviewDate: nowMs - 10 * dayMs,
          dueDate: nowMs,
        ),
        3: UserCard(
          wordId: 3,
          state: CardState.review,
          intervalDays: 5,
          easeFactor: 2.3,
          lapses: 1,
          stability: 5.0,
          difficulty: 5.5,
          lastReviewDate: nowMs - 10 * dayMs,
          dueDate: nowMs - 5 * dayMs,
        ),
      };

      final fsrsRes = StudyQueueNotifier.selectUrgentReviewIds(
        dueWordIds: const [2, 3, 1],
        cardsByWordId: cards,
        nowMs: nowMs,
        algorithm: SchedulerAlgorithm.fsrs,
        reviewLimit: 2,
      );
      expect(fsrsRes.selectedIds, [1, 3]);
      expect(fsrsRes.deferredCount, 1);

      final sm2Res = StudyQueueNotifier.selectUrgentReviewIds(
        dueWordIds: const [2, 3, 1],
        cardsByWordId: cards,
        nowMs: nowMs,
        algorithm: SchedulerAlgorithm.sm2,
        reviewLimit: 2,
      );
      expect(sm2Res.selectedIds, [1, 3]);
      expect(sm2Res.deferredCount, 1);
    });

    testWidgets('DailyCompleteCelebration 1.4s 庆祝动画与暗黑模式结算卡片正常渲染', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      late SharedPreferences prefs;
      late Database db;
      await tester.runAsync(() async {
        prefs = await SharedPreferences.getInstance();
        db = await openFreshTestDb();
      });
      addTearDown(() async {
        await tester.runAsync(() async => db.close());
      });

      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppThemes.lightTheme(),
            darkTheme: AppThemes.darkTheme(),
            themeMode: ThemeMode.dark,
            home: Scaffold(
              body: DailyCompleteCelebration(
                todayCompletedCount: 20,
                deferredReviewCount: 35,
                onAddExtraWords: () {},
                onOpenPractice: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 950));
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      expect(find.text('今日任务已清空'), findsOneWidget);
      expect(find.textContaining('35 个顺延复习词'), findsOneWidget);
      expect(find.text('加练一组新词 (+10)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('7 项细节打磨专项测试：高亮、逻辑学习日、切后台暂停计时与默认不朗读', () {
    test('例句目标词及常见词形变化自动高亮匹配准确且安全兼容短语', () {
      const base = TextStyle(fontWeight: FontWeight.w400);
      const hi = TextStyle(fontWeight: FontWeight.w700);

      // 去 e 加 -ing / -ed
      final span1 = buildHighlightedExampleSpan(
        sentence: 'Policies are mitigating risks that were mitigated earlier.',
        targetWord: 'mitigate',
        baseStyle: base,
        highlightStyle: hi,
      );
      final hiTexts1 = (span1.children ?? const [])
          .whereType<TextSpan>()
          .where((s) => s.style == hi)
          .map((s) => s.text)
          .toList();
      expect(hiTexts1, ['mitigating', 'mitigated']);

      // 改 y 为 ies / ied
      final span2 = buildHighlightedExampleSpan(
        sentence: 'She applied the rule that applies to all cases.',
        targetWord: 'apply',
        baseStyle: base,
        highlightStyle: hi,
      );
      final hiTexts2 = (span2.children ?? const [])
          .whereType<TextSpan>()
          .where((s) => s.style == hi)
          .map((s) => s.text)
          .toList();
      expect(hiTexts2, ['applied', 'applies']);

      // 短语/连字符安全兼容
      final span3 = buildHighlightedExampleSpan(
        sentence: 'A well-known scholar never gives up easily.',
        targetWord: 'well-known',
        baseStyle: base,
        highlightStyle: hi,
      );
      final hiTexts3 = (span3.children ?? const [])
          .whereType<TextSpan>()
          .where((s) => s.style == hi)
          .map((s) => s.text)
          .toList();
      expect(hiTexts3, ['well-known']);
    });

    test('自定义换日起点（默认凌晨 4:00）：凌晨 02:30 归属前一天，04:00 归属当天', () {
      final at0230 = DateTime(2026, 5, 10, 2, 30);
      final at0400 = DateTime(2026, 5, 10, 4, 0);
      final at0130 = DateTime(2026, 5, 10, 1, 30);

      expect(
        formatLogicalStudyDateKey(at0230, rolloverHour: 4),
        '2026-05-09',
      );
      expect(
        formatLogicalStudyDateKey(at0400, rolloverHour: 4),
        '2026-05-10',
      );
      expect(
        formatLogicalStudyDateKey(at0130, rolloverHour: 0),
        '2026-05-10',
      );
    });

    test('切后台自动暂停反应计时器、单卡 60s 封顶，且默认关闭自动朗读', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await openFreshTestDb();
      addTearDown(() async => db.close());

      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      // 默认关闭自动朗读，默认换日起点 04:00，默认触觉反馈开启
      final settings = container.read(settingsProvider);
      expect(settings.autoPlayAudio, isFalse);
      expect(settings.dayRolloverHour, 4);
      expect(settings.hapticsEnabled, isTrue);

      final notifier = container.read(studyQueueProvider.notifier);
      await notifier.loadOrRestoreTodayQueue();

      // 模拟：前台看词 2 秒 -> 切后台 5 分钟 -> 回到前台 1 秒，净耗时应约 3 秒而非 5 分钟
      final t0 = DateTime.now().millisecondsSinceEpoch;
      notifier.pauseCardTimer(nowMs: t0 + 2000);
      notifier.resumeCardTimer(nowMs: t0 + 302000);
      final netMs = notifier.currentActiveResponseMs(nowMs: t0 + 303000);
      expect(netMs, lessThan(10000));

      // 超过 60 秒自动截断封顶为 60,000ms
      final cappedMs = notifier.currentActiveResponseMs(nowMs: t0 + 500000);
      expect(cappedMs, 60000);
    });
  });

  group('GitHub Releases 检查更新与更新弹窗测试', () {
    test('语义化版本比对与 arm64 APK 资产匹配准确', () {
      expect(UpdateService.compareSemver('v4.1.0', '4.0.0'), greaterThan(0));
      expect(UpdateService.compareSemver('v4.0.10', '4.0.2'), greaterThan(0));
      expect(UpdateService.compareSemver('v4.0.0', '4.0.0+4'), 0);
      expect(UpdateService.compareSemver('v3.9.9', '4.0.0'), lessThan(0));

      final picked = UpdateService.pickArm64ApkAsset([
        {
          'name': 'dancihui-v4.1.0-armeabi-v7a.apk',
          'browser_download_url': 'https://example.com/v7a.apk',
          'size': 42000000,
        },
        {
          'name': 'dancihui-v4.1.0-arm64.apk',
          'browser_download_url': 'https://example.com/arm64.apk',
          'size': 58000000,
        },
      ]);
      expect(picked, isNotNull);
      expect(picked!.fileName, 'dancihui-v4.1.0-arm64.apk');
      expect(picked.downloadUrl, 'https://example.com/arm64.apk');
    });

    testWidgets('UpdateDialog 在亮色与暗黑模式下正常渲染无溢出', (
      WidgetTester tester,
    ) async {
      const mockInfo = UpdateInfo(
        currentVersion: '4.0.0',
        latestVersion: '4.1.0',
        tagName: 'v4.1.0',
        releaseNotes: '- 新增云端自动构建\n- 优化刷词流体验',
        apkDownloadUrl: 'https://example.com/dancihui-v4.1.0-arm64.apk',
        apkFileName: 'dancihui-v4.1.0-arm64.apk',
        apkSizeBytes: 58000000,
        releasePageUrl: 'https://github.com/example/repo/releases/latest',
      );

      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppThemes.lightTheme(),
            darkTheme: AppThemes.darkTheme(),
            themeMode: mode,
            home: const Scaffold(
              body: UpdateDialog(info: mockInfo),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('发现新版本'), findsOneWidget);
        expect(find.text('立即更新'), findsOneWidget);
        expect(find.text('浏览器下载'), findsOneWidget);
        expect(find.text('稍后再说'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('纸墨极简控件与设置页重构测试', () {
    testWidgets('亮色与暗黑模式下 4 张设置卡片无溢出且导词指南已移出', (
      WidgetTester tester,
    ) async {
      final db = (await tester.runAsync(openFreshTestDb))!;
      try {
        for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
          SharedPreferences.setMockInitialValues({});
          final prefs = await SharedPreferences.getInstance();

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sharedPreferencesProvider.overrideWithValue(prefs),
              ],
              child: MaterialApp(
                key: ValueKey(mode),
                theme: AppThemes.lightTheme(),
                darkTheme: AppThemes.darkTheme(),
                themeMode: mode,
                home: const SettingsScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('学习计划与算法'), findsOneWidget);
          await tester.scrollUntilVisible(find.text('刷词交互与外观'), 200);
          expect(find.text('刷词交互与外观'), findsOneWidget);
          await tester.scrollUntilVisible(find.text('每日复习提醒'), 200);
          expect(find.text('每日复习提醒'), findsOneWidget);
          await tester.scrollUntilVisible(find.text('数据与关于'), 200);
          expect(find.text('数据与关于'), findsOneWidget);
          expect(find.textContaining('Word / Excel / TXT'), findsNothing);
          expect(find.byIcon(Icons.check), findsNothing);
          expect(tester.takeException(), isNull);
        }
      } finally {
        await tester.runAsync(db.close);
      }
    });

    testWidgets('InkSegmentedBar 切换、信息弹窗与提醒时间显隐逻辑正确', (
      WidgetTester tester,
    ) async {
      final db = (await tester.runAsync(openFreshTestDb))!;
      try {
        SharedPreferences.setMockInitialValues({
          kPrefReminderEnabled: false,
        });
        final prefs = await SharedPreferences.getInstance();
        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppThemes.lightTheme(),
              darkTheme: AppThemes.darkTheme(),
              themeMode: ThemeMode.light,
              home: const SettingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(InkSlider), findsOneWidget);

        // 点击第一个 info 图标弹出说明弹窗
        await tester.tap(find.byIcon(Icons.info_outline).first);
        await tester.pumpAndSettle();
        expect(find.text('间隔重复算法（FSRS / SM-2）'), findsOneWidget);
        Navigator.of(tester.element(find.text('间隔重复算法（FSRS / SM-2）'))).pop();
        await tester.pumpAndSettle();

        // 切换到经典 SM-2 并验证目标记忆保留率平滑隐藏
        await tester.tap(find.text('经典 SM-2'));
        await tester.pumpAndSettle();
        expect(
          container.read(settingsProvider).schedulerAlgorithm,
          SchedulerAlgorithm.sm2,
        );
        expect(find.text('目标记忆保留率'), findsNothing);

        // 滚动到卡片二验证 InkSwitch 并切换主题为深色
        await tester.scrollUntilVisible(find.text('触觉震动反馈'), 200);
        expect(find.byType(InkSwitch), findsAtLeastNWidgets(2));
        await tester.tap(find.text('深色'));
        await tester.pumpAndSettle();
        expect(container.read(themeModeProvider), ThemeMode.dark);

        // 滚动到卡片三验证关闭提醒时不显示每日提醒时间
        await tester.scrollUntilVisible(find.text('开启每日本地推送'), 200);
        expect(find.byType(InkSwitch), findsAtLeastNWidgets(1));
        expect(find.text('每日提醒时间'), findsNothing);
      } finally {
        await tester.runAsync(db.close);
      }
    });

    testWidgets('开启提醒后显示统一时间徽标 InkTimeBadge', (
      WidgetTester tester,
    ) async {
      final db = (await tester.runAsync(openFreshTestDb))!;
      try {
        SharedPreferences.setMockInitialValues({
          kPrefReminderEnabled: true,
          kPrefReminderHour: 21,
          kPrefReminderMinute: 0,
        });
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
            ],
            child: MaterialApp(
              theme: AppThemes.lightTheme(),
              home: const SettingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(find.text('每日提醒时间'), 200);
        expect(find.text('每日提醒时间'), findsOneWidget);
        expect(find.byType(InkTimeBadge), findsOneWidget);
        expect(find.text('21:00'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.runAsync(db.close);
      }
    });
  });
}
