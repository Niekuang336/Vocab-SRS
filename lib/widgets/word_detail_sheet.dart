import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/user_card.dart';
import '../models/word.dart';
import '../providers/theme_provider.dart';
import 'retrievability_chart.dart';

/// 弹出统一的多 Tab 单词详情底部抽屉
Future<void> showWordDetailSheet(
  BuildContext context, {
  required Word word,
  UserCard? card,
  double desiredRetention = 0.90,
  VoidCallback? onSpeak,
}) {
  HapticFeedback.selectionClick();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => WordDetailSheet(
      word: word,
      card: card,
      desiredRetention: desiredRetention,
      onSpeak: onSpeak,
    ),
  );
}

class WordDetailSheet extends StatelessWidget {
  final Word word;
  final UserCard? card;
  final double desiredRetention;
  final VoidCallback? onSpeak;

  const WordDetailSheet({
    super.key,
    required this.word,
    this.card,
    this.desiredRetention = 0.90,
    this.onSpeak,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sheetBg = p.cardSurface;
    final primaryAccent = p.accent;

    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      minChildSize: 0.42,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, scrollController) {
        return DefaultTabController(
          length: 5,
          child: Container(
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              border: Border.all(
                color: p.cardBorder,
              ),
            ),
            child: Column(
              children: [
                // 拖拽指示条
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 6),
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: p.cardBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                // 头部：单词、音标、权威分级胶囊与朗读按钮
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              word.spelling,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          if (onSpeak != null)
                            Material(
                              color: p.posTagBg,
                              shape: const CircleBorder(),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: onSpeak,
                                child: Padding(
                                  padding: const EdgeInsets.all(9),
                                  child: Icon(
                                    Icons.volume_up_rounded,
                                    size: 20,
                                    color: p.posTagFg,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            word.phoneticUk != null &&
                                    word.phoneticUk!.isNotEmpty &&
                                    word.phoneticUk != word.phonetic
                                ? '美 ${word.phonetic}  ·  英 ${word.phoneticUk}'
                                : word.phonetic,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: p.textSecondary,
                            ),
                          ),
                          if (word.cefr != null)
                            _buildBadge(context, 'CEFR ${word.cefr}', primaryAccent),
                          if (word.freq != null)
                            _buildBadge(
                              context,
                              '词频 #${word.freq}',
                              p.ratingGood,
                            ),
                          if (word.collins != null)
                            _buildBadge(
                              context,
                              '柯林斯 ${'★' * word.collins!.clamp(1, 5)}',
                              p.ratingHard,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                // 5 维扩展 TabBar
                TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  labelColor: primaryAccent,
                  unselectedLabelColor: p.textSecondary,
                  indicatorColor: primaryAccent,
                  indicatorSize: TabBarIndicatorSize.label,
                  labelStyle: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                  tabs: const [
                    Tab(text: '释义例句'),
                    Tab(text: '词根词缀'),
                    Tab(text: '派生词'),
                    Tab(text: '词态变化'),
                    Tab(text: '同反义词'),
                  ],
                ),
                Divider(
                  height: 1,
                  color: p.cardBorder,
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _buildBasicTab(context, scrollController, primaryAccent),
                      _buildEtymologyTab(context),
                      _buildDerivativesTab(context, primaryAccent),
                      _buildExchangesTab(context, primaryAccent),
                      _buildSynonymsAntonymsTab(context),
                    ],
                  ),
                ),
                if (card != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: p.cardBorder),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          card!.stability != null
                              ? '记忆状态：${_stateLabel(card!.state)}  ·  稳定性 S=${card!.stability!.toStringAsFixed(1)}天  ·  难度 D=${(card!.difficulty ?? 5.0).toStringAsFixed(1)}  ·  间隔 ${card!.intervalDays} 天'
                              : '记忆状态：${_stateLabel(card!.state)}  ·  EF ${card!.easeFactor.toStringAsFixed(2)}  ·  连续正确 ${card!.repetitions} 次  ·  间隔 ${card!.intervalDays} 天',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.textSecondary,
                          ),
                        ),
                        if (card!.lastReviewDate != null) ...[
                          const SizedBox(height: 6),
                          RetrievabilityChart(
                            stability: card!.effectiveStability,
                            desiredRetention: desiredRetention,
                            height: 92,
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBasicTab(
    BuildContext context,
    ScrollController controller,
    Color accent,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF22252E) : const Color(0xFFF8FAFC);

    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: [
        if (word.definitions.isNotEmpty) ...[
          for (final def in word.definitions)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            def.partOfSpeech,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                        if (def.posPercent != null) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: (def.posPercent! / 100.0).clamp(0.0, 1.0),
                                minHeight: 5,
                                backgroundColor: isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : const Color(0xFFE2E8F0),
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(accent),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${def.posPercent}%',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (int i = 0; i < def.meanings.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          '${i + 1}. ${def.meanings[i]}',
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.45,
                            fontWeight: FontWeight.w500,
                            color: isDark
                                ? const Color(0xFFF3F4F6)
                                : const Color(0xFF1E293B),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    word.partOfSpeech,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    word.meaning,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                      color: isDark
                          ? const Color(0xFFF3F4F6)
                          : const Color(0xFF1E293B),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (word.examples.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            '双语例句',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: isDark
                  ? const Color(0xFF94A3B8)
                  : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 8),
          for (final ex in word.examples)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildHighlightedSentence(context, ex.en, accent),
                    const SizedBox(height: 5),
                    Text(
                      ex.zh,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: isDark
                            ? const Color(0xFF9CA3AF)
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildHighlightedSentence(
    BuildContext context,
    String sentence,
    Color highlightColor,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseStyle = TextStyle(
      fontSize: 14,
      height: 1.45,
      fontWeight: FontWeight.w500,
      color: isDark ? const Color(0xFFE5E7EB) : const Color(0xFF1E293B),
    );
    final escaped = RegExp.escape(word.spelling.trim());
    if (escaped.isEmpty) {
      return Text(sentence, style: baseStyle);
    }
    final regex = RegExp(r'\b' + escaped + r'[a-z]*\b', caseSensitive: false);
    final matches = regex.allMatches(sentence).toList();
    if (matches.isEmpty) {
      return Text(sentence, style: baseStyle);
    }

    final spans = <TextSpan>[];
    int last = 0;
    for (final m in matches) {
      if (m.start > last) {
        spans.add(TextSpan(text: sentence.substring(last, m.start)));
      }
      spans.add(
        TextSpan(
          text: sentence.substring(m.start, m.end),
          style: TextStyle(
            color: highlightColor,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
      last = m.end;
    }
    if (last < sentence.length) {
      spans.add(TextSpan(text: sentence.substring(last)));
    }
    return RichText(text: TextSpan(style: baseStyle, children: spans));
  }

  Widget _buildEtymologyTab(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (word.etymology == null || word.etymology!.trim().isEmpty) {
      return _buildEmptyPlaceholder(context, '该词条暂无词根词缀解析');
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF232634) : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark
                  ? const Color(0xFF303548)
                  : const Color(0xFFE2E8F0),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.account_tree_outlined,
                size: 20,
                color: isDark
                    ? const Color(0xFFFBBF24)
                    : const Color(0xFFD97706),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  word.etymology!,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.55,
                    color: isDark
                        ? const Color(0xFFE5E7EB)
                        : const Color(0xFF334155),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDerivativesTab(BuildContext context, Color accent) {
    if (word.derivatives.isEmpty) {
      return _buildEmptyPlaceholder(context, '该词条暂无派生词串记数据');
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          '同根派生词串记（以熟记生）',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: word.derivatives
              .map(
                (d) => Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    d,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  Widget _buildExchangesTab(BuildContext context, Color accent) {
    if (word.exchanges.isEmpty) {
      return _buildEmptyPlaceholder(context, '该词条暂无词态变化数据');
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF22252E) : const Color(0xFFF8FAFC);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: word.exchanges.entries
              .map(
                (e) => Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        e.key,
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        e.value,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  Widget _buildSynonymsAntonymsTab(BuildContext context) {
    if (word.synonyms.isEmpty && word.antonyms.isEmpty) {
      return _buildEmptyPlaceholder(context, '该词条暂无同反义词数据');
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final synColor =
        isDark ? const Color(0xFF34D399) : const Color(0xFF2E7D32);
    final antColor =
        isDark ? const Color(0xFFF87171) : const Color(0xFFC62828);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (word.synonyms.isNotEmpty) ...[
          Text(
            '近义词 / 同义词',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: synColor,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: word.synonyms
                .map((s) => _buildBadge(context, s, synColor, large: true))
                .toList(),
          ),
          const SizedBox(height: 18),
        ],
        if (word.antonyms.isNotEmpty) ...[
          Text(
            '反义词',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: antColor,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: word.antonyms
                .map((a) => _buildBadge(context, a, antColor, large: true))
                .toList(),
          ),
        ],
      ],
    );
  }

  Widget _buildEmptyPlaceholder(BuildContext context, String text) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13.5,
          color: isDark ? const Color(0xFF6B7280) : const Color(0xFF9CA3AF),
        ),
      ),
    );
  }

  Widget _buildBadge(
    BuildContext context,
    String text,
    Color color, {
    bool large = false,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: large ? 12 : 8,
        vertical: large ? 6 : 2.5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(large ? 10 : 7),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: large ? 13.5 : 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  String _stateLabel(String state) {
    return switch (state) {
      CardState.mastered => '已斩',
      CardState.review => '复习中',
      CardState.learning => '学习中',
      _ => '未学',
    };
  }
}
