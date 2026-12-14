import 'package:material_ui/material_ui.dart';

import '../core/haptics_service.dart';
import '../core/update_service.dart';
import '../providers/theme_provider.dart';

/// 展示符合「纸墨书房 / 深夜台灯」风格的检查更新与流式下载安装对话框
Future<void> showUpdateDialog(
  BuildContext context, {
  required UpdateInfo info,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => UpdateDialog(info: info),
  );
}

class UpdateDialog extends StatefulWidget {
  final UpdateInfo info;

  const UpdateDialog({
    super.key,
    required this.info,
  });

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _isDownloading = false;
  bool _cancelled = false;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _errorText;

  double? get _progress {
    if (_totalBytes <= 0) return null;
    return (_receivedBytes / _totalBytes).clamp(0.0, 1.0);
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  Future<void> _startDownload() async {
    if (_isDownloading) return;
    HapticsService.instance.light();
    setState(() {
      _isDownloading = true;
      _cancelled = false;
      _receivedBytes = 0;
      _totalBytes = widget.info.apkSizeBytes ?? 0;
      _errorText = null;
    });

    final result = await UpdateService.instance.downloadAndInstallApk(
      info: widget.info,
      isCancelled: () => _cancelled,
      onProgress: (received, total) {
        if (!mounted || _cancelled) return;
        setState(() {
          _receivedBytes = received;
          if (total > 0) _totalBytes = total;
        });
      },
    );

    if (!mounted) return;
    if (result.success) {
      Navigator.of(context).pop();
    } else if (!_cancelled) {
      setState(() {
        _isDownloading = false;
        _errorText = result.message;
      });
    }
  }

  Future<void> _openInBrowser() async {
    HapticsService.instance.selection();
    final ok = await UpdateService.instance.openInBrowser(
      widget.info.apkDownloadUrl,
    );
    if (!ok && mounted) {
      await UpdateService.instance.openInBrowser(widget.info.releasePageUrl);
    }
  }

  void _handleCancelOrClose() {
    HapticsService.instance.selection();
    if (_isDownloading) {
      _cancelled = true;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context);
    final pct = _progress != null ? (_progress! * 100).round() : null;

    return AlertDialog(
      backgroundColor: p.cardSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: p.cardBorder),
      ),
      titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 10),
      contentPadding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
      actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: p.posTagBg,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              Icons.system_update_rounded,
              size: 20,
              color: p.accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '发现新版本',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'v${widget.info.currentVersion}  →  v${widget.info.latestVersion}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.accent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 170),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.cardSecondarySurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.cardBorder),
              ),
              child: SingleChildScrollView(
                child: Text(
                  widget.info.releaseNotes,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: p.textSecondary,
                  ),
                ),
              ),
            ),
            if (_isDownloading) ...[
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '正在下载安装包...',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                  Text(
                    pct != null ? '$pct%' : '连接中...',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: p.accent,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: _progress,
                  minHeight: 7,
                  backgroundColor: p.progressTrack,
                  valueColor: AlwaysStoppedAnimation<Color>(p.accent),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  _totalBytes > 0
                      ? '${_formatBytes(_receivedBytes)} / ${_formatBytes(_totalBytes)}'
                      : _formatBytes(_receivedBytes),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: p.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
            if (_errorText != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: p.ratingAgain.withValues(alpha: p.ratingBgAlpha),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _errorText!,
                  style: TextStyle(
                    fontSize: 12,
                    color: p.ratingAgain,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (_isDownloading)
          TextButton(
            onPressed: _handleCancelOrClose,
            child: Text(
              '取消下载',
              style: TextStyle(color: p.textSecondary),
            ),
          )
        else ...[
          SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: _startDownload,
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text(
                    '立即更新',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _openInBrowser,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 40),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          '浏览器下载',
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextButton(
                        onPressed: _handleCancelOrClose,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 40),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          '稍后再说',
                          style: TextStyle(
                            fontSize: 13,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
