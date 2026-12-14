import 'dart:ui' show lerpDouble;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kPrefThemeMode = 'pref_theme_mode';

/// 全局预初始化的 SharedPreferences Provider（在 main.dart 中 override 注入）
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider must be overridden');
});

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final raw = prefs.getString(kPrefThemeMode);
    return _parseMode(raw);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(kPrefThemeMode, mode.name);
  }

  static ThemeMode _parseMode(String? value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
      default:
        return ThemeMode.system;
    }
  }
}

final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

/// 「纸墨书房」(亮色) 与 「深夜台灯」(暗黑) 全局语义色 ThemeExtension
/// 集中管理表面、文字、标签、去焦虑评分色与热力图色阶，杜绝页面硬编码。
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  final Color scaffoldBg;
  final Color cardSurface;
  final Color cardSecondarySurface;
  final Color cardBorder;
  final Color cardShadow;

  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;

  final Color chipBg;
  final Color chipFg;
  final Color posTagBg;
  final Color posTagFg;

  final Color accent;
  final Color onAccent;
  final Color navBarBg;
  final Color navBarBorder;
  final Color navBarSelected;
  final Color navBarUnselected;
  final Color progressTrack;

  // 去焦虑四档评分语义色
  final Color ratingAgain;
  final Color ratingHard;
  final Color ratingGood;
  final Color ratingEasy;
  final double ratingBgAlpha;

  // 学习热力图靛蓝渐变 5 阶（从无记录到高频）
  final List<Color> heatmapScale;

  const AppPalette({
    required this.scaffoldBg,
    required this.cardSurface,
    required this.cardSecondarySurface,
    required this.cardBorder,
    required this.cardShadow,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.chipBg,
    required this.chipFg,
    required this.posTagBg,
    required this.posTagFg,
    required this.accent,
    required this.onAccent,
    required this.navBarBg,
    required this.navBarBorder,
    required this.navBarSelected,
    required this.navBarUnselected,
    required this.progressTrack,
    required this.ratingAgain,
    required this.ratingHard,
    required this.ratingGood,
    required this.ratingEasy,
    required this.ratingBgAlpha,
    required this.heatmapScale,
  });

  /// 默认亮色主题：纸墨书房
  static const AppPalette paperInkLight = AppPalette(
    scaffoldBg: Color(0xFFF5F3EE),
    cardSurface: Color(0xFFFDFCFA),
    cardSecondarySurface: Color(0xFFF2EFE8),
    cardBorder: Color(0xFFE9E4DA),
    cardShadow: Color(0x146B6254),
    textPrimary: Color(0xFF1E242B),
    textSecondary: Color(0xFF6E747C),
    textMuted: Color(0xFF8C9199),
    chipBg: Color(0xFFECE8DF),
    chipFg: Color(0xFF6E747C),
    posTagBg: Color(0xFFE8EEF5),
    posTagFg: Color(0xFF3B5278),
    accent: Color(0xFF3B5278),
    onAccent: Color(0xFFFDFCFA),
    navBarBg: Color(0xFFF8F6F2),
    navBarBorder: Color(0xFFE6E1D7),
    navBarSelected: Color(0xFF3B5278),
    navBarUnselected: Color(0xFF8C9199),
    progressTrack: Color(0xFFE6E1D7),
    ratingAgain: Color(0xFFD97762),
    ratingHard: Color(0xFFD9A05B),
    ratingGood: Color(0xFF5B8C7A),
    ratingEasy: Color(0xFF4E79A7),
    ratingBgAlpha: 0.12,
    heatmapScale: [
      Color(0xFFEAE6DD),
      Color(0xFFC8D3E3),
      Color(0xFF98ADD0),
      Color(0xFF657FA8),
      Color(0xFF3B5278),
    ],
  );

  /// 配套暗黑主题：深夜台灯
  static const AppPalette nightLampDark = AppPalette(
    scaffoldBg: Color(0xFF14171F),
    cardSurface: Color(0xFF1D222D),
    cardSecondarySurface: Color(0xFF232936),
    cardBorder: Color(0xFF2B3242),
    cardShadow: Color(0x33090C12),
    textPrimary: Color(0xFFE4E7EC),
    textSecondary: Color(0xFF8E97A8),
    textMuted: Color(0xFF6F7889),
    chipBg: Color(0xFF252B38),
    chipFg: Color(0xFF9CA5B6),
    posTagBg: Color(0xFF243044),
    posTagFg: Color(0xFF9AB6E0),
    accent: Color(0xFF7A98C9),
    onAccent: Color(0xFF10151E),
    navBarBg: Color(0xFF181C26),
    navBarBorder: Color(0xFF262C3A),
    navBarSelected: Color(0xFF7A98C9),
    navBarUnselected: Color(0xFF7B8496),
    progressTrack: Color(0xFF262C3A),
    ratingAgain: Color(0xFFE48B78),
    ratingHard: Color(0xFFE3B273),
    ratingGood: Color(0xFF72A693),
    ratingEasy: Color(0xFF6F9BC8),
    ratingBgAlpha: 0.18,
    heatmapScale: [
      Color(0xFF232936),
      Color(0xFF313F57),
      Color(0xFF455A7D),
      Color(0xFF5E78A4),
      Color(0xFF7A98C9),
    ],
  );

  Color ratingColorFor(int rating) {
    return switch (rating) {
      1 => ratingAgain,
      2 => ratingHard,
      3 => ratingGood,
      _ => ratingEasy,
    };
  }

  @override
  AppPalette copyWith({
    Color? scaffoldBg,
    Color? cardSurface,
    Color? cardSecondarySurface,
    Color? cardBorder,
    Color? cardShadow,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? chipBg,
    Color? chipFg,
    Color? posTagBg,
    Color? posTagFg,
    Color? accent,
    Color? onAccent,
    Color? navBarBg,
    Color? navBarBorder,
    Color? navBarSelected,
    Color? navBarUnselected,
    Color? progressTrack,
    Color? ratingAgain,
    Color? ratingHard,
    Color? ratingGood,
    Color? ratingEasy,
    double? ratingBgAlpha,
    List<Color>? heatmapScale,
  }) {
    return AppPalette(
      scaffoldBg: scaffoldBg ?? this.scaffoldBg,
      cardSurface: cardSurface ?? this.cardSurface,
      cardSecondarySurface: cardSecondarySurface ?? this.cardSecondarySurface,
      cardBorder: cardBorder ?? this.cardBorder,
      cardShadow: cardShadow ?? this.cardShadow,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      chipBg: chipBg ?? this.chipBg,
      chipFg: chipFg ?? this.chipFg,
      posTagBg: posTagBg ?? this.posTagBg,
      posTagFg: posTagFg ?? this.posTagFg,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      navBarBg: navBarBg ?? this.navBarBg,
      navBarBorder: navBarBorder ?? this.navBarBorder,
      navBarSelected: navBarSelected ?? this.navBarSelected,
      navBarUnselected: navBarUnselected ?? this.navBarUnselected,
      progressTrack: progressTrack ?? this.progressTrack,
      ratingAgain: ratingAgain ?? this.ratingAgain,
      ratingHard: ratingHard ?? this.ratingHard,
      ratingGood: ratingGood ?? this.ratingGood,
      ratingEasy: ratingEasy ?? this.ratingEasy,
      ratingBgAlpha: ratingBgAlpha ?? this.ratingBgAlpha,
      heatmapScale: heatmapScale ?? this.heatmapScale,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    final int len = heatmapScale.length < other.heatmapScale.length
        ? heatmapScale.length
        : other.heatmapScale.length;
    return AppPalette(
      scaffoldBg: Color.lerp(scaffoldBg, other.scaffoldBg, t) ?? scaffoldBg,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t) ?? cardSurface,
      cardSecondarySurface:
          Color.lerp(cardSecondarySurface, other.cardSecondarySurface, t) ??
              cardSecondarySurface,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t) ?? cardBorder,
      cardShadow: Color.lerp(cardShadow, other.cardShadow, t) ?? cardShadow,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t) ?? textPrimary,
      textSecondary:
          Color.lerp(textSecondary, other.textSecondary, t) ?? textSecondary,
      textMuted: Color.lerp(textMuted, other.textMuted, t) ?? textMuted,
      chipBg: Color.lerp(chipBg, other.chipBg, t) ?? chipBg,
      chipFg: Color.lerp(chipFg, other.chipFg, t) ?? chipFg,
      posTagBg: Color.lerp(posTagBg, other.posTagBg, t) ?? posTagBg,
      posTagFg: Color.lerp(posTagFg, other.posTagFg, t) ?? posTagFg,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      onAccent: Color.lerp(onAccent, other.onAccent, t) ?? onAccent,
      navBarBg: Color.lerp(navBarBg, other.navBarBg, t) ?? navBarBg,
      navBarBorder:
          Color.lerp(navBarBorder, other.navBarBorder, t) ?? navBarBorder,
      navBarSelected:
          Color.lerp(navBarSelected, other.navBarSelected, t) ?? navBarSelected,
      navBarUnselected:
          Color.lerp(navBarUnselected, other.navBarUnselected, t) ??
              navBarUnselected,
      progressTrack:
          Color.lerp(progressTrack, other.progressTrack, t) ?? progressTrack,
      ratingAgain:
          Color.lerp(ratingAgain, other.ratingAgain, t) ?? ratingAgain,
      ratingHard: Color.lerp(ratingHard, other.ratingHard, t) ?? ratingHard,
      ratingGood: Color.lerp(ratingGood, other.ratingGood, t) ?? ratingGood,
      ratingEasy: Color.lerp(ratingEasy, other.ratingEasy, t) ?? ratingEasy,
      ratingBgAlpha: lerpDouble(ratingBgAlpha, other.ratingBgAlpha, t) ??
          ratingBgAlpha,
      heatmapScale: List<Color>.generate(
        len,
        (i) =>
            Color.lerp(heatmapScale[i], other.heatmapScale[i], t) ??
            heatmapScale[i],
      ),
    );
  }
}

