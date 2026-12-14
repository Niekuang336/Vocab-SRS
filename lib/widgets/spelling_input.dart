import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/word.dart';

class SpellingInput extends StatefulWidget {
  final Word word;
  final bool isSubmitted;
  final VoidCallback onSpeak;
  final ValueChanged<bool> onSubmitted; // true = 拼写完全正确, false = 有误

  const SpellingInput({
    super.key,
    required this.word,
    required this.isSubmitted,
    required this.onSpeak,
    required this.onSubmitted,
  });

  @override
  State<SpellingInput> createState() => _SpellingInputState();
}

class _SpellingInputState extends State<SpellingInput> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  String _submittedText = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.isSubmitted) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  void didUpdateWidget(covariant SpellingInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.word.id != widget.word.id) {
      _controller.clear();
      _submittedText = '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.isSubmitted) {
          _focusNode.requestFocus();
        }
      });
    } else if (oldWidget.isSubmitted && !widget.isSubmitted) {
      _controller.clear();
      _submittedText = '';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.isSubmitted) return;
    final typed = _controller.text.trim();
    if (typed.isEmpty) return;

    HapticFeedback.selectionClick();
    setState(() {
      _submittedText = typed;
    });
    _focusNode.unfocus();
    final isExact =
        typed.toLowerCase() == widget.word.spelling.trim().toLowerCase();
    widget.onSubmitted(isExact);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final target = widget.word.spelling.trim();
    final firstLetter = target.isNotEmpty ? target[0] : '';

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.06),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer
                        .withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    widget.word.partOfSpeech,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '首字母 $firstLetter...（共 ${target.length} 个字母）',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                IconButton.filledTonal(
                  onPressed: widget.onSpeak,
                  tooltip: '听发音拼写',
                  icon: const Icon(Icons.volume_up_rounded),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              widget.word.meaning,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _controller,
              focusNode: _focusNode,
              enabled: !widget.isSubmitted,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
              decoration: InputDecoration(
                hintText: '输入英文单词拼写...',
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                suffixIcon: !widget.isSubmitted
                    ? IconButton(
                        onPressed: _submit,
                        icon: const Icon(Icons.check_circle_rounded),
                        tooltip: '提交校验',
                      )
                    : null,
              ),
              onSubmitted: (_) => _submit(),
            ),
            if (!widget.isSubmitted) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.tonalIcon(
                  onPressed: _submit,
                  icon: const Icon(Icons.spellcheck_rounded),
                  label: const Text(
                    '核对拼写',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
            if (widget.isSubmitted) ...[
              const SizedBox(height: 20),
              _buildDiffComparison(context, target, _submittedText),
              if (widget.word.examples.isNotEmpty) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.word.examples.first.en,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.word.examples.first.zh,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  /// 逐字母标红 / 标绿对比展示
  Widget _buildDiffComparison(
    BuildContext context,
    String target,
    String typed,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final okColor =
        isDark ? const Color(0xFF81C995) : const Color(0xFF2E7D32);
    final errColor =
        isDark ? const Color(0xFFF28B82) : const Color(0xFFC62828);

    final isExact = target.toLowerCase() == typed.toLowerCase();
    final maxLen = math.max(target.length, typed.length);
    final List<TextSpan> typedSpans = [];

    for (int i = 0; i < maxLen; i++) {
      final tChar = i < target.length ? target[i] : '';
      final uChar = i < typed.length ? typed[i] : '_';
      final match = i < target.length &&
          i < typed.length &&
          tChar.toLowerCase() == uChar.toLowerCase();

      typedSpans.add(
        TextSpan(
          text: uChar,
          style: TextStyle(
            color: match ? okColor : errColor,
            fontWeight: FontWeight.w800,
            fontSize: 22,
            letterSpacing: 1.5,
            decoration: match ? TextDecoration.none : TextDecoration.underline,
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (isExact ? okColor : errColor).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: (isExact ? okColor : errColor).withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isExact ? Icons.check_circle_rounded : Icons.error_rounded,
                color: isExact ? okColor : errColor,
                size: 20,
              ),
              const SizedBox(width: 6),
              Text(
                isExact ? '拼写完全正确！请根据熟练度评分' : '拼写存在差异，请对照记忆后评分',
                style: TextStyle(
                  color: isExact ? okColor : errColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text('你的输入：', style: theme.textTheme.labelSmall),
          const SizedBox(height: 2),
          RichText(text: TextSpan(children: typedSpans)),
          if (!isExact) ...[
            const SizedBox(height: 8),
            Text('正确拼写：', style: theme.textTheme.labelSmall),
            const SizedBox(height: 2),
            Text(
              '$target  ${widget.word.phonetic}',
              style: TextStyle(
                color: okColor,
                fontSize: 21,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
