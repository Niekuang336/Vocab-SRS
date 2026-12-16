import 'package:material_ui/material_ui.dart';

/// 纸墨极简控件色板（亮色：纸墨书房 / 暗黑：深夜台灯）
@immutable
class InkControlPalette {
  final Color cardBg;
  final Color grooveBg;
  final Color hairline;
  final Color inkPrimary;
  final Color inkInverse;
  final Color inkSecondary;

  const InkControlPalette({
    required this.cardBg,
    required this.grooveBg,
    required this.hairline,
    required this.inkPrimary,
    required this.inkInverse,
    required this.inkSecondary,
  });

  static const InkControlPalette light = InkControlPalette(
    cardBg: Color(0xFFFAF8F5),
    grooveBg: Color(0xFFEFECE4),
    hairline: Color(0xFFD8D2C7),
    inkPrimary: Color(0xFF23303E),
    inkInverse: Color(0xFFFAF8F5),
    inkSecondary: Color(0xFF66625A),
  );

  static const InkControlPalette dark = InkControlPalette(
    cardBg: Color(0xFF1A1D22),
    grooveBg: Color(0xFF121418),
    hairline: Color(0xFF2C313A),
    inkPrimary: Color(0xFFE5DFD3),
    inkInverse: Color(0xFF16191D),
    inkSecondary: Color(0xFF8E95A2),
  );

  static InkControlPalette of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? dark : light;
  }
}

/// 分段器选项模型
class InkSegmentOption<T> {
  final T value;
  final String label;

  const InkSegmentOption({
    required this.value,
    required this.label,
  });
}

/// 统一纸墨分段器（36dp 高，10dp 圆角凹槽，7dp 圆角主墨滑块，无勾号与竖线）
class InkSegmentedBar<T> extends StatelessWidget {
  final List<InkSegmentOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;
  final double fontSize;

  const InkSegmentedBar({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.height = 36.0,
    this.fontSize = 12.5,
  });

  @override
  Widget build(BuildContext context) {
    final palette = InkControlPalette.of(context);
    final selectedIndex = options.indexWhere((o) => o.value == value);

    return Container(
      height: height,
      padding: const EdgeInsets.all(3.0),
      decoration: BoxDecoration(
        color: palette.grooveBg,
        borderRadius: BorderRadius.circular(10.0),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = options.isEmpty ? 1 : options.length;
          final segmentWidth = constraints.maxWidth / count;

          return Stack(
            children: [
              if (selectedIndex >= 0)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  left: selectedIndex * segmentWidth,
                  top: 0,
                  bottom: 0,
                  width: segmentWidth,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: palette.inkPrimary,
                      borderRadius: BorderRadius.circular(7.0),
                    ),
                  ),
                ),
              Row(
                children: [
                  for (var i = 0; i < options.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (options[i].value != value) {
                            onChanged(options[i].value);
                          }
                        },
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4.0),
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              style: TextStyle(
                                fontSize: fontSize,
                                fontWeight: options[i].value == value
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: options[i].value == value
                                    ? palette.inkInverse
                                    : palette.inkSecondary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                              child: Text(
                                options[i].label,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 克制细轨滑块（3dp 细轨、无刻度点、16dp 空心墨环圆钮、14dp 轻微水波纹）
class InkSlider extends StatelessWidget {
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  const InkSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    required this.onChanged,
    this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    final palette = InkControlPalette.of(context);

    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 3.0,
        activeTrackColor: palette.inkPrimary,
        inactiveTrackColor: palette.hairline,
        tickMarkShape: SliderTickMarkShape.noTickMark,
        thumbShape: _InkHollowThumbShape(
          fillColor: palette.cardBg,
          borderColor: palette.inkPrimary,
          radius: 8.0,
          strokeWidth: 2.0,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14.0),
        overlayColor: palette.inkPrimary.withValues(alpha: 0.08),
        showValueIndicator: ShowValueIndicator.never,
      ),
      child: Slider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      ),
    );
  }
}

class _InkHollowThumbShape extends SliderComponentShape {
  final Color fillColor;
  final Color borderColor;
  final double radius;
  final double strokeWidth;

  const _InkHollowThumbShape({
    required this.fillColor,
    required this.borderColor,
    this.radius = 8.0,
    this.strokeWidth = 2.0,
  });

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) {
    return Size.fromRadius(radius);
  }

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final Canvas canvas = context.canvas;
    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = borderColor
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    canvas.drawCircle(center, radius - strokeWidth * 0.5, fillPaint);
    canvas.drawCircle(center, radius - strokeWidth * 0.5, strokePaint);
  }
}

/// 细线轮廓紧凑开关（44x24dp 胶囊，关：凹槽+细线边框，开：主墨实心+反色圆钮）
class InkSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const InkSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final palette = InkControlPalette.of(context);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Semantics(
        toggled: value,
        button: true,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          width: 44.0,
          height: 24.0,
          padding: const EdgeInsets.all(2.0),
          decoration: BoxDecoration(
            color: value ? palette.inkPrimary : palette.grooveBg,
            borderRadius: BorderRadius.circular(12.0),
            border: Border.all(
              color: value ? palette.inkPrimary : palette.hairline,
              width: 1.0,
            ),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 18.0,
              height: 18.0,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: value ? palette.inkInverse : palette.inkSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 统一时间选择器徽标（8dp 圆角凹槽 + 1dp 细线描边 + 等宽数字）
class InkTimeBadge extends StatelessWidget {
  final String text;
  final VoidCallback onTap;

  const InkTimeBadge({
    super.key,
    required this.text,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = InkControlPalette.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8.0),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6.0),
          decoration: BoxDecoration(
            color: palette.grooveBg,
            borderRadius: BorderRadius.circular(8.0),
            border: Border.all(color: palette.hairline, width: 1.0),
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: palette.inkPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}