extension AppPaletteContext on BuildContext {
  AppPalette get palette {
    final ext = Theme.of(this).extension<AppPalette>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? AppPalette.nightLampDark
        : AppPalette.paperInkLight;
  }
}

class AppThemes {
  /// 亮色默认主题：「纸墨书房」护眼暖纸白 + 沉静靛蓝
  static ThemeData lightTheme() {
    const p = AppPalette.paperInkLight;
    final baseScheme = ColorScheme.fromSeed(
      seedColor: p.accent,
      brightness: Brightness.light,
    );
    final scheme = baseScheme.copyWith(
      primary: p.accent,
      onPrimary: p.onAccent,
      primaryContainer: p.posTagBg,
      onPrimaryContainer: p.accent,
      secondary: p.ratingGood,
      onSecondary: Colors.white,
      surface: p.cardSurface,
      onSurface: p.textPrimary,
      onSurfaceVariant: p.textSecondary,
      surfaceContainerLowest: p.cardSurface,
      surfaceContainerLow: p.scaffoldBg,
      surfaceContainer: p.cardSecondarySurface,
      surfaceContainerHigh: p.chipBg,
      surfaceContainerHighest: p.chipBg,
      outline: p.cardBorder,
      outlineVariant: p.cardBorder,
      error: p.ratingAgain,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.scaffoldBg,
      extensions: const [p],
      cardTheme: CardThemeData(
        color: p.cardSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.cardBorder, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: p.cardBorder, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: p.cardBorder,
        thickness: 0.8,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: p.navBarBg,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.posTagBg,
        elevation: 0,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? p.navBarSelected : p.navBarUnselected,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.navBarSelected : p.navBarUnselected,
          );
        }),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.scaffoldBg,
        foregroundColor: p.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: p.onAccent,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          side: BorderSide(color: p.cardBorder),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return p.posTagBg;
            return p.cardSurface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return p.accent;
            return p.textSecondary;
          }),
          side: WidgetStatePropertyAll(BorderSide(color: p.cardBorder)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.textPrimary,
        contentTextStyle: TextStyle(color: p.cardSurface, fontSize: 13.5),
      ),
    );
  }

  /// 配套暗黑主题：「深夜台灯」午夜蓝灰 + 深石板蓝 + 雾霾蓝
  static ThemeData darkTheme() {
    const p = AppPalette.nightLampDark;
    final baseScheme = ColorScheme.fromSeed(
      seedColor: p.accent,
      brightness: Brightness.dark,
    );
    final scheme = baseScheme.copyWith(
      primary: p.accent,
      onPrimary: p.onAccent,
      primaryContainer: p.posTagBg,
      onPrimaryContainer: p.posTagFg,
      secondary: p.ratingGood,
      onSecondary: p.onAccent,
      surface: p.cardSurface,
      onSurface: p.textPrimary,
      onSurfaceVariant: p.textSecondary,
      surfaceContainerLowest: p.scaffoldBg,
      surfaceContainerLow: p.navBarBg,
      surfaceContainer: p.cardSurface,
      surfaceContainerHigh: p.cardSecondarySurface,
      surfaceContainerHighest: p.chipBg,
      outline: p.cardBorder,
      outlineVariant: p.cardBorder,
      error: p.ratingAgain,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.scaffoldBg,
      extensions: const [p],
      cardTheme: CardThemeData(
        color: p.cardSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.cardBorder, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: p.cardBorder, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: p.cardBorder,
        thickness: 0.8,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: p.navBarBg,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.posTagBg,
        elevation: 0,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? p.navBarSelected : p.navBarUnselected,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.navBarSelected : p.navBarUnselected,
          );
        }),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.scaffoldBg,
        foregroundColor: p.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: p.onAccent,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          side: BorderSide(color: p.cardBorder),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return p.posTagBg;
            return p.cardSurface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return p.accent;
            return p.textSecondary;
          }),
          side: WidgetStatePropertyAll(BorderSide(color: p.cardBorder)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.cardSecondarySurface,
        contentTextStyle: TextStyle(color: p.textPrimary, fontSize: 13.5),
      ),
    );
  }
}
