import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_config.dart';

enum UpdateCheckStatus {
  upToDate,
  updateAvailable,
  error,
}

class UpdateInfo {
  final String currentVersion;
  final String latestVersion;
  final String tagName;
  final String releaseNotes;
  final String apkDownloadUrl;
  final String apkFileName;
  final int? apkSizeBytes;
  final String releasePageUrl;

  const UpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.tagName,
    required this.releaseNotes,
    required this.apkDownloadUrl,
    required this.apkFileName,
    this.apkSizeBytes,
    required this.releasePageUrl,
  });
}

class UpdateCheckResult {
  final UpdateCheckStatus status;
  final UpdateInfo? info;
  final String message;

  const UpdateCheckResult({
    required this.status,
    this.info,
    required this.message,
  });
}

class UpdateInstallResult {
  final bool success;
  final String message;

  const UpdateInstallResult({
    required this.success,
    required this.message,
  });
}

/// App 内检查更新、流式下载与 Android 一键覆盖安装服务
class UpdateService {
  UpdateService._internal();
  static final UpdateService instance = UpdateService._internal();

  static const Duration _requestTimeout = Duration(seconds: 12);
  static const MethodChannel _installerChannel =
      MethodChannel('com.example.vocab_srs/apk_installer');

  /// 动态读取 pubspec.yaml 中的当前版本号
  Future<String> getCurrentVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final v = info.version.trim();
      if (v.isNotEmpty) return v;
    } catch (_) {}
    return kFallbackAppVersion;
  }

  /// 语义化版本号逐段比对（major.minor.patch）
  /// 返回值 > 0 表示 remote 较新，== 0 表示一致，< 0 表示 local 较新
  static int compareSemver(String remote, String local) {
    final rParts = _parseSemverParts(remote);
    final lParts = _parseSemverParts(local);
    for (int i = 0; i < 3; i++) {
      if (rParts[i] != lParts[i]) {
        return rParts[i].compareTo(lParts[i]);
      }
    }
    return 0;
  }

  static List<int> _parseSemverParts(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('v') || cleaned.startsWith('V')) {
      cleaned = cleaned.substring(1);
    }
    // 去掉 +build 与 -prerelease 后缀
    final plusIdx = cleaned.indexOf('+');
    if (plusIdx >= 0) cleaned = cleaned.substring(0, plusIdx);
    final dashIdx = cleaned.indexOf('-');
    if (dashIdx >= 0) cleaned = cleaned.substring(0, dashIdx);

    final segments = cleaned.split('.');
    return List<int>.generate(3, (i) {
      if (i >= segments.length) return 0;
      return int.tryParse(segments[i].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    });
  }

  /// 从 GitHub Release assets 中精准匹配包含 arm64 且以 .apk 结尾的安装包
  static ({String downloadUrl, String fileName, int? sizeBytes})?
      pickArm64ApkAsset(List<dynamic> assets) {
    for (final raw in assets) {
      if (raw is! Map) continue;
      final name = (raw['name'] ?? '').toString().trim();
      final url = (raw['browser_download_url'] ?? '').toString().trim();
      final lower = name.toLowerCase();
      if (lower.contains('arm64') && lower.endsWith('.apk') && url.isNotEmpty) {
        final size = (raw['size'] as num?)?.toInt();
        return (downloadUrl: url, fileName: name, sizeBytes: size);
      }
    }
    return null;
  }

  /// 检查 GitHub Releases 最新版本
  Future<UpdateCheckResult> checkForUpdate({
    http.Client? client,
    String? repoOverride,
    String? currentVersionOverride,
  }) async {
    final repo = (repoOverride ?? kGithubRepo).trim();
    if (repo.isEmpty ||
        repo.contains('你的GitHub用户名') ||
        !repo.contains('/')) {
      return const UpdateCheckResult(
        status: UpdateCheckStatus.error,
        message: '尚未配置 GitHub 仓库地址，请先在 app_config.dart 中填写 kGithubRepo',
      );
    }

    final currentVersion =
        currentVersionOverride ?? await getCurrentVersion();
    final apiUri = Uri.parse('https://api.github.com/repos/$repo/releases/latest');
    final httpClient = client ?? http.Client();
    final shouldClose = client == null;

    try {
      final response = await httpClient.get(
        apiUri,
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'dancihui-flutter-app',
        },
      ).timeout(_requestTimeout);

      if (response.statusCode == 404) {
        return const UpdateCheckResult(
          status: UpdateCheckStatus.upToDate,
          message: '当前已是最新版本',
        );
      }
      if (response.statusCode == 403) {
        return const UpdateCheckResult(
          status: UpdateCheckStatus.error,
          message: 'GitHub 接口请求过于频繁，请稍后再试',
        );
      }
      if (response.statusCode != 200) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.error,
          message: '检查更新失败（状态码 ${response.statusCode}），请稍后重试',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        return const UpdateCheckResult(
          status: UpdateCheckStatus.error,
          message: '版本信息解析异常，请稍后重试',
        );
      }

      final tagName = (decoded['tag_name'] ?? '').toString().trim();
      final latestVersion = tagName.replaceFirst(RegExp(r'^[vV]'), '');
      if (latestVersion.isEmpty) {
        return const UpdateCheckResult(
          status: UpdateCheckStatus.error,
          message: '未获取到有效版本号，请稍后重试',
        );
      }

      if (compareSemver(latestVersion, currentVersion) <= 0) {
        return const UpdateCheckResult(
          status: UpdateCheckStatus.upToDate,
          message: '当前已是最新版本',
        );
      }

      final assets = decoded['assets'] is List
          ? decoded['assets'] as List<dynamic>
          : const <dynamic>[];
      final matchedAsset = pickArm64ApkAsset(assets);
      final htmlUrl = (decoded['html_url'] ??
              'https://github.com/$repo/releases/latest')
          .toString()
          .trim();

      if (matchedAsset == null) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.error,
          message: '发现新版本 v$latestVersion，但未找到适配的 arm64 安装包',
        );
      }

      final body = (decoded['body'] ?? '').toString().trim();
      return UpdateCheckResult(
        status: UpdateCheckStatus.updateAvailable,
        message: '发现新版本 v$latestVersion',
        info: UpdateInfo(
          currentVersion: currentVersion,
          latestVersion: latestVersion,
          tagName: tagName,
          releaseNotes: body.isEmpty ? '优化使用体验并修复已知问题。' : body,
          apkDownloadUrl: matchedAsset.downloadUrl,
          apkFileName: matchedAsset.fileName,
          apkSizeBytes: matchedAsset.sizeBytes,
          releasePageUrl: htmlUrl,
        ),
      );
    } on TimeoutException {
      return const UpdateCheckResult(
        status: UpdateCheckStatus.error,
        message: '检查更新超时，请检查网络连接后重试',
      );
    } catch (_) {
      return const UpdateCheckResult(
        status: UpdateCheckStatus.error,
        message: '无法连接更新服务器，请检查网络或稍后再试',
      );
    } finally {
      if (shouldClose) {
        httpClient.close();
      }
    }
  }

  /// 流式下载 APK 至临时目录并拉起 Android 系统安装器完成一键覆盖安装
  Future<UpdateInstallResult> downloadAndInstallApk({
    required UpdateInfo info,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    bool Function()? isCancelled,
  }) async {
    if (kIsWeb) {
      final ok = await openInBrowser(info.apkDownloadUrl);
      return UpdateInstallResult(
        success: ok,
        message: ok ? '已在浏览器中开始下载安装包' : '无法打开下载链接，请手动前往 GitHub 下载',
      );
    }

    final client = http.Client();
    IOSink? sink;
    File? targetFile;
    try {
      final request = http.Request('GET', Uri.parse(info.apkDownloadUrl));
      request.headers['User-Agent'] = 'dancihui-flutter-app';
      final response = await client.send(request).timeout(
            const Duration(seconds: 25),
          );

      if (response.statusCode != 200) {
        return UpdateInstallResult(
          success: false,
          message: '下载安装包失败（状态码 ${response.statusCode}），可尝试浏览器下载',
        );
      }

      final tempDir = await getTemporaryDirectory();
      final safeName = info.apkFileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      targetFile = File(p.join(tempDir.path, safeName));
      if (await targetFile.exists()) {
        await targetFile.delete();
      }

      final fileSink = targetFile.openWrite();
      sink = fileSink;
      final totalBytes = response.contentLength ?? info.apkSizeBytes ?? 0;
      int receivedBytes = 0;

      await for (final chunk in response.stream) {
        if (isCancelled != null && isCancelled()) {
          await fileSink.close();
          sink = null;
          if (await targetFile.exists()) {
            await targetFile.delete();
          }
          return const UpdateInstallResult(
            success: false,
            message: '已取消下载',
          );
        }
        fileSink.add(chunk);
        receivedBytes += chunk.length;
        onProgress(receivedBytes, totalBytes);
      }

      await fileSink.flush();
      await fileSink.close();
      sink = null;

      final opened = await _installerChannel.invokeMethod<bool>(
        'installApk',
        {'filePath': targetFile.path},
      );
      if (opened == true) {
        return const UpdateInstallResult(
          success: true,
          message: '已调起系统安装界面',
        );
      }
      return const UpdateInstallResult(
        success: false,
        message: '未能调起系统安装界面，可尝试浏览器下载安装',
      );
    } on TimeoutException {
      return const UpdateInstallResult(
        success: false,
        message: '下载超时，请检查网络或改用浏览器下载',
      );
    } catch (_) {
      return const UpdateInstallResult(
        success: false,
        message: '下载过程出现异常，可改用浏览器下载安装',
      );
    } finally {
      await sink?.close();
      client.close();
    }
  }

  /// 兜底：通过 Android 原生 Intent 唤起系统浏览器打开下载链接
  Future<bool> openInBrowser(String url) async {
    if (kIsWeb) {
      return false;
    }
    try {
      final ok = await _installerChannel.invokeMethod<bool>(
        'openUrl',
        {'url': url},
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }
}
