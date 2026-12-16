import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/audio_service.dart';
import '../core/backup_exporter.dart';
import '../data/database_helper.dart';
import '../models/user_card.dart';
import '../models/word.dart';
import '../models/wordbook.dart';
import '../providers/settings_provider.dart';
import '../providers/study_queue_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/word_detail_sheet.dart';

class WordbookScreen extends ConsumerStatefulWidget {
  final bool isActive;

  const WordbookScreen({
    super.key,
    this.isActive = false,
  });

  @override
  ConsumerState<WordbookScreen> createState() => _WordbookScreenState();
}

class _WordbookScreenState extends ConsumerState<WordbookScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedStateFilter = 'all';
  List<WordbookSummary> _wordbooks = [];
  List<WordWithCard> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _loadWords();
    }
  }

  @override
  void didUpdateWidget(covariant WordbookScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      _loadWords();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadWords() async {
    await DatabaseHelper.instance.ensureSeedData();
    final activeBookId = ref.read(settingsProvider).activeWordbookId;
    final books = await DatabaseHelper.instance.getWordbookSummaries();
    final effectiveBookId =
        books.any((b) => b.wordbook.id == activeBookId) ? activeBookId : null;
    if (activeBookId != null && effectiveBookId == null) {
      await ref.read(settingsProvider.notifier).setActiveWordbookId(null);
    }

    final rows = await DatabaseHelper.instance.searchWordsWithStatus(
      query: _searchController.text,
      stateFilter: _selectedStateFilter,
      wordbookId: effectiveBookId,
    );
    if (mounted) {
      setState(() {
        _wordbooks = books;
        _items = rows;
        _loading = false;
      });
    }
  }

  Future<void> _selectWordbook(int? wordbookId) async {
    final current = ref.read(settingsProvider).activeWordbookId;
    if (current == wordbookId) return;
    await ref.read(settingsProvider.notifier).setActiveWordbookId(wordbookId);
    await _loadWords();
    await ref
        .read(studyQueueProvider.notifier)
        .loadOrRestoreTodayQueue(forceRebuild: true);
    if (mounted) {
      HapticFeedback.selectionClick();
    }
  }

  Future<void> _showCreateWordbookDialog() async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String sortType = WordbookSortType.order;

    final created = await showDialog<Wordbook>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('新建自定义词本'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: '词本名称 *',
                    hintText: '如 考研阅读生词本 / Unit 3',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: '简介（可选）',
                    hintText: '记录该词本的学习目标',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('出词顺序：'),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: sortType,
                      items: const [
                        DropdownMenuItem(
                          value: WordbookSortType.freq,
                          child: Text('词频优先'),
                        ),
                        DropdownMenuItem(
                          value: WordbookSortType.order,
                          child: Text('词表原序'),
                        ),
                        DropdownMenuItem(
                          value: WordbookSortType.alpha,
                          child: Text('字母排序'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setDialogState(() => sortType = v);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                final book = await DatabaseHelper.instance.createCustomWordbook(
                  name: name,
                  description: descCtrl.text.trim().isEmpty
                      ? null
                      : descCtrl.text.trim(),
                  sortType: sortType,
                );
                if (ctx.mounted) Navigator.pop(ctx, book);
              },
              child: const Text('创建'),
            ),
          ],
        ),
      ),
    );

    if (created != null && created.id != null) {
      await _selectWordbook(created.id);
    }
  }

  Future<void> _showWordbookOptionsSheet(WordbookSummary summary) async {
    final book = summary.wordbook;
    if (book.id == null) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                '${book.name}（${summary.totalWords} 词）',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
            ),
            if (book.description != null && book.description!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  book.description!,
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            const Divider(height: 1),
            for (final mode in const [
              WordbookSortType.random,
              WordbookSortType.freq,
              WordbookSortType.order,
              WordbookSortType.alpha,
            ])
              ListTile(
                leading: Icon(
                  book.sortType == mode
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: book.sortType == mode
                      ? Theme.of(ctx).colorScheme.primary
                      : null,
                ),
                title: Text('出词顺序：${WordbookSortType.labelOf(mode)}'),
                onTap: () async {
                  await DatabaseHelper.instance
                      .updateWordbookSortType(book.id!, mode);
                  await ref
                      .read(settingsProvider.notifier)
                      .setShuffleOrder(mode == WordbookSortType.random);
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _loadWords();
                  if (ref.read(settingsProvider).activeWordbookId == book.id) {
                    await ref
                        .read(studyQueueProvider.notifier)
                        .loadOrRestoreTodayQueue(forceRebuild: true);
                  }
                },
              ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                color: Theme.of(ctx).colorScheme.error,
              ),
              title: Text(
                '删除词库',
                style: TextStyle(
                  color: Theme.of(ctx).colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: const Text('移除词库分类及仅属于该词库的单词与进度'),
              onTap: () async {
                Navigator.pop(ctx);
                await _confirmDeleteWordbook(summary);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteWordbook(WordbookSummary summary) async {
    final book = summary.wordbook;
    if (book.id == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除「${book.name}」？'),
        content: const Text(
          '确认删除该词库吗？\n\n'
          '• 将从本地数据库中移除该词库分类及关联记录；\n'
          '• 如果某个单词仅属于该词库，将一并清理该单词及其学习进度；\n'
          '• 与其他词库共用的单词与记忆进度不受影响。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final wasActive = ref.read(settingsProvider).activeWordbookId == book.id;
    final removedOrphans = await DatabaseHelper.instance.deleteWordbook(book.id!);
    final remainingBooks = await DatabaseHelper.instance.getWordbookSummaries();

    if (wasActive) {
      final fallbackId =
          remainingBooks.isNotEmpty ? remainingBooks.first.wordbook.id : null;
      await ref.read(settingsProvider.notifier).setActiveWordbookId(fallbackId);
    }

    await _loadWords();
    await ref
        .read(studyQueueProvider.notifier)
        .loadOrRestoreTodayQueue(forceRebuild: true);

    if (mounted) {
      HapticFeedback.mediumImpact();
      final orphanHint = removedOrphans > 0 ? '，同时清理 $removedOrphans 个独有词条' : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已删除词库「${book.name}」$orphanHint'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// 底部编辑单词表单：支持修改拼写、音标、词性、释义、例句以及删除该单词
  Future<void> _showEditWordSheet(Word word) async {
    if (word.id == null) return;
    final spellingCtrl = TextEditingController(text: word.spelling);
    final phoneticCtrl = TextEditingController(text: word.phonetic);
    final posCtrl = TextEditingController(text: word.partOfSpeech);
    final meaningCtrl = TextEditingController(text: word.meaning);
    final exampleEnCtrl = TextEditingController(
      text: word.examples.isNotEmpty ? word.examples.first.en : '',
    );
    final exampleZhCtrl = TextEditingController(
      text: word.examples.isNotEmpty ? word.examples.first.zh : '',
    );

    String? errorMessage;

    final actionResult = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, bottomInset + 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '编辑单词',
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: spellingCtrl,
                    decoration: const InputDecoration(
                      labelText: '英文拼写 *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: phoneticCtrl,
                          decoration: const InputDecoration(
                            labelText: '音标',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: posCtrl,
                          decoration: const InputDecoration(
                            labelText: '词性',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: meaningCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: '中文释义 *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: exampleEnCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: '英文例句（可选）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: exampleZhCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: '例句中文译文（可选）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (errorMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorMessage!,
                      style: TextStyle(
                        color: Theme.of(ctx).colorScheme.error,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: Theme.of(ctx).colorScheme.error,
                        ),
                        onPressed: () async {
                          final delOk = await showDialog<bool>(
                            context: ctx,
                            builder: (dCtx) => AlertDialog(
                              title: Text('删除「${word.spelling}」？'),
                              content: const Text(
                                '将从本地词库永久删除该单词及其学习进度，确认继续吗？',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dCtx, false),
                                  child: const Text('取消'),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor:
                                        Theme.of(dCtx).colorScheme.error,
                                    foregroundColor:
                                        Theme.of(dCtx).colorScheme.onError,
                                  ),
                                  onPressed: () => Navigator.pop(dCtx, true),
                                  child: const Text('删除'),
                                ),
                              ],
                            ),
                          );
                          if (delOk != true) return;
                          await DatabaseHelper.instance.deleteWord(word.id!);
                          await ref
                              .read(studyQueueProvider.notifier)
                              .removeDeletedWord(word.id!);
                          if (ctx.mounted) Navigator.pop(ctx, 'deleted');
                        },
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        label: const Text('删除该单词'),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: () async {
                          final sp = spellingCtrl.text.trim();
                          final mn = meaningCtrl.text.trim();
                          if (sp.isEmpty || mn.isEmpty) {
                            setSheetState(() {
                              errorMessage = '英文拼写与中文释义不能为空';
                            });
                            return;
                          }

                          final updatedExamples = List<WordExample>.from(
                            word.examples,
                          );
                          final exEn = exampleEnCtrl.text.trim();
                          final exZh = exampleZhCtrl.text.trim();
                          if (exEn.isNotEmpty) {
                            final firstEx = WordExample(en: exEn, zh: exZh);
                            if (updatedExamples.isEmpty) {
                              updatedExamples.add(firstEx);
                            } else {
                              updatedExamples[0] = firstEx;
                            }
                          } else if (updatedExamples.isNotEmpty) {
                            updatedExamples.removeAt(0);
                          }

                          final updatedWord = word.copyWith(
                            spelling: sp,
                            phonetic: phoneticCtrl.text.trim().isEmpty
                                ? '/-/'
                                : phoneticCtrl.text.trim(),
                            partOfSpeech: posCtrl.text.trim().isEmpty
                                ? 'n./v.'
                                : posCtrl.text.trim(),
                            meaning: mn,
                            examples: updatedExamples,
                          );

                          try {
                            await DatabaseHelper.instance
                                .updateWord(updatedWord);
                            ref
                                .read(studyQueueProvider.notifier)
                                .syncEditedWord(updatedWord);
                            if (ctx.mounted) Navigator.pop(ctx, 'saved');
                          } catch (e) {
                            setSheetState(() {
                              errorMessage = e.toString().replaceFirst(
                                    'FormatException: ',
                                    '',
                                  );
                            });
                          }
                        },
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('保存'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (actionResult == 'saved' || actionResult == 'deleted') {
      await _loadWords();
      if (mounted) {
        HapticFeedback.selectionClick();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              actionResult == 'saved'
                  ? '已保存单词修改并同步至刷词队列'
                  : '已删除单词「${word.spelling}」',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  /// 支持直接导入 Word (.docx/.doc)、Excel (.xlsx)、TXT/TSV、Markdown (.md) 与 CSV (.csv)
  Future<void> _handleImportDocument() async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: '选择 Word / Excel / TXT / CSV 词表文件',
        type: FileType.custom,
        allowedExtensions: ['docx', 'doc', 'xlsx', 'txt', 'tsv', 'md', 'csv'],
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      // 若当前正选中一本空词库（如「六级高频词汇」/「六级全词库」），直接导入进该词库；否则按文件名新建词本
      final activeBookId = ref.read(settingsProvider).activeWordbookId;
      final activeSummary = activeBookId != null
          ? _wordbooks
              .where((b) => b.wordbook.id == activeBookId)
              .firstOrNull
          : null;
      final bool importIntoActiveEmptyBook =
          activeSummary != null && activeSummary.totalWords == 0;

      final result = await DatabaseHelper.instance.importDocumentBytes(
        bytes: bytes,
        fileName: file.name,
        targetWordbookId: importIntoActiveEmptyBook ? activeBookId : null,
        createWordbookFromFile: !importIntoActiveEmptyBook,
      );
      if (result.targetWordbookId != null) {
        await ref
            .read(settingsProvider.notifier)
            .setActiveWordbookId(result.targetWordbookId);
      }
      await _loadWords();
      await ref
          .read(studyQueueProvider.notifier)
          .loadOrRestoreTodayQueue(forceRebuild: true);

      if (mounted) {
        HapticFeedback.mediumImpact();
        final resolvedBookName = importIntoActiveEmptyBook
            ? activeSummary.wordbook.name
            : result.targetWordbookName;
        final bookHint = resolvedBookName != null
            ? '，已导入词库「$resolvedBookName」（收录 ${result.linkedToWordbook} 词）'
            : '';
        final updatedHint =
            result.updated > 0 ? '，补全 ${result.updated} 词' : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '已从 ${result.detectedFormat} 新增 ${result.inserted} 词$updatedHint$bookHint',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('词表导入失败：$e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  /// 支持从 Word / 网页 / PDF 直接复制整段文本粘贴批量加词
  Future<void> _showPasteWordsDialog() async {
    final pasteCtrl = TextEditingController();
    final imported = await showDialog<CsvImportResult>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('粘贴文本批量导词'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '可直接从 Word、PDF 或网页复制任意排版的单词列表粘贴到下方，系统会自动提取单词、音标、词性与释义：',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: pasteCtrl,
                  maxLines: 8,
                  decoration: InputDecoration(
                    hintText:
                        '示例：\n1. ubiquitous /juːˈbɪkwɪtəs/ adj. 无处不在的\nserendipity - 意外发现珍宝的机缘\npragmatic\t务实的',
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton.icon(
            onPressed: () async {
              final text = pasteCtrl.text.trim();
              if (text.isEmpty) return;
              final activeBookId = ref.read(settingsProvider).activeWordbookId;
              final res = await DatabaseHelper.instance.importFreeformText(
                text,
                targetWordbookId: activeBookId,
              );
              if (ctx.mounted) {
                Navigator.pop(ctx, res);
              }
            },
            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
            label: const Text('智能识别并导入'),
          ),
        ],
      ),
    );

    if (imported != null) {
      await _loadWords();
      await ref
          .read(studyQueueProvider.notifier)
          .loadOrRestoreTodayQueue(forceRebuild: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '粘贴识别完成：新增 ${imported.inserted} 词，跳过重复/无效 ${imported.skipped} 行',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _handleExportBackupJson() async {
    try {
      final jsonStr = await DatabaseHelper.instance.exportFullBackupJson();
      final dateStr =
          DatabaseHelper.formatDateKey(DateTime.now()).replaceAll('-', '');
      await shareBackupJsonFile(
        jsonContent: jsonStr,
        fileName: 'vocab_srs_backup_$dateStr.json',
        subject: 'Vocab SRS 词库与学习进度备份 ($dateStr)',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('导出备份失败：$e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _handleRestoreBackupJson() async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: '选择 Vocab SRS 备份 JSON 文件',
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (file == null) return;
      if (!mounted) return;

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('恢复 JSON 备份'),
          content: const Text('恢复备份将用备份文件中的词库和学习进度覆盖当前本地数据，是否继续？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认恢复'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;

      final bytes = await file.readAsBytes();
      final content = utf8.decode(bytes, allowMalformed: true);
      await DatabaseHelper.instance.importFullBackupJson(content);
      await _loadWords();
      await ref
          .read(studyQueueProvider.notifier)
          .loadOrRestoreTodayQueue(forceRebuild: true);

      if (mounted) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('已成功从 JSON 备份恢复全部词库与学习进度！'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('备份恢复失败：$e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _showAddWordDialog() async {
    final spellingCtrl = TextEditingController();
    final phoneticCtrl = TextEditingController();
    final posCtrl = TextEditingController(text: 'n.');
    final meaningCtrl = TextEditingController();
    final exampleEnCtrl = TextEditingController();
    final exampleZhCtrl = TextEditingController();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('手动添加单词'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: spellingCtrl,
                decoration: const InputDecoration(
                  labelText: '英文拼写 *',
                  hintText: '如 serendipity',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: phoneticCtrl,
                      decoration: const InputDecoration(
                        labelText: '音标',
                        hintText: '/ˌserənˈdɪpəti/',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 84,
                    child: TextField(
                      controller: posCtrl,
                      decoration: const InputDecoration(
                        labelText: '词性',
                        hintText: 'n.',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: meaningCtrl,
                decoration: const InputDecoration(
                  labelText: '中文释义 *',
                  hintText: '意外发现珍奇事物的机缘',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: exampleEnCtrl,
                decoration: const InputDecoration(
                  labelText: '英文例句（可选）',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: exampleZhCtrl,
                decoration: const InputDecoration(
                  labelText: '例句译文（可选）',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              final sp = spellingCtrl.text.trim();
              final mn = meaningCtrl.text.trim();
              if (sp.isEmpty || mn.isEmpty) return;

              final examples = <WordExample>[];
              if (exampleEnCtrl.text.trim().isNotEmpty) {
                examples.add(
                  WordExample(
                    en: exampleEnCtrl.text.trim(),
                    zh: exampleZhCtrl.text.trim(),
                  ),
                );
              }

              final activeBookId = ref.read(settingsProvider).activeWordbookId;
              await DatabaseHelper.instance.insertWord(
                Word(
                  spelling: sp,
                  phonetic: phoneticCtrl.text.trim().isEmpty
                      ? '/-/'
                      : phoneticCtrl.text.trim(),
                  meaning: mn,
                  partOfSpeech:
                      posCtrl.text.trim().isEmpty ? 'n.' : posCtrl.text.trim(),
                  examples: examples,
                  tags: const ['自定义'],
                ),
                wordbookId: activeBookId,
              );
              if (ctx.mounted) {
                Navigator.pop(ctx, true);
              }
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );

    if (saved == true) {
      await _loadWords();
      await ref
          .read(studyQueueProvider.notifier)
          .loadOrRestoreTodayQueue(forceRebuild: false);
    }
  }

  Future<void> _showImportAndBackupSheet() async {
    final p = context.palette;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text(
                  '导入词表与数据备份',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                ),
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: Icon(Icons.file_open_rounded, color: p.accent),
                title: const Text(
                  '导入本地词表文件',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('支持 CSV / Word (.docx) / Excel (.xlsx) / TXT'),
                onTap: () {
                  Navigator.pop(ctx);
                  _handleImportDocument();
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: Icon(Icons.content_paste_rounded, color: p.accent),
                title: const Text(
                  '粘贴文本智能导词',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('直接粘贴网页、文档或笔记中的词表段落'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showPasteWordsDialog();
                },
              ),
              const Divider(height: 12),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: Icon(Icons.ios_share_rounded, color: p.textSecondary),
                title: const Text(
                  '导出全量备份',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('保存词库与学习进度为备份文件'),
                onTap: () {
                  Navigator.pop(ctx);
                  _handleExportBackupJson();
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: Icon(Icons.restore_rounded, color: p.textSecondary),
                title: const Text(
                  '从备份恢复数据',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('导入此前导出的备份文件恢复词库与进度'),
                onTap: () {
                  Navigator.pop(ctx);
                  _handleRestoreBackupJson();
                },
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: p.cardSecondarySurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.menu_book_outlined,
                          size: 16,
                          color: p.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Word / Excel / TXT 导入格式说明',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '• Word (.docx / .doc)：支持“单词 + 音标 + 释义”段落与词表表格\n'
                      '• Excel (.xlsx / .csv)：表头自动识别 word / phonetic / meaning / example 等列\n'
                      '• TXT / Markdown / 粘贴文本：每行一个词条，Tab 或双空格分列即可',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.5,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = context.palette;

    final filters = const [
      ('all', '全部'),
      (CardState.newCard, '未学'),
      (CardState.learning, '学习中'),
      (CardState.review, '复习中'),
      (CardState.mastered, '已斩'),
    ];

    return SafeArea(
      child: Column(
        children: [
          // 精简顶部操作栏：主入口「导入词表」+ 手动加词，消除多行堆叠与省略号截断
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 14, 8),
            child: Row(
              children: [
                Text(
                  '词库管理',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                const Spacer(),
                SizedBox(
                  height: 36,
                  child: FilledButton.icon(
                    onPressed: _showImportAndBackupSheet,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.file_upload_outlined, size: 17),
                    label: const Text(
                      '导入词表',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 38,
                  height: 36,
                  child: Material(
                    color: p.chipBg,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _showAddWordDialog,
                      child: Tooltip(
                        message: '手动加词',
                        child: Icon(
                          Icons.add_rounded,
                          size: 20,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // 词书选择器（多词书切换 + 掌握进度条 + 新建自定义词本）
          _buildWordbookSelector(context),
          // 搜索框
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => _loadWords(),
              decoration: InputDecoration(
                hintText: '搜索单词拼写、中文释义或标签...',
                hintStyle: TextStyle(color: p.textMuted, fontSize: 13.5),
                prefixIcon: Icon(Icons.search_rounded, color: p.textSecondary),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchController.clear();
                          _loadWords();
                        },
                        icon: const Icon(Icons.clear_rounded),
                      )
                    : null,
                isDense: true,
                filled: true,
                fillColor: p.cardSurface,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: p.cardBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: p.accent, width: 1.2),
                ),
              ),
            ),
          ),
          // 状态过滤栏
          SizedBox(
            height: 36,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: filters.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final (key, label) = filters[index];
                final selected = _selectedStateFilter == key;
                return ChoiceChip(
                  label: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? p.accent : p.textSecondary,
                    ),
                  ),
                  selected: selected,
                  showCheckmark: false,
                  backgroundColor: p.cardSurface,
                  selectedColor: p.posTagBg,
                  side: BorderSide(
                    color: selected
                        ? p.accent.withValues(alpha: 0.45)
                        : p.cardBorder,
                  ),
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    setState(() => _selectedStateFilter = key);
                    _loadWords();
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.library_books_outlined,
                                size: 42,
                                color: theme.colorScheme.outline,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _searchController.text.trim().isNotEmpty
                                    ? '没有找到匹配的词条'
                                    : '当前词库暂无词条，可导入 Word / Excel / CSV 词表',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              if (_searchController.text.trim().isEmpty) ...[
                                const SizedBox(height: 14),
                                FilledButton.tonalIcon(
                                  onPressed: _handleImportDocument,
                                  icon: const Icon(
                                    Icons.file_open_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('导入词表文件'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: _items.length,
                        itemBuilder: (context, index) {
                          return _buildWordTile(context, _items[index]);
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildWordTile(BuildContext context, WordWithCard item) {
    final theme = Theme.of(context);
    final p = context.palette;
    final word = item.word;
    final state = item.effectiveState;

    final (badgeLabel, badgeColor) = switch (state) {
      CardState.mastered => ('已斩', p.ratingGood),
      CardState.review => ('复习 · ${item.card?.intervalDays ?? 1}天', p.accent),
      CardState.learning => ('学习中', p.ratingHard),
      _ => ('未学', p.textMuted),
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 7),
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.fromLTRB(14, 1, 8, 1),
        title: Row(
          children: [
            Expanded(
              child: Text(
                word.spelling,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                badgeLabel,
                style: TextStyle(
                  color: badgeColor,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            '${word.partOfSpeech}  ${word.meaning}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: p.textSecondary,
            ),
          ),
        ),
        // 独立 40×40dp 触控热区 + 水平间距，防止单手误触
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 40,
              height: 40,
              child: IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                icon: Icon(Icons.edit_outlined, size: 18, color: p.textSecondary),
                tooltip: '编辑单词',
                onPressed: () => _showEditWordSheet(word),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 40,
              height: 40,
              child: IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                icon: Icon(Icons.volume_up_rounded, size: 19, color: p.accent),
                tooltip: '朗读',
                onPressed: () => AudioService.instance.speakWord(word),
              ),
            ),
          ],
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  word.phoneticUk != null &&
                          word.phoneticUk!.isNotEmpty &&
                          word.phoneticUk != word.phonetic
                      ? '美 ${word.phonetic}   英 ${word.phoneticUk}'
                      : '音标：${word.phonetic}',
                  style: theme.textTheme.bodySmall,
                ),
                if (word.cefr != null ||
                    word.freq != null ||
                    word.collins != null) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (word.cefr != null)
                        _buildMetaTag(context, 'CEFR ${word.cefr}'),
                      if (word.freq != null)
                        _buildMetaTag(context, '词频 #${word.freq}'),
                      if (word.collins != null)
                        _buildMetaTag(
                          context,
                          '柯林斯 ${'★' * word.collins!.clamp(1, 5)}',
                        ),
                    ],
                  ),
                ],
                if (word.definitions.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  ...word.definitions.map(
                    (def) => Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        '${def.partOfSpeech}${def.posPercent != null ? ' (${def.posPercent}%)' : ''}  ${def.meanings.join('；')}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ),
                ],
                if (word.etymology != null && word.etymology!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '助记：${word.etymology}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
                if (word.exchanges.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '词态：${word.exchanges.entries.map((e) => '${e.key} ${e.value}').join(' · ')}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (word.derivatives.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '派生：${word.derivatives.join(' / ')}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (word.synonyms.isNotEmpty || word.antonyms.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (word.synonyms.isNotEmpty)
                        '同义：${word.synonyms.join(', ')}',
                      if (word.antonyms.isNotEmpty)
                        '反义：${word.antonyms.join(', ')}',
                    ].join('   '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (word.examples.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    word.examples.first.en,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    word.examples.first.zh,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: () => _showEditWordSheet(word),
                      icon: const Icon(Icons.edit_outlined, size: 15),
                      label: const Text('编辑/删除'),
                    ),
                    const SizedBox(width: 4),
                    TextButton.icon(
                      onPressed: () => showWordDetailSheet(
                        context,
                        word: word,
                        card: item.card,
                        desiredRetention:
                            ref.read(settingsProvider).desiredRetention,
                        onSpeak: () => AudioService.instance.speakWord(word),
                      ),
                      icon: const Icon(Icons.menu_book_rounded, size: 15),
                      label: const Text('查看多维详情'),
                    ),
                  ],
                ),
                if (item.card != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'EF 因子: ${item.card!.easeFactor.toStringAsFixed(2)} · 连续正确: ${item.card!.repetitions} · 遗忘: ${item.card!.lapses}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ),
                      if (state == CardState.mastered && word.id != null)
                        TextButton(
                          onPressed: () async {
                            await DatabaseHelper.instance
                                .resetWordProgress(word.id!);
                            await _loadWords();
                            await ref
                                .read(studyQueueProvider.notifier)
                                .loadOrRestoreTodayQueue(forceRebuild: false);
                          },
                          child: const Text('重新加入学习'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetaTag(BuildContext context, String text) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: p.chipBg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          color: p.chipFg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildWordbookSelector(BuildContext context) {
    final theme = Theme.of(context);
    final activeBookId = ref.watch(settingsProvider).activeWordbookId;

    return SizedBox(
      height: 86,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
        scrollDirection: Axis.horizontal,
        itemCount: _wordbooks.length + 2,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          if (index == 0) {
            final selected = activeBookId == null;
            return _buildBookCard(
              context: context,
              title: '全部词库',
              subtitle: '聚合全部词条',
              progress: null,
              selected: selected,
              onTap: () => _selectWordbook(null),
            );
          }

          if (index == _wordbooks.length + 1) {
            return InkWell(
              onTap: _showCreateWordbookDialog,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                width: 108,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.add_rounded,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '新建词本',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          final summary = _wordbooks[index - 1];
          final book = summary.wordbook;
          final selected = activeBookId == book.id;
          return _buildBookCard(
            context: context,
            title: book.name,
            subtitle:
                '${summary.masteredWords}/${summary.totalWords} · ${WordbookSortType.labelOf(book.sortType)}',
            progress: summary.masteryProgress,
            selected: selected,
            onTap: () => _selectWordbook(book.id),
            onLongPress: () => _showWordbookOptionsSheet(summary),
            onMoreTap: () => _showWordbookOptionsSheet(summary),
          );
        },
      ),
    );
  }

  Widget _buildBookCard({
    required BuildContext context,
    required String title,
    required String subtitle,
    required double? progress,
    required bool selected,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
    VoidCallback? onMoreTap,
  }) {
    final theme = Theme.of(context);
    final p = context.palette;
    final bgColor = selected ? p.posTagBg : p.cardSurface;
    final borderColor = selected ? p.accent : p.cardBorder;

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 172,
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: selected ? 1.4 : 1.0),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: selected ? p.accent : p.textPrimary,
                    ),
                  ),
                ),
                if (onMoreTap != null)
                  InkWell(
                    onTap: onMoreTap,
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        Icons.more_vert_rounded,
                        size: 16,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: p.textSecondary,
              ),
            ),
            if (progress != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  backgroundColor: p.progressTrack,
                  valueColor: AlwaysStoppedAnimation<Color>(p.accent),
                ),
              )
            else
              const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }
}
