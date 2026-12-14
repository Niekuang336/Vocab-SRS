import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/audio_service.dart';
import '../core/fsrs.dart';
import '../core/sm2.dart';
import '../core/study_day.dart';
import '../data/database_helper.dart';
import '../models/review_log.dart';
import '../models/user_card.dart';
import '../models/word.dart';
import '../models/wordbook.dart';
import 'settings_provider.dart';
import 'theme_provider.dart';

const String kPrefQueueDate = 'pref_study_queue_date';
const String kPrefQueueWordIds = 'pref_study_queue_word_ids';
const String kPrefQueueCompletedCount = 'pref_study_queue_completed_count';
const String kPrefQueueWordbookId = 'pref_study_queue_wordbook_id';
const String kPrefQueueDeferredCount = 'pref_study_queue_deferred_count';
const String kPrefQueueSelectedReviewCount =
    'pref_study_queue_selected_review_count';

enum StudyMode {
  flashcard,
  verticalFeed,
  spelling,
}

class UndoSnapshot {
  final int wordId;
  final UserCard? previousCard; // null 表示该操作前尚未入库 user_cards
  int? insertedReviewLogId;
  final List<int> previousQueueIds;
  final int previousCompletedCount;
  final bool isPracticeAction;

  UndoSnapshot({
    required this.wordId,
    required this.previousCard,
    required this.insertedReviewLogId,
    required this.previousQueueIds,
    required this.previousCompletedCount,
    this.isPracticeAction = false,
  });
}

class StudyQueueState {
  final bool isLoading;
  final List<int> queueIds;
  final Map<int, Word> wordsCache;
  final Map<int, UserCard> cardsCache;
  final int completedCount;
  final bool isAnswerVisible;
  final StudyMode studyMode;
  final List<UndoSnapshot> undoStack;
  final int cardShownAtMs;
  final int cardEpoch;
  final bool isPracticeMode;
  final String? practiceLabel;
  final int deferredReviewCount; // 防雪崩顺延的积压待复习词数
  final int selectedReviewCount; // 今日精选的最易忘待复习词数

  const StudyQueueState({
    this.isLoading = true,
    this.queueIds = const [],
    this.wordsCache = const {},
    this.cardsCache = const {},
    this.completedCount = 0,
    this.isAnswerVisible = false,
    this.studyMode = StudyMode.flashcard,
    this.undoStack = const [],
    this.cardShownAtMs = 0,
    this.cardEpoch = 0,
    this.isPracticeMode = false,
    this.practiceLabel,
    this.deferredReviewCount = 0,
    this.selectedReviewCount = 0,
  });

  Word? get currentWord =>
      queueIds.isEmpty ? null : wordsCache[queueIds.first];

  Word? get nextWord =>
      queueIds.length > 1 ? wordsCache[queueIds[1]] : null;

  UserCard? get currentCard {
    if (queueIds.isEmpty) return null;
    final id = queueIds.first;
    return cardsCache[id] ?? UserCard.initial(id);
  }

  bool get canUndo => undoStack.isNotEmpty;

  bool get isSessionFinished => !isLoading && queueIds.isEmpty;

  int get totalSessionTarget => completedCount + queueIds.length;

  double get progress {
    final total = totalSessionTarget;
    if (total <= 0) return 1.0;
    return (completedCount / total).clamp(0.0, 1.0);
  }

  Map<int, String> intervalPreviewsFor({
    SchedulerAlgorithm algorithm = SchedulerAlgorithm.fsrs,
    double desiredRetention = 0.90,
  }) {
    if (isPracticeMode) {
      return const {
        1: '本轮重练',
        2: '',
        3: '',
        4: '',
      };
    }
    final card = currentCard;
    if (card == null) return const {};
    return getIntervalPreviewsWithAlgorithm(
      card,
      algorithm: algorithm,
      desiredRetention: desiredRetention,
    );
  }

  Map<int, String> get currentIntervalPreviews => intervalPreviewsFor();

  StudyQueueState copyWith({
    bool? isLoading,
    List<int>? queueIds,
    Map<int, Word>? wordsCache,
    Map<int, UserCard>? cardsCache,
    int? completedCount,
    bool? isAnswerVisible,
    StudyMode? studyMode,
    List<UndoSnapshot>? undoStack,
    int? cardShownAtMs,
    int? cardEpoch,
    bool? isPracticeMode,
    String? practiceLabel,
    bool clearPracticeLabel = false,
    int? deferredReviewCount,
    int? selectedReviewCount,
  }) {
    return StudyQueueState(
      isLoading: isLoading ?? this.isLoading,
      queueIds: queueIds ?? this.queueIds,
      wordsCache: wordsCache ?? this.wordsCache,
      cardsCache: cardsCache ?? this.cardsCache,
      completedCount: completedCount ?? this.completedCount,
      isAnswerVisible: isAnswerVisible ?? this.isAnswerVisible,
      studyMode: studyMode ?? this.studyMode,
      undoStack: undoStack ?? this.undoStack,
      cardShownAtMs: cardShownAtMs ?? this.cardShownAtMs,
      cardEpoch: cardEpoch ?? this.cardEpoch,
      isPracticeMode: isPracticeMode ?? this.isPracticeMode,
      practiceLabel:
          clearPracticeLabel ? null : (practiceLabel ?? this.practiceLabel),
      deferredReviewCount: deferredReviewCount ?? this.deferredReviewCount,
      selectedReviewCount: selectedReviewCount ?? this.selectedReviewCount,
    );
  }
}

