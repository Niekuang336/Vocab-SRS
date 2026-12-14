import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';

import '../models/word.dart';

class AudioService {
  AudioService._internal();
  static final AudioService instance = AudioService._internal();

  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _primaryPlayer = AudioPlayer();
  final Map<String, AudioPlayer> _preloadedPlayers = {};

  bool _ttsInitialized = false;

  Future<void> init() async {
    if (_ttsInitialized) return;
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.45);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      _ttsInitialized = true;
    } on MissingPluginException {
      // 单元测试环境下无原生插件通道，静默忽略
    } catch (_) {}
  }

  /// 播放单词发音：优先使用在线/本地 audioUrl（含预加载命中），若无链接或断网失败则无缝降级离线 TTS
  Future<void> speakWord(Word word) async {
    await init();
    final url = word.audioUrl?.trim();

    if (url != null && url.isNotEmpty) {
      try {
        await _tts.stop();
        final preloaded = _preloadedPlayers[url];
        if (preloaded != null) {
          await preloaded.seek(Duration.zero);
          unawaited(preloaded.play());
          return;
        }

        await _primaryPlayer
            .setUrl(url)
            .timeout(const Duration(milliseconds: 2500));
        await _primaryPlayer.seek(Duration.zero);
        unawaited(_primaryPlayer.play());
        return;
      } catch (_) {
        // 断网、超时或音频源异常，自动无缝降级到 Android 原生离线 TTS
      }
    }

    await _speakOfflineTts(word.spelling);
  }

  Future<void> _speakOfflineTts(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    try {
      await _primaryPlayer.stop();
    } catch (_) {}
    try {
      await _tts.stop();
      await _tts.speak(clean);
    } catch (_) {}
  }

  /// 预加载队列中接下来最多 2 个带有 audioUrl 的词条
  Future<void> preloadUpcoming(List<Word> upcomingWords) async {
    final targetUrls = upcomingWords
        .map((w) => w.audioUrl?.trim())
        .whereType<String>()
        .where((u) => u.isNotEmpty)
        .take(2)
        .toSet();

    // 清理不再需要的预加载播放器
    final staleKeys = _preloadedPlayers.keys
        .where((k) => !targetUrls.contains(k))
        .toList();
    for (final key in staleKeys) {
      final player = _preloadedPlayers.remove(key);
      try {
        await player?.dispose();
      } catch (_) {}
    }

    // 预缓冲下 2 个音频链接（断网状态下静默忽略）
    for (final url in targetUrls) {
      if (_preloadedPlayers.containsKey(url)) continue;
      final player = AudioPlayer();
      try {
        await player
            .setUrl(url)
            .timeout(const Duration(milliseconds: 2500));
        _preloadedPlayers[url] = player;
      } catch (_) {
        try {
          await player.dispose();
        } catch (_) {}
      }
    }
  }

  Future<void> dispose() async {
    try {
      await _tts.stop();
    } catch (_) {}
    try {
      await _primaryPlayer.dispose();
    } catch (_) {}
    for (final player in _preloadedPlayers.values) {
      try {
        await player.dispose();
      } catch (_) {}
    }
    _preloadedPlayers.clear();
  }
}
