import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'providers/theme_provider.dart';
import 'screens/home_screen.dart';
import 'screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!kIsWeb) {
    // 安卓手机锁定竖屏以获得最佳单手握持刷词体验
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
    ]);
  }

  // 仅轻量读取 SharedPreferences 以立刻确定亮/暗色主题；
  // SQLite、今日队列、通知与音频初始化交由 SplashScreen 后台并行完成，零白屏卡顿。
  final prefs = await SharedPreferences.getInstance();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const VocabSrsApp(),
    ),
  );
}

class VocabSrsApp extends ConsumerWidget {
  final bool showSplash;

  const VocabSrsApp({
    super.key,
    this.showSplash = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      title: '单词会',
      debugShowCheckedModeBanner: false,
      theme: AppThemes.lightTheme(),
      darkTheme: AppThemes.darkTheme(),
      themeMode: themeMode,
      builder: (context, child) {
        final content = child ?? const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, constraints) {
            // 在安卓手机（宽度 <= 560dp）上 100% 原生全屏；
            // 在电脑宽屏预览时自动居中展示为 412x880 安卓全面屏手机外框
            if (constraints.maxWidth <= 560) {
              return content;
            }
            return _DesktopPhonePreviewFrame(child: content);
          },
        );
      },
      home: showSplash ? const SplashScreen() : const HomeScreen(),
    );
  }
}

class _DesktopPhonePreviewFrame extends StatelessWidget {
  final Widget child;

  const _DesktopPhonePreviewFrame({required this.child});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: isDark ? const Color(0xFF0D1017) : const Color(0xFFE7E2D8),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Container(
            width: 412,
            constraints: const BoxConstraints(maxHeight: 880),
            decoration: BoxDecoration(
              color: const Color(0xFF18181B),
              borderRadius: BorderRadius.circular(42),
              border: Border.all(
                color: const Color(0xFF3F3F46),
                width: 6,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 36,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            padding: const EdgeInsets.all(6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  size: const Size(400, 856),
                  padding: const EdgeInsets.only(top: 12, bottom: 8),
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
