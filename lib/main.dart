import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'providers/theme_provider.dart';
import 'screens/home_screen.dart';
import 'screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 安卓手机锁定竖屏以获得最佳单手握持刷词体验
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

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
      home: showSplash ? const SplashScreen() : const HomeScreen(),
    );
  }
}
