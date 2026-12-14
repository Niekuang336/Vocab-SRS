import 'package:material_ui/material_ui.dart';

import '../core/haptics_service.dart';
import '../providers/theme_provider.dart';

class RatingBar extends StatelessWidget {
  final bool isAnswerVisible;
  final Map<int, String> intervalPreviews;
  final VoidCallback onShowAnswer;
  final ValueChanged<int> onRate;

  const RatingBar({
    super.key,
    required this.isAnswerVisible,
    required this.intervalPreviews,
    required this.onShowAnswer,
    required this.onRate,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final slide = Tween<Offset>(
          begin: const Offset(0, 0.08),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: slide, child: child),
        );
      },
      child: !isAnswerVisible
          ? _buildShowAnswerButton(context, p)
          : _buildFourRatingButtons(context, p),
    );
  }

  /// 沉静靛蓝「显示答案」按钮（48dp 高度，与底部导航栏拉开舒适留白）
  Widget _buildShowAnswerButton(BuildContext context, AppPalette p) {
    final bgColor = p.accent;
    final fgColor = p.onAccent;

    return Padding(
      key: const ValueKey('show_answer_btn'),
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 22),
      child: Container(
        width: double.infinity,
        height: 48,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: bgColor.withValues(alpha: 0.22),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Material(
          color: bgColor,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () {
              HapticsService.instance.flipCard();
              onShowAnswer();
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.visibility_outlined,
                  size: 18,
                  color: fgColor.withValues(alpha: 0.92),
                ),
                const SizedBox(width: 8),
                Text(
                  '显示答案',
                  style: TextStyle(
                    color: fgColor,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 去焦虑四档评分按钮（忘记 / 模糊 / 认识 / 简单）
  /// 统一从 ThemeExtension(AppPalette) 读取语义色：对应主题色 12%/18% 底色 + 主题色文字与微边框
  Widget _buildFourRatingButtons(BuildContext context, AppPalette p) {
    final items = [
      _RatingItemConfig(
        rating: 1,
        label: '忘记',
        bgColor: p.ratingAgain.withValues(alpha: p.ratingBgAlpha),
        fgColor: p.ratingAgain,
        borderColor: p.ratingAgain.withValues(alpha: 0.28),
      ),
      _RatingItemConfig(
        rating: 2,
        label: '模糊',
        bgColor: p.ratingHard.withValues(alpha: p.ratingBgAlpha),
        fgColor: p.ratingHard,
        borderColor: p.ratingHard.withValues(alpha: 0.28),
      ),
      _RatingItemConfig(
        rating: 3,
        label: '认识',
        bgColor: p.ratingGood.withValues(alpha: p.ratingBgAlpha),
        fgColor: p.ratingGood,
        borderColor: p.ratingGood.withValues(alpha: 0.28),
      ),
      _RatingItemConfig(
        rating: 4,
        label: '简单',
        bgColor: p.ratingEasy.withValues(alpha: p.ratingBgAlpha),
        fgColor: p.ratingEasy,
        borderColor: p.ratingEasy.withValues(alpha: 0.28),
      ),
    ];

    return Padding(
      key: const ValueKey('four_rating_btns'),
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 22),
      child: Row(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: _RatingButton(
                config: items[i],
                intervalText: intervalPreviews[items[i].rating] ?? '',
                onTap: () {
                  HapticsService.instance.rate(items[i].rating);
                  onRate(items[i].rating);
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RatingItemConfig {
  final int rating;
  final String label;
  final Color bgColor;
  final Color fgColor;
  final Color borderColor;

  const _RatingItemConfig({
    required this.rating,
    required this.label,
    required this.bgColor,
    required this.fgColor,
    required this.borderColor,
  });
}

class _RatingButton extends StatelessWidget {
  final _RatingItemConfig config;
  final String intervalText;
  final VoidCallback onTap;

  const _RatingButton({
    required this.config,
    required this.intervalText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: config.bgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: config.borderColor, width: 1.0),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: SizedBox(
          height: 52,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  config.label,
                  style: TextStyle(
                    color: config.fgColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (intervalText.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    intervalText,
                    style: TextStyle(
                      color: config.fgColor.withValues(alpha: 0.82),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