class StudyQueueNotifier extends Notifier<StudyQueueState> {
  Future<void>? _activeLoadFuture;
  Future<void> _persistChain = Future<void>.value();
  Timer? _feedAudioDebounceTimer;

  static const Duration _feedAudioDebounceDuration =
      Duration(milliseconds: 280);
  static const int _maxSingleCardResponseMs = 60000; // 单卡反应耗时封顶 60 秒

  // 切后台自动暂停反应计时器状态
  int _activeTimerStartMs = 0;
  int _accumulatedActiveMs = 0;
  bool _isTimerPaused = false;

  void _resetActiveCardTimer({int? nowMs}) {
    _activeTimerStartMs = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    _accumulatedActiveMs = 0;
    _isTimerPaused = false;
  }

  /// 应用进入后台/锁屏时暂停当前卡片反应耗时计时器
  void pauseCardTimer({int? nowMs}) {
    if (_isTimerPaused) return;
    final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (_activeTimerStartMs > 0) {
      _accumulatedActiveMs += math.max(0, ts - _activeTimerStartMs);
    }
    _isTimerPaused = true;
  }

  /// 应用回到前台时恢复当前卡片反应耗时计时器
  void resumeCardTimer({int? nowMs}) {
    if (!_isTimerPaused) return;
    _activeTimerStartMs = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    _isTimerPaused = false;
  }

  /// 读取当前卡片净活跃反应耗时（毫秒），扣除切后台暂停时段并封顶 60,000ms
  int currentActiveResponseMs({int? nowMs}) {
    final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    int total = _accumulatedActiveMs;
    if (!_isTimerPaused && _activeTimerStartMs > 0) {
      total += math.max(0, ts - _activeTimerStartMs);
    }
    return total.clamp(100, _maxSingleCardResponseMs);
  }

  @override
  StudyQueueState build() {
    ref.onDispose(() {
      _feedAudioDebounceTimer?.cancel();
    });
    _resetActiveCardTimer();
    Future.microtask(loadOrRestoreTodayQueue);
    return StudyQueueState(
      isLoading: true,
      cardShownAtMs: _activeTimerStartMs,
    );
  }

  /// 初始化或从杀后台快照无缝恢复今日队列
  Future<void> loadOrRestoreTodayQueue({bool forceRebuild = false}) {
    if (!forceRebuild && _activeLoadFuture != null) {
      return _activeLoadFuture!;
    }
    final future = _doLoadOrRestore(forceRebuild: forceRebuild);
    _activeLoadFuture = future;
    future.whenComplete(() {
      if (identical(_activeLoadFuture, future)) {
        _activeLoadFuture = null;
      }
    });
    return future;
  }

