# 背单词软件（SRS Vocab App）Flutter 纯安卓开发规范与执行蓝图

> **致 AI 编程智能体（Agent Instructions）**：
> 请严格按照本文档的架构设计、SQLite 数据模型、SM-2 算法逻辑、单手交互规范与 Android 原生配置，从零构建一个**仅支持 Android 平台**、**离线优先（Local-First）**的 Flutter 背单词应用。
> 初始化项目时请仅启用 Android 平台（`flutter create --platforms=android`），**无需编写任何 iOS 相关代码或配置**。不要省略核心逻辑，不要使用占位符（Placeholder）代替算法或内置词库，确保最终代码可直接通过 `flutter pub get && flutter run` 运行并打出可用的 Release APK。

## 1. 项目概述与技术栈

构建一个以间隔重复算法（SRS）为核心、专为安卓手机单手刷词优化的原生背单词 App。采用纯本地 Local-First 架构，确保在地铁、飞机等完全断网环境下依然流畅运行。

### 1.1 强制技术栈与核心依赖（`pubspec.yaml`）

* **框架**：Flutter 3.x + Dart 3.x（开启空安全，采用 Material 3 设计语言，仅目标平台 Android）
* **状态管理**：`flutter_riverpod`（管理主题模式、学习队列、撤销栈与设置项）
* **本地数据库**：`sqflite` + `path`（Android 原生 SQLite，持久化存储词库、学习进度与复习日志，防止被系统清理）
* **轻量配置存储**：`shared_preferences`（保存暗黑模式设置、每日新词上限、推送时间与当前会话队列快照）
* **离线发音与音频**：`flutter_tts`（调用 Android 系统原生离线 TTS 引擎兜底）+ `just_audio`（播放可选的在线/本地音频并支持预加载）
* **本地定时推送**：`flutter_local_notifications` + `timezone`（Android 每日定时提醒复习）
* **文件导入导出**：`file_picker` + `path_provider` + `share_plus`（用于 CSV 词库导入与 JSON 备份分享）

### 1.2 推荐目录结构

```text
lib/
├── main.dart                      # 应用入口、初始化 SQLite、时区与 Android 本地通知
├── models/
│   ├── word.dart                  # 静态词条模型
│   ├── user_card.dart             # 用户学习状态模型
│   └── review_log.dart            # 复习流水日志模型
├── data/
│   ├── database_helper.dart       # sqflite 单例、建表 SQL 与 CRUD 封装
│   └── seed_data.dart             # 内置初始词库（至少 30 个高频考研/雅思核心词）
├── core/
│   ├── sm2.dart                   # SM-2 间隔重复核心调度算法（纯函数）
│   ├── audio_service.dart         # 音频预加载与 Android 离线 TTS 降级封装
│   └── notification_service.dart  # Android 本地定时推送权限申请与每日调度封装
├── providers/
│   ├── theme_provider.dart        # 浅色 / 深色 / 跟随系统主题状态
│   ├── study_queue_provider.dart  # 队列状态机、错词重插、撤销栈与防杀后台恢复
│   └── settings_provider.dart     # 每日上限、推送开关与提醒时间配置
├── screens/
│   ├── home_screen.dart           # 底部导航栏容器（学习、统计、词库、设置）
│   ├── study_screen.dart          # 核心单手刷词界面（卡片模式 / 拼写模式）
│   ├── stats_screen.dart          # 90 天热力图、留存率、未来 7 天预测
│   ├── wordbook_screen.dart       # 词库浏览、搜索、CSV 导入与 JSON 备份
│   └── settings_screen.dart       # 暗黑模式、推送时间、每日新词上限设置
└── widgets/
    ├── flashcard_widget.dart      # 支持点击翻转与左右滑动的单词卡片
    ├── rating_bar.dart            # 固定在底部拇指热区的四档评分栏
    ├── spelling_input.dart        # 拼写测试模式组件（适配软键盘防遮挡）
    └── heatmap_chart.dart         # 基于 CustomPainter 的轻量级学习热力图
```

## 2. 数据库建模（原生 SQLite / `sqflite`）

请在 `lib/data/database_helper.dart` 中创建数据库 `vocab_srs.db`，严格定义以下三张核心表及索引：

