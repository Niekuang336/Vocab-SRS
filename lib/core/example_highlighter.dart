import 'package:material_ui/material_ui.dart';

/// 构建自动高亮目标单词（及其常见词形变化）的英文例句富文本 TextSpan。
/// 支持：原形、-s/-es、-ed/-d、-ing、去 e 加 -ing/-ed/-er/-est、
/// 改 y 为 -ies/-ied/-ier/-iest、重读闭音节双写尾辅音加 -ed/-ing，
/// 且先做 RegExp.escape 以安全兼容短语与连字符。
TextSpan buildHighlightedExampleSpan({
  required String sentence,
  required String targetWord,
  required TextStyle baseStyle,
  required TextStyle highlightStyle,
}) {
  final cleaned = targetWord.trim();
  if (sentence.isEmpty || cleaned.isEmpty) {
    return TextSpan(text: sentence, style: baseStyle);
  }

  final regex = buildTargetWordRegex(cleaned);
  if (regex == null) {
    return TextSpan(text: sentence, style: baseStyle);
  }

  final matches = regex.allMatches(sentence).toList();
  if (matches.isEmpty) {
    return TextSpan(text: sentence, style: baseStyle);
  }

  final List<InlineSpan> spans = [];
  int cursor = 0;
  for (final match in matches) {
    if (match.start > cursor) {
      spans.add(
        TextSpan(
          text: sentence.substring(cursor, match.start),
          style: baseStyle,
        ),
      );
    }
    spans.add(
      TextSpan(
        text: sentence.substring(match.start, match.end),
        style: highlightStyle,
      ),
    );
    cursor = match.end;
  }
  if (cursor < sentence.length) {
    spans.add(
      TextSpan(
        text: sentence.substring(cursor),
        style: baseStyle,
      ),
    );
  }

  return TextSpan(style: baseStyle, children: spans);
}

/// 生成匹配目标词及常见英语屈折词形变化的忽略大小写正则
RegExp? buildTargetWordRegex(String rawTarget) {
  final target = rawTarget.trim().toLowerCase();
  if (target.isEmpty) return null;

  // 若是包含空格或连字符的短语（如 give up / well-known），匹配短语及首词/尾词常见变形
  if (target.contains(' ') || target.contains('-')) {
    final escaped = RegExp.escape(target);
    return RegExp(r'\b' + escaped + r'(?:s|es|ed|d|ing)?\b', caseSensitive: false);
  }

  final Set<String> patterns = {};
  final escapedFull = RegExp.escape(target);
  patterns.add('$escapedFull(?:s|es|ed|d|ing|er|est)?');

  // 1. 以 e 结尾（如 mitigate -> mitigating / mitigated / mitigator）
  if (target.length > 2 && target.endsWith('e') && !target.endsWith('ee')) {
    final stem = RegExp.escape(target.substring(0, target.length - 1));
    patterns.add('$stem(?:ing|ed|er|est)');
  }

  // 2. 以 辅音+y 结尾（如 apply -> applies / applied, happy -> happier / happiest）
  if (target.length > 2 &&
      target.endsWith('y') &&
      !'aeiou'.contains(target[target.length - 2])) {
    final stem = RegExp.escape(target.substring(0, target.length - 1));
    patterns.add('$stem(?:ies|ied|ier|iest)');
  }

  // 3. 末尾单辅音双写（如 stop -> stopped / stopping, prefer -> preferred / preferring）
  if (target.length >= 3) {
    final last = target[target.length - 1];
    final prev = target[target.length - 2];
    final isSingleConsonant =
        RegExp(r'^[bcdfghjklmnpqrstvz]$').hasMatch(last) &&
            'aeiou'.contains(prev);
    if (isSingleConsonant) {
      final doubled = RegExp.escape('$target$last');
      patterns.add('$doubled(?:ed|ing|er|est)');
    }
  }

  // 按模式长度降序，优先匹配更完整的变形
  final sorted = patterns.toList()..sort((a, b) => b.length.compareTo(a.length));
  return RegExp(r'\b(?:' + sorted.join('|') + r')\b', caseSensitive: false);
}