  Future<void> _doLoadOrRestore({required bool forceRebuild}) async {
    if (!ref.mounted) return;
    final prefs = ref.read(sharedPreferencesProvider);
    final settings = ref.read(settingsProvider);
    final db = DatabaseHelper.instance;

    await db.ensureSeedData();
    if (!ref.mounted) return;

    final now = DateTime.now();
    final rolloverHour = settings.dayRolloverHour;
    final todayKey =
        formatLogicalStudyDateKey(now, rolloverHour: rolloverHour);
    final todayStart = getLogicalDayStart(now, rolloverHour: rolloverHour);
    final todayEnd = getLogicalDayEnd(now, rolloverHour: rolloverHour);

    final savedDate = prefs.getString(kPrefQueueDate);
    final savedIdsJson = prefs.getString(kPrefQueueWordIds);
    final savedCompleted = prefs.getInt(kPrefQueueCompletedCount) ?? 0;
    final savedWordbookId = prefs.getInt(kPrefQueueWordbookId) ?? -1;
    final savedDeferred = prefs.getInt(kPrefQueueDeferredCount) ?? 0;
    final savedSelectedReview =
        prefs.getInt(kPrefQueueSelectedReviewCount) ?? 0;
    final activeWordbookId = settings.activeWordbookId;
    final activeWordbookKey = activeWordbookId ?? -1;

    List<int>? restoredIds;
    if (!forceRebuild &&
        savedDate == todayKey &&
        savedWordbookId == activeWordbookKey &&
        savedIdsJson != null) {
      try {
        final rawList = jsonDecode(savedIdsJson);
        if (rawList is List) {
          restoredIds = rawList.map((e) => (e as num).toInt()).toList();
        }
      } catch (_) {}
    }

    if (restoredIds != null) {
      // 过滤已被删除或已被斩掉的词条，保持原顺序无缝衔接
      var wordsMap = await db.getWordsByIds(restoredIds);
      var cardsMap = await db.getUserCardsByWordIds(restoredIds);
      if (!ref.mounted) return;
      var validQueue = restoredIds.where((id) {
        if (!wordsMap.containsKey(id)) return false;
        final card = cardsMap[id];
        return card == null || card.state != CardState.mastered;
      }).toList();

      // 若快照队列已空，额外核查是否存在 due_date <= 当前时间的待复习旧词，自动无缝切入复习
      if (validQueue.isEmpty) {
        final overdueIds = await db.getDueReviewWordIds(
          now.millisecondsSinceEpoch,
          wordbookId: activeWordbookId,
        );
        if (!ref.mounted) return;
        if (overdueIds.isNotEmpty) {
          validQueue = overdueIds;
          wordsMap = await db.getWordsByIds(validQueue);
          cardsMap = await db.getUserCardsByWordIds(validQueue);
          if (!ref.mounted) return;
        }
      }

      state = state.copyWith(
        isLoading: false,
        queueIds: validQueue,
        wordsCache: wordsMap,
        cardsCache: cardsMap,
        completedCount: savedCompleted,
        isAnswerVisible: false,
        isPracticeMode: false,
        clearPracticeLabel: true,
        deferredReviewCount: savedDeferred,
        selectedReviewCount: savedSelectedReview,
        cardShownAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      await _persistQueueSnapshot(
        todayKey,
        validQueue,
        savedCompleted,
        deferredReviewCount: savedDeferred,
        selectedReviewCount: savedSelectedReview,
      );
      _onCurrentCardReady();
      return;
    }

    // 解析当前词书排序方式（并结合全局乱序开关）
    String sortType = WordbookSortType.freq;
    int? effectiveWordbookId = activeWordbookId;
    if (effectiveWordbookId != null) {
      final book = await db.getWordbookById(effectiveWordbookId);
      if (book == null) {
        effectiveWordbookId = null;
        await ref.read(settingsProvider.notifier).setActiveWordbookId(null);
      } else {
        sortType = book.sortType;
      }
    }
    final bool useShuffle =
        settings.shuffleOrder || sortType == WordbookSortType.random;
    final String effectiveNewSortType =
        useShuffle ? WordbookSortType.random : sortType;

    // 1. 拉取所有到期复习词，并按防雪崩紧迫度算法精选 Top N（默认 50）
    final rawDueReviewIds = await db.getDueReviewWordIds(
      todayEnd.millisecondsSinceEpoch,
      wordbookId: effectiveWordbookId,
    );
    final dueCardsMap = await db.getUserCardsByWordIds(rawDueReviewIds);
    final (:selectedIds, :deferredCount) = selectUrgentReviewIds(
      dueWordIds: rawDueReviewIds,
      cardsByWordId: dueCardsMap,
      nowMs: now.millisecondsSinceEpoch,
      algorithm: settings.schedulerAlgorithm,
      reviewLimit: settings.dailyReviewLimit,
    );
    final dueReviewIds = List<int>.from(selectedIds);
    // 先按紧迫度筛出 Top N，再在开启乱序时对其随机打乱，避免形成固定前后词联想
    if (useShuffle && dueReviewIds.length > 1) {
      dueReviewIds.shuffle();
    }

    // 2. 拉取今日限额新词（开启乱序时随机抽取，打破 A-Z 顺序记忆幻觉）
    final learnedNewToday =
        await db.getTodayLearnedNewWordsCount(todayStart.millisecondsSinceEpoch);
    final remainingNewQuota =
        math.max(0, settings.dailyNewLimit - learnedNewToday);
    final newWordIds = await db.getNewWordIds(
      remainingNewQuota,
      wordbookId: effectiveWordbookId,
      sortType: effectiveNewSortType,
    );

    final interleaved = interleaveOneToTwo(
      newIds: newWordIds,
      reviewIds: dueReviewIds,
    );

    final wordsMap = await db.getWordsByIds(interleaved);
    final cardsMap = await db.getUserCardsByWordIds(interleaved);
    if (!ref.mounted) return;

    state = state.copyWith(
      isLoading: false,
      queueIds: interleaved,
      wordsCache: wordsMap,
      cardsCache: cardsMap,
      completedCount: 0,
      isAnswerVisible: false,
      undoStack: const [],
      isPracticeMode: false,
      clearPracticeLabel: true,
      deferredReviewCount: deferredCount,
      selectedReviewCount: dueReviewIds.length,
      cardShownAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    await _persistQueueSnapshot(
      todayKey,
      interleaved,
      0,
      deferredReviewCount: deferredCount,
      selectedReviewCount: dueReviewIds.length,
    );
    _onCurrentCardReady();
  }

  /// 防雪崩紧迫度排序与截断（Top N 最易遗忘）：
  /// - FSRS 模式：按当前可提取性 R 升序（越低越容易忘），相同时按 lapses 降序；
  /// - SM-2 模式：按逾期紧迫度 overdueRatio = elapsedDays / max(interval, 1) 降序，
  ///   次级按 lapses 降序、easeFactor 升序。
  static ({List<int> selectedIds, int deferredCount}) selectUrgentReviewIds({
    required List<int> dueWordIds,
    required Map<int, UserCard> cardsByWordId,
    required int nowMs,
    required SchedulerAlgorithm algorithm,
    required int reviewLimit,
  }) {
    if (dueWordIds.isEmpty) {
      return (selectedIds: const [], deferredCount: 0);
    }

    final sorted = List<int>.from(dueWordIds);
    double elapsedDaysOf(UserCard? card) {
      if (card == null || card.lastReviewDate == null) return 0.0;
      return math.max(0.0, (nowMs - card.lastReviewDate!) / kMillisPerDay);
    }

    if (algorithm == SchedulerAlgorithm.fsrs) {
      sorted.sort((a, b) {
        final ca = cardsByWordId[a];
        final cb = cardsByWordId[b];
        final ra = ca == null
            ? 0.0
            : fsrsRetrievability(
                elapsedDays: elapsedDaysOf(ca),
                stability: ca.effectiveStability,
              );
        final rb = cb == null
            ? 0.0
            : fsrsRetrievability(
                elapsedDays: elapsedDaysOf(cb),
                stability: cb.effectiveStability,
              );
        if ((ra - rb).abs() > 1e-6) {
          return ra.compareTo(rb); // R 越低越容易忘，越靠前
        }
        final la = ca?.lapses ?? 0;
        final lb = cb?.lapses ?? 0;
        if (la != lb) return lb.compareTo(la); // lapses 多的靠前
        return (ca?.dueDate ?? 0).compareTo(cb?.dueDate ?? 0);
      });
    } else {
      sorted.sort((a, b) {
        final ca = cardsByWordId[a];
        final cb = cardsByWordId[b];
        final ratioA = elapsedDaysOf(ca) / math.max(1, ca?.intervalDays ?? 1);
        final ratioB = elapsedDaysOf(cb) / math.max(1, cb?.intervalDays ?? 1);
        if ((ratioA - ratioB).abs() > 1e-6) {
          return ratioB.compareTo(ratioA); // overdueRatio 越高越紧急
        }
        final la = ca?.lapses ?? 0;
        final lb = cb?.lapses ?? 0;
        if (la != lb) return lb.compareTo(la);
        final efA = ca?.easeFactor ?? 2.5;
        final efB = cb?.easeFactor ?? 2.5;
        return efA.compareTo(efB); // easeFactor 越低越难记，越靠前
      });
    }

    if (reviewLimit > 0 && sorted.length > reviewLimit) {
      return (
        selectedIds: sorted.sublist(0, reviewLimit),
        deferredCount: sorted.length - reviewLimit,
      );
    }
    return (selectedIds: sorted, deferredCount: 0);
  }

  /// 按 1 个新词 : 2 个复习词 的比例穿插混排
  static List<int> interleaveOneToTwo({
    required List<int> newIds,
    required List<int> reviewIds,
  }) {
    final List<int> result = [];
    final Set<int> seen = {};
    int rIdx = 0;
    int nIdx = 0;

    while (rIdx < reviewIds.length || nIdx < newIds.length) {
      for (int k = 0; k < 2 && rIdx < reviewIds.length; k++) {
        final id = reviewIds[rIdx++];
        if (seen.add(id)) result.add(id);
      }
      if (nIdx < newIds.length) {
        final id = newIds[nIdx++];
        if (seen.add(id)) result.add(id);
      }
    }
    return result;
  }

  /// 额外再加一组新词（供今日全部完成后想继续加练的用户使用）
  Future<int> addExtraNewWords(int extraCount) async {
    final db = DatabaseHelper.instance;
    final activeBookId = ref.read(settingsProvider).activeWordbookId;
    String sortType = WordbookSortType.freq;
    if (activeBookId != null) {
      final book = await db.getWordbookById(activeBookId);
      if (book != null) {
        sortType = book.sortType;
      }
    }
    final moreIds = await db.getNewWordIds(
      extraCount,
      wordbookId: activeBookId,
      sortType: sortType,
    );
    final existingSet = state.queueIds.toSet();
    final filtered = moreIds.where((id) => !existingSet.contains(id)).toList();
    if (filtered.isEmpty) return 0;

    final newWords = await db.getWordsByIds(filtered);
    final newCards = await db.getUserCardsByWordIds(filtered);
    if (!ref.mounted) return 0;

    final updatedQueue = [...state.queueIds, ...filtered];
    final mergedWords = {...state.wordsCache, ...newWords};
    final mergedCards = {...state.cardsCache, ...newCards};

    state = state.copyWith(
      queueIds: updatedQueue,
      wordsCache: mergedWords,
      cardsCache: mergedCards,
      isAnswerVisible: false,
      isPracticeMode: false,
      clearPracticeLabel: true,
      cardShownAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    final todayKey = DatabaseHelper.formatDateKey(DateTime.now());
    await _persistQueueSnapshot(todayKey, updatedQueue, state.completedCount);
    _onCurrentCardReady();
    return filtered.length;
  }

  /// 自由巩固复习（模式 1）：复习今天刚学过的词，不覆盖/不污染原有调度间隔
  Future<int> startPracticeTodayReviewed() async {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final activeBookId = ref.read(settingsProvider).activeWordbookId;
    final ids = await DatabaseHelper.instance.getTodayReviewedWordIds(
      todayStart.millisecondsSinceEpoch,
      wordbookId: activeBookId,
    );
    return _enterPracticeQueue(ids, label: '巩固模式 · 今日已学');
  }

  /// 自由巩固复习（模式 2）：提前复习未来 3 天内到期的词，不覆盖/不污染原有调度间隔
  Future<int> startPracticeUpcoming3Days() async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final activeBookId = ref.read(settingsProvider).activeWordbookId;
    final ids = await DatabaseHelper.instance.getUpcomingDueWordIds(
      nowMs + 3 * kMillisPerDay,
      wordbookId: activeBookId,
    );
    return _enterPracticeQueue(ids, label: '巩固模式 · 未来3天到期');
  }

  Future<int> _enterPracticeQueue(
    List<int> wordIds, {
    required String label,
  }) async {
    if (wordIds.isEmpty) return 0;
    final db = DatabaseHelper.instance;
    final wordsMap = await db.getWordsByIds(wordIds);
    final cardsMap = await db.getUserCardsByWordIds(wordIds);
    if (!ref.mounted) return 0;

    final validIds = wordIds.where(wordsMap.containsKey).toList();
    if (validIds.isEmpty) return 0;

    state = state.copyWith(
      isLoading: false,
      queueIds: validIds,
      wordsCache: wordsMap,
      cardsCache: cardsMap,
      completedCount: 0,
      isAnswerVisible: false,
      undoStack: const [],
      isPracticeMode: true,
      practiceLabel: label,
      cardShownAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _onCurrentCardReady();
    return validIds.length;
  }

  /// 退出自由巩固模式，恢复今日正式学习队列状态
  Future<void> exitPracticeMode() async {
    if (!state.isPracticeMode) return;
    await loadOrRestoreTodayQueue(forceRebuild: false);
  }

  /// 当词库页编辑某个单词后，立即同步刷新当前队列中的词条缓存
  void syncEditedWord(Word updatedWord) {
    final id = updatedWord.id;
    if (id == null) return;
    if (!state.wordsCache.containsKey(id)) return;
    final updatedCache = {...state.wordsCache, id: updatedWord};
    state = state.copyWith(wordsCache: updatedCache);
  }

  /// 当词库页删除某个单词后，安全将其从当前队列与缓存中移除
  Future<void> removeDeletedWord(int wordId) async {
    final inQueue = state.queueIds.contains(wordId);
    final inCache = state.wordsCache.containsKey(wordId);
    if (!inQueue && !inCache) return;

    final nextQueue = state.queueIds.where((id) => id != wordId).toList();
    final nextWords = Map<int, Word>.from(state.wordsCache)..remove(wordId);
    final nextCards = Map<int, UserCard>.from(state.cardsCache)..remove(wordId);
    final nextUndo =
        state.undoStack.where((snap) => snap.wordId != wordId).toList();

    state = state.copyWith(
      queueIds: nextQueue,
      wordsCache: nextWords,
      cardsCache: nextCards,
      undoStack: nextUndo,
      isAnswerVisible: false,
      cardShownAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    if (!state.isPracticeMode) {
      final todayKey = DatabaseHelper.formatDateKey(DateTime.now());
      await _persistQueueSnapshot(todayKey, nextQueue, state.completedCount);
    }
    _onCurrentCardReady();
  }

  void showAnswer() {
    if (!state.isAnswerVisible) {
      state = state.copyWith(isAnswerVisible: true);
    }
  }

  void toggleFlip() {
    state = state.copyWith(isAnswerVisible: !state.isAnswerVisible);
  }

  void setStudyMode(StudyMode mode) {
    if (state.studyMode == mode) return;
    state = state.copyWith(
      studyMode: mode,
      isAnswerVisible: false,
      cardShownAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<void> speakCurrentWord() async {
    final word = state.currentWord;
    if (word != null) {
      await AudioService.instance.speakWord(word);
    }
  }

  /// 对当前词条评分（1: 忘记, 2: 模糊, 3: 认识, 4: 简单）
  /// 核心时序：在调用当帧内**同步**推进队列索引并重置翻面状态，消除切词空窗期闪现；
  /// SQLite 写入、SRS 状态落盘与队列快照持久化则在串行后台队列中异步执行。
  Future<void> rateCurrentCard(int rating) {
    if (state.queueIds.isEmpty) return Future<void>.value();
    final wordId = state.queueIds.first;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final db = DatabaseHelper.instance;

    final prevQueue = List<int>.from(state.queueIds);
    final prevCompleted = state.completedCount;

    // 自由巩固模式：仅做本轮练习，不写入 user_cards / review_logs，绝不污染调度间隔
    if (state.isPracticeMode) {
      final nextQueue = List<int>.from(state.queueIds)..removeAt(0);
      int nextCompleted = prevCompleted;
      if (rating == 1) {
        final insertIdx = math.min(3, nextQueue.length);
        nextQueue.insert(insertIdx, wordId);
      } else {
        nextCompleted = prevCompleted + 1;
      }

      final snapshot = UndoSnapshot(
        wordId: wordId,
        previousCard: state.cardsCache[wordId],
        insertedReviewLogId: null,
        previousQueueIds: prevQueue,
        previousCompletedCount: prevCompleted,
        isPracticeAction: true,
      );
      final updatedUndo = [...state.undoStack, snapshot];
      if (updatedUndo.length > 10) updatedUndo.removeAt(0);

      final finishedPractice = nextQueue.isEmpty;
      state = state.copyWith(
        queueIds: nextQueue,
        completedCount: nextCompleted,
        isAnswerVisible: false,
        undoStack: updatedUndo,
        cardEpoch: state.cardEpoch + 1,
        isPracticeMode: !finishedPractice,
        clearPracticeLabel: finishedPractice,
        cardShownAtMs: nowMs,
      );
      _onCurrentCardReady();
      return Future<void>.value();
    }

    // 1. 同步乐观计算下一张卡片与 SRS 状态（零 await，确保同帧切换无闪现）
    final cachedPrevCard = state.cardsCache[wordId];
    final baseCard = cachedPrevCard ?? UserCard.initial(wordId, nowMs: nowMs);

    final double elapsedDays = baseCard.lastReviewDate == null
        ? 0.0
        : math.max(0.0, (nowMs - baseCard.lastReviewDate!) / kMillisPerDay);
    final int responseMs = currentActiveResponseMs(nowMs: nowMs);
    _resetActiveCardTimer(nowMs: nowMs);

    final settings = ref.read(settingsProvider);
    final scheduledCard = scheduleCardWithAlgorithm(
      baseCard,
      rating,
      nowMs,
      algorithm: settings.schedulerAlgorithm,
      desiredRetention: settings.desiredRetention,
    );
    final reviewLog = ReviewLog(
      wordId: wordId,
      rating: rating,
      reviewTime: nowMs,
      elapsedDays: double.parse(elapsedDays.toStringAsFixed(3)),
      scheduledDays: scheduledCard.intervalDays,
      responseMs: responseMs,
    );

    final nextQueue = List<int>.from(state.queueIds)..removeAt(0);
    int nextCompleted = prevCompleted;
    if (rating == 1) {
      // 错词重插机制：插入到当前剩余队列的第 3 个位置之后（不足 3 个放队尾）
      final insertIdx = math.min(3, nextQueue.length);
      nextQueue.insert(insertIdx, wordId);
    } else {
      nextCompleted = prevCompleted + 1;
    }

    final snapshot = UndoSnapshot(
      wordId: wordId,
      previousCard: cachedPrevCard,
      insertedReviewLogId: null,
      previousQueueIds: prevQueue,
      previousCompletedCount: prevCompleted,
    );

    final updatedUndo = [...state.undoStack, snapshot];
    if (updatedUndo.length > 10) {
      updatedUndo.removeAt(0);
    }

    state = state.copyWith(
      queueIds: nextQueue,
      cardsCache: {...state.cardsCache, wordId: scheduledCard},
      completedCount: nextCompleted,
      isAnswerVisible: false,
      undoStack: updatedUndo,
      cardEpoch: state.cardEpoch + 1,
      cardShownAtMs: nowMs,
    );

    _onCurrentCardReady();

    // 2. 后台串行落盘 SQLite + 队列快照，并在队空时异步衔接 overdue 复习词
    final todayKey = formatLogicalStudyDateKey(
      DateTime.now(),
      rolloverHour: settings.dayRolloverHour,
    );
    final activeBookId = settings.activeWordbookId;
    final task = _persistChain.then((_) async {
      if (!ref.mounted) return;
      final (savedCard, insertedLogId) = await db.saveReviewTransaction(
        updatedCard: scheduledCard,
        log: reviewLog,
      );
      snapshot.insertedReviewLogId = insertedLogId;
      if (!ref.mounted) return;

      // 同步回填数据库生成的自增 id（不触发队列复位）
      if (state.cardsCache[wordId]?.id != savedCard.id) {
        state = state.copyWith(
          cardsCache: {...state.cardsCache, wordId: savedCard},
        );
      }

      List<int> persistQueue = nextQueue;
      if (nextQueue.isEmpty && state.queueIds.isEmpty && !state.isPracticeMode) {
        final overdueIds = await db.getDueReviewWordIds(
          nowMs,
          wordbookId: activeBookId,
        );
        if (!ref.mounted) return;
        if (overdueIds.isNotEmpty) {
          final extraWords = await db.getWordsByIds(overdueIds);
          final extraCards = await db.getUserCardsByWordIds(overdueIds);
          if (!ref.mounted) return;
          persistQueue = overdueIds;
          state = state.copyWith(
            queueIds: overdueIds,
            wordsCache: {...state.wordsCache, ...extraWords},
            cardsCache: {...state.cardsCache, ...extraCards},
            isAnswerVisible: false,
            cardEpoch: state.cardEpoch + 1,
            cardShownAtMs: DateTime.now().millisecondsSinceEpoch,
          );
          _onCurrentCardReady();
        }
      }

      await _persistQueueSnapshot(todayKey, persistQueue, nextCompleted);
    });
    _persistChain = task.catchError((_) {});
    return task;
  }

  /// 斩词：直接将 state 标记为 mastered 并移出队列，支持撤销
  Future<void> masterCurrentWord() async {
    if (state.queueIds.isEmpty) return;
    final wordId = state.queueIds.first;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final db = DatabaseHelper.instance;

    final persistedPrevCard = await db.getUserCardByWordId(wordId);
    final savedCard = await db.markWordMastered(wordId, nowMs);
    if (!ref.mounted) return;

    final prevQueue = List<int>.from(state.queueIds);
    final prevCompleted = state.completedCount;

    // 队列中若还包含重复重插的该词，一并移除
    var nextQueue = state.queueIds.where((id) => id != wordId).toList();
    final nextCompleted = prevCompleted + 1;
    var updatedWordsCache = Map<int, Word>.from(state.wordsCache);
    var updatedCardsCache = {...state.cardsCache, wordId: savedCard};

    if (nextQueue.isEmpty && !state.isPracticeMode) {
      final activeBookId = ref.read(settingsProvider).activeWordbookId;
      final overdueIds = await db.getDueReviewWordIds(
        nowMs,
        wordbookId: activeBookId,
      );
      if (!ref.mounted) return;
      if (overdueIds.isNotEmpty) {
        nextQueue = overdueIds;
        final extraWords = await db.getWordsByIds(overdueIds);
        final extraCards = await db.getUserCardsByWordIds(overdueIds);
        if (!ref.mounted) return;
        updatedWordsCache = {...updatedWordsCache, ...extraWords};
        updatedCardsCache = {...updatedCardsCache, ...extraCards};
      }
    }

    final snapshot = UndoSnapshot(
      wordId: wordId,
      previousCard: persistedPrevCard,
      insertedReviewLogId: null,
      previousQueueIds: prevQueue,
      previousCompletedCount: prevCompleted,
    );

    final updatedUndo = [...state.undoStack, snapshot];
    if (updatedUndo.length > 10) {
      updatedUndo.removeAt(0);
    }

    state = state.copyWith(
      queueIds: nextQueue,
      wordsCache: updatedWordsCache,
      cardsCache: updatedCardsCache,
      completedCount: nextCompleted,
      isAnswerVisible: false,
      undoStack: updatedUndo,
      cardShownAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    final todayKey = DatabaseHelper.formatDateKey(DateTime.now());
    await _persistQueueSnapshot(todayKey, nextQueue, nextCompleted);
    _onCurrentCardReady();
  }

  /// 撤销最近一步评分或斩词操作（支持连续回退最多 10 步）
  Future<bool> undoLastAction() async {
    // 等待可能尚未落盘的乐观评分写入完成，确保精确拿到 insertedReviewLogId 再回滚
    await _persistChain;
    if (!ref.mounted || state.undoStack.isEmpty) return false;
    final db = DatabaseHelper.instance;
    final last = state.undoStack.last;

    if (!last.isPracticeAction) {
      await db.rollbackOperation(
        wordId: last.wordId,
        previousCard: last.previousCard,
        reviewLogIdToDelete: last.insertedReviewLogId,
      );
      if (!ref.mounted) return false;
    }

    final updatedUndo =
        state.undoStack.sublist(0, state.undoStack.length - 1);
    final updatedCardsCache = Map<int, UserCard>.from(state.cardsCache);
    if (!last.isPracticeAction) {
      if (last.previousCard == null) {
        updatedCardsCache.remove(last.wordId);
      } else {
        updatedCardsCache[last.wordId] = last.previousCard!;
      }
    }

    // 确保回退的词条仍在缓存中
    final updatedWordsCache = Map<int, Word>.from(state.wordsCache);
    if (!updatedWordsCache.containsKey(last.wordId)) {
      final w = await db.getWordById(last.wordId);
      if (!ref.mounted) return false;
      if (w != null) {
        updatedWordsCache[last.wordId] = w;
      }
    }

    state = state.copyWith(
      queueIds: last.previousQueueIds,
      wordsCache: updatedWordsCache,
      cardsCache: updatedCardsCache,
      completedCount: last.previousCompletedCount,
      isAnswerVisible: false,
      undoStack: updatedUndo,
      cardEpoch: state.cardEpoch + 1,
      isPracticeMode: last.isPracticeAction ? true : state.isPracticeMode,
      cardShownAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    if (!last.isPracticeAction) {
      final todayKey = formatLogicalStudyDateKey(
        DateTime.now(),
        rolloverHour: ref.read(settingsProvider).dayRolloverHour,
      );
      await _persistQueueSnapshot(
        todayKey,
        last.previousQueueIds,
        last.previousCompletedCount,
      );
    }
    _resetActiveCardTimer();
    _onCurrentCardReady();
    return true;
  }

  Future<void> _persistQueueSnapshot(
    String dateKey,
    List<int> queueIds,
    int completedCount, {
    int? deferredReviewCount,
    int? selectedReviewCount,
  }) async {
    final prefs = ref.read(sharedPreferencesProvider);
    final activeBookId = ref.read(settingsProvider).activeWordbookId;
    await prefs.setString(kPrefQueueDate, dateKey);
    await prefs.setString(kPrefQueueWordIds, jsonEncode(queueIds));
    await prefs.setInt(kPrefQueueCompletedCount, completedCount);
    await prefs.setInt(kPrefQueueWordbookId, activeBookId ?? -1);
    await prefs.setInt(
      kPrefQueueDeferredCount,
      deferredReviewCount ?? state.deferredReviewCount,
    );
    await prefs.setInt(
      kPrefQueueSelectedReviewCount,
      selectedReviewCount ?? state.selectedReviewCount,
    );
  }

  void _onCurrentCardReady() {
    _feedAudioDebounceTimer?.cancel();
    if (state.queueIds.isEmpty) return;

    void triggerAudioAndPreload() {
      if (!ref.mounted || state.queueIds.isEmpty) return;
      final settings = ref.read(settingsProvider);
      final current = state.currentWord;

      // 预加载接下来 2 个词条的在线音频
      final upcomingWords = state.queueIds
          .skip(1)
          .take(2)
          .map((id) => state.wordsCache[id])
          .whereType<Word>()
          .toList();
      unawaited(AudioService.instance.preloadUpcoming(upcomingWords));

      // 自动朗读（卡片模式与无痛刷词流模式下自动朗读当前单词）
      if (settings.autoPlayAudio &&
          (state.studyMode == StudyMode.flashcard ||
              state.studyMode == StudyMode.verticalFeed) &&
          current != null) {
        unawaited(AudioService.instance.speakWord(current));
      }
    }

    // 刷词流模式加入 280ms 防抖：快速连续上滑时不堆叠 TTS / 音频预加载，停稳后才触发
    if (state.studyMode == StudyMode.verticalFeed) {
      _feedAudioDebounceTimer = Timer(
        _feedAudioDebounceDuration,
        triggerAudioAndPreload,
      );
      return;
    }

    triggerAudioAndPreload();
  }
}

final studyQueueProvider =
    NotifierProvider<StudyQueueNotifier, StudyQueueState>(
  StudyQueueNotifier.new,
);