```sql
-- 1. 静态词典表
CREATE TABLE words (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  spelling TEXT NOT NULL UNIQUE,
  phonetic TEXT NOT NULL,
  meaning TEXT NOT NULL,
  part_of_speech TEXT NOT NULL,
  examples_json TEXT NOT NULL,    -- JSON 数组: [{"en": "...", "zh": "..."}]
  etymology TEXT,                 -- 词根词缀或助记（可选）
  tags_json TEXT NOT NULL,        -- JSON 数组: ["IELTS", "CET6"]
  audio_url TEXT                  -- 音频链接（可选）
);

-- 2. 用户学习进度表（核心调度状态）
CREATE TABLE user_cards (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  word_id INTEGER NOT NULL UNIQUE,
  state TEXT NOT NULL,            -- 'new' | 'learning' | 'review' | 'mastered'
  ease_factor REAL NOT NULL DEFAULT 2.5,
  interval_days INTEGER NOT NULL DEFAULT 0,
  repetitions INTEGER NOT NULL DEFAULT 0,
  lapses INTEGER NOT NULL DEFAULT 0,
  due_date INTEGER NOT NULL,      -- 下次复习时间戳（毫秒）
  last_review_date INTEGER,
  FOREIGN KEY (word_id) REFERENCES words (id) ON DELETE CASCADE
);

-- 3. 复习流水日志表（用于统计热力图与留存率）
CREATE TABLE review_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  word_id INTEGER NOT NULL,
  rating INTEGER NOT NULL,        -- 1: Again, 2: Hard, 3: Good, 4: Easy
  review_time INTEGER NOT NULL,   -- 复习时间戳（毫秒）
  elapsed_days REAL NOT NULL,
  scheduled_days INTEGER NOT NULL,
  response_ms INTEGER NOT NULL
);

CREATE INDEX idx_user_cards_due ON user_cards (state, due_date);
CREATE INDEX idx_review_logs_time ON review_logs (review_time);
```

## 3. 核心算法规范（SM-2 改进版）

请在 `lib/core/sm2.dart` 中实现纯函数 `UserCard scheduleCard(UserCard card, int rating, int nowMs)`。

### 3.1 评分映射与状态转移规则

将 4 档评分映射为 SM-2 质量分 $q$：
* `1 (Again / 忘记)` $\rightarrow q = 1$
* `2 (Hard / 模糊)` $\rightarrow q = 3$
* `3 (Good / 认识)` $\rightarrow q = 4$
* `4 (Easy / 太简单)` $\rightarrow q = 5$

### 3.2 数学公式与逻辑

1. **简易度因子（Ease Factor, $EF$）更新**：
   $$EF' = EF + \left(0.1 - (5 - q) \times (0.08 + (5 - q) \times 0.02)\right)$$
   约束条件：$EF' = \max(1.3, EF')$。

