import 'dart:async';
import 'package:flutter/services.dart';

/// 统一差异化触觉反馈服务（受「偏好设置 -> 触觉震动反馈」总开关控制）
class HapticsService {
  HapticsService._internal();
  static final HapticsService instance = HapticsService._internal();

  bool enabled = true;

  /// 翻卡（正面 <-> 背面）：清脆翻页感
  void flipCard() {
    if (!enabled) return;
    HapticFeedback.selectionClick();
  }

  /// 忘记（Again）：温和提醒
  void rateAgain() {
    if (!enabled) return;
    HapticFeedback.mediumImpact();
  }

  /// 模糊（Hard）：轻点辨识
  void rateHard() {
    if (!enabled) return;
    HapticFeedback.selectionClick();
  }

  /// 认识（Good）：轻快确认
  void rateGood() {
    if (!enabled) return;
    HapticFeedback.lightImpact();
  }

  /// 简单（Easy）：轻快确认
  void rateEasy() {
    if (!enabled) return;
    HapticFeedback.lightImpact();
  }

  /// 按 1~4 评分自动触发差异化触觉语言
  void rate(int rating) {
    switch (rating) {
      case 1:
        rateAgain();
        break;
      case 2:
        rateHard();
        break;
      case 3:
        rateGood();
        break;
      default:
        rateEasy();
        break;
    }
  }

  void selection() {
    if (!enabled) return;
    HapticFeedback.selectionClick();
  }

  void light() {
    if (!enabled) return;
    HapticFeedback.lightImpact();
  }

  void medium() {
    if (!enabled) return;
    HapticFeedback.mediumImpact();
  }

  /// 每日清零庆祝阶梯震动：lightImpact -> 90ms -> mediumImpact
  Timer? celebration() {
    if (!enabled) return null;
    HapticFeedback.lightImpact();
    return Timer(const Duration(milliseconds: 90), () {
      if (enabled) {
        HapticFeedback.mediumImpact();
      }
    });
  }
}