2. **间隔天数（Interval, $I$）与连续次数（Repetitions, $n$）更新**：
   * 若 `rating == 1`（忘记）：
     * $n \leftarrow 0$
     * $I \leftarrow 0$（标记为本轮需重新学习，不跨天）
     * `lapses` $+ 1$
     * `state` $\leftarrow$ `'learning'`
   * 若 `rating >= 2`（模糊/认识/太简单）：
     * 若 $n = 0$：$I = 1$ 天（若为 `Easy`，直接给 $4$ 天）
     * 若 $n = 1$：$I = 6$ 天
     * 若 $n \ge 2$：$I = \text{round}(I_{\text{prev}} \times EF')$
     * 若为 `Hard`（模糊）：对计算出的 $I$ 乘以 $0.8$（最小为 $1$ 天）
     * 若为 `Easy`（太简单）：对计算出的 $I$ 乘以 $1.3$
     * $n \leftarrow n + 1$
     * `state` $\leftarrow$ `'review'`

3. **下次复习时间戳**：
   $$\text{dueDate} = \text{nowMs} + I \times 86400000$$

4. **间隔预览辅助函数**：
   提供 `Map<int, String> getIntervalPreviews(UserCard card)`，用于在 4 个评分按钮下方实时显示预估间隔（例如：`重来` / `1天` / `4天` / `7天`）。

## 4. 队列状态机、防杀后台与音频机制

请在 `lib/providers/study_queue_provider.dart` 和 `lib/core/audio_service.dart` 中实现以下逻辑：

1. **每日队列初始化**：
   * 从 `user_cards` 拉取所有 `state != 'mastered'` 且 `due_date <= endOfToday` 的到期复习词。
   * 根据“每日新词上限”（默认 20 个），从 `words` 拉取尚未加入 `user_cards` 的新词，按 1:2 穿插混排。
2. **错词重插机制**：
   * 当用户点击 `1 (Again)` 时，将该词重新插入到当前队列的第 3 个位置之后（若剩余不足 3 个则放队尾），强制本轮内再次回忆，直到答对才移出队列。
3. **随时杀后台的状态恢复（关键）**：
   * **实时落盘**：每次评分必须立刻执行 SQLite 事务写入 `user_cards` 与 `review_logs`，严禁等整轮结束再保存。
   * **队列持久化**：每次队列变动时，将当前剩余的 `wordId` 列表和日期持久化到 `SharedPreferences`。App 被安卓系统杀后台重启后，若仍为同一天，直接恢复未背完的队列顺序，无缝衔接。
4. **斩词与撤销栈（Undo）**：
   * 斩词：直接将 `state` 设为 `'mastered'` 并移出队列。
   * 撤销栈：内存中维护最近 10 步的操作快照（含操作前 `UserCard`、队列状态及刚插入的 `review_logs.id`），点击撤销按钮时回滚数据库与队列。
5. **离线发音与音频预加载**：
   * 展示当前卡片时，优先播放 `audioUrl`（使用 `just_audio` 并预加载下 2 个词）；若无音频链接或处于断网状态，无缝降级调用 `flutter_tts`（设置 `en-US` 语速 0.45）实现零延迟离线朗读。

## 5. 移动端 UI/UX、手势与暗黑模式规范

界面专为**安卓手机单手握持**设计，所有页面必须包裹在 `SafeArea` 中，妥善避开顶部挖孔/状态栏与底部全面屏手势导航栏。

### 5.1 单手拇指热区与手势交互
* **核心操作下沉**：将「显示答案」大按钮与四档评分栏（红-忘记、橙-模糊、绿-认识、蓝-太简单）固定在屏幕最底部（拇指自然触及区），按钮高度不小于 `56dp`，防止单手误触。
* **手势支持**：
  * 点击卡片任意区域 = 翻面（带 3D 翻转或平滑淡入动画）。
  * 支持左右滑动手势（`Dismissible` 或 `GestureDetector`）：翻面后左滑 = 忘记（Again），右滑 = 认识（Good），同时保留底部四档按钮供精准选择。
  * 右上角或底部辅助栏提供醒目的「撤销 (Undo)」与「斩词」图标按钮。
* **触觉反馈（Haptics）**：
  * 翻面时调用 `HapticFeedback.selectionClick()`；
  * 点击评分或滑动确认时调用 `HapticFeedback.lightImpact()`；
  * 斩词或完成今日全部任务时调用 `HapticFeedback.mediumImpact()`。

### 5.2 暗黑模式（Dark Mode）
* 在 `lib/providers/theme_provider.dart` 中支持三种模式切换：**跟随系统（默认）/ 浅色模式 / 深色模式**，持久化至 `SharedPreferences`。
* **护眼配色**：深色模式采用低眩光暗灰背景（如 `#121212`）与微亮卡片表面（`#1E1E1E`），降低睡前关灯刷词的眼部疲劳；四档评分色在深色模式下适当降低饱和度以保证文字可读性。

### 5.3 学习模式、统计与词库管理
* **双学习模式**：支持「卡片记忆模式」与「看义拼写模式」。拼写模式下自动弹出软键盘，页面需包裹在 `SingleChildScrollView` 中防止键盘遮挡输入框，提交后逐字母标红/标绿校验。
* **数据统计页**：
  * 顶部三张概览卡片：今日已学、今日正确率、连续打卡天数（Streak）。
  * 近 90 天学习热力图（手写 `CustomPainter`，不引入重型图表库）。
  * 未来 7 天待复习量柱状图预测。
* **词库与备份**：
  * 首次启动检测到 `words` 表为空时，自动静默导入 `seed_data.dart` 中的 30 个高质量高频英语单词。
  * 支持通过 `file_picker` 导入 `.csv` 文件批量加词，支持一键导出全部学习进度为 `.json` 并调用安卓系统分享面板备份，以及从 `.json` 恢复。

## 6. Android 原生推送与工程配置（关键）

请在 `lib/core/notification_service.dart` 中仅初始化 `AndroidInitializationSettings('@mipmap/ic_launcher')`，使用 `zonedSchedule` 配合 `timezone` 实现每日固定时间（默认 `21:00`，可在设置页自定义）重复推送，点击通知唤醒 App 并跳转至 `StudyScreen`。

### 6.1 `android/app/src/main/AndroidManifest.xml` 必配项
必须在 `<manifest>` 与 `<application>` 中补全以下权限与广播接收器（支持 Android 13+ 通知权限与手机重启后自动恢复定时提醒）：

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <!-- Android 13+ 通知权限与定时闹钟权限 -->
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>
    <uses-permission android:name="android.permission.VIBRATE"/>

    <application
        android:label="Vocab SRS"
        android:icon="@mipmap/ic_launcher">
        <!-- ... 保留原有 MainActivity 配置 ... -->

        <!-- flutter_local_notifications 定时推送与开机恢复接收器 -->
        <receiver
            android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver
            android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
    </application>
</manifest>
```

### 6.2 `android/app/build.gradle`（或 `build.gradle.kts`）必配项
`flutter_local_notifications` 在 Android 上强依赖 Java 8 核心库脱糖（Core Library Desugaring），智能体必须确认以下配置已开启，否则会编译失败：
* `compileSdk` 设为 `34` 或更高，`minSdk` 设为 `21` 或更高。
* 在 `compileOptions` 中开启 `coreLibraryDesugaringEnabled true`（Kotlin DSL 为 `isCoreLibraryDesugaringEnabled = true`）。
* 在 `dependencies` 中添加 `coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.0.4'`（或更高版本）。

## 7. 电脑端预览与 Release APK 打包指南

### 7.1 电脑端实时预览（推荐顺序）
1. **真机 USB 调试 + `scrcpy` 投屏（最推荐）**：
   * 安卓手机开启「开发者选项 -> USB 调试」后用数据线连电脑。
   * 在项目根目录运行 `flutter run`，即可在真机上实测震动、离线 TTS 与推送通知，改代码按 `r` 热重载。
   * 在电脑端运行开源工具 `scrcpy`，即可把手机画面零延迟投屏到电脑桌面，直接用鼠标点按调试。
2. **安卓模拟器预览**：
   * 启动 Android Studio 官方模拟器（或开启了 ADB 调试的 MuMu/雷电模拟器，执行 `adb connect 127.0.0.1:端口`），运行 `flutter run` 即可。

### 7.2 打包正式版 APK
开发验收完成后，在终端执行以下命令生成可直接发给手机安装的正式版安装包：

```bash
# 生成全架构通用 APK（体积稍大，兼容性最好）
flutter build apk --release

# 或按 CPU 架构分包（体积更小，现代安卓手机安装 arm64-v8a 版本即可）
flutter build apk --split-per-abi --release
```

生成路径：`build/app/outputs/flutter-apk/app-release.apk`。

## 8. 智能体执行步骤与验收清单

请按以下顺序分步编写代码，并在完成后逐项自检：
1. **项目初始化**：执行仅安卓平台初始化，配置 `pubspec.yaml`、`AndroidManifest.xml` 与 `build.gradle` 脱糖配置。
2. **数据层与种子数据**：实现 `models/`、`database_helper.dart` 与 `seed_data.dart`（确保 30 个内置词条真实、准确、无拼写错误）。
3. **核心引擎**：实现 `sm2.dart`、`audio_service.dart`、`notification_service.dart` 与 Riverpod 状态管理（含防杀后台队列恢复）。
4. **UI 与交互开发**：依次实现单手刷词页（卡片/拼写/手势/震动）、统计页、词库导入导出页和设置页（暗黑模式/本地推送）。
5. **联调与验收**：
   * [ ] 首次安装打开自动静默导入 30 个内置词条，断网状态下点击发音能通过离线 TTS 正常朗读。
   * [ ] 底部四档按钮位于单手拇指热区，点击翻面与评分有清晰的触觉震动反馈。
   * [ ] 点击“忘记”后，该词会在几个词后重新出现；点击“撤销”可完整回滚数据库与队列。
   * [ ] 刷词中途强杀 App 后台再重新打开，已评过的进度不丢失且未背完的队列顺序无缝恢复。
   * [ ] 设置页可正常切换浅色/深色/跟随系统主题，且能正常申请 Android 通知权限并设置每日本地推送提醒时间。
   * [ ] 支持 CSV 导入新词与 JSON 备份导出/恢复，且 `flutter build apk --release` 可无报错编译通过。