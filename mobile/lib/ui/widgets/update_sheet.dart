import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../data/update/update_service.dart';
import 'feedback.dart';

Future<void> showAppUpdateSheet(
  BuildContext context, {
  required UpdateService updater,
  required String currentVersion,
  required AppRelease release,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AppUpdateSheet(
      updater: updater,
      currentVersion: currentVersion,
      release: release,
    ),
  );
}

class _AppUpdateSheet extends StatefulWidget {
  const _AppUpdateSheet({
    required this.updater,
    required this.currentVersion,
    required this.release,
  });

  final UpdateService updater;
  final String currentVersion;
  final AppRelease release;

  @override
  State<_AppUpdateSheet> createState() => _AppUpdateSheetState();
}

class _AppUpdateSheetState extends State<_AppUpdateSheet> {
  bool _downloading = false;
  DownloadProgress? _progress;
  DownloadCancelToken? _cancelToken;
  String? _downloadedPath;
  String? _error;

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _openExternalUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _startUpdate() async {
    final rel = widget.release;
    if (_downloading) return;

    if (!UpdateService.supportsInAppInstall || rel.apkUrl == null) {
      await _openExternalUrl(rel.apkUrl ?? rel.pageUrl);
      return;
    }

    if (_downloadedPath != null) {
      await _triggerInstall(_downloadedPath!);
      return;
    }

    HapticFeedback.lightImpact();
    final token = DownloadCancelToken();
    setState(() {
      _downloading = true;
      _error = null;
      _cancelToken = token;
      _progress = DownloadProgress(0, rel.apkSizeBytes ?? 0);
    });

    try {
      final path = await widget.updater.downloadApk(
        rel,
        cancelToken: token,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _downloadedPath = path;
        _downloading = false;
        _cancelToken = null;
      });
      HapticFeedback.mediumImpact();
      await _triggerInstall(path);
    } on DownloadCancelledException {
      if (mounted) {
        setState(() {
          _downloading = false;
          _cancelToken = null;
          _progress = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _cancelToken = null;
          _error = 'Tải bản cập nhật thất bại: $e';
        });
      }
    }
  }

  Future<void> _triggerInstall(String apkPath) async {
    try {
      final canInstall = await widget.updater.canInstallPackages();
      if (!mounted) return;
      if (!canInstall) {
        final openSettings = await confirmAction(
          context,
          title: 'Cấp quyền cài đặt APK',
          message: 'Android yêu cầu bật "Cho phép cài đặt ứng dụng không rõ nguồn gốc" cho Mi Wi-Fi Guard.\n\n'
              'Bấm "Mở Cài đặt", bật quyền rồi quay lại bấm "Cài đặt ngay" (APK đã tải sẵn, không phải tải lại).',
          confirmLabel: 'Mở Cài đặt',
        );
        if (openSettings) {
          await widget.updater.openInstallPermissionSettings();
        }
        return;
      }
      await widget.updater.installApk(apkPath);
    } catch (e) {
      if (mounted) setState(() => _error = 'Không mở được trình cài đặt: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final rel = widget.release;
    final prog = _progress;
    final canInApp = UpdateService.supportsInAppInstall && rel.apkUrl != null;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
      decoration: const BoxDecoration(
        color: Color(0xFF141416),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(top: BorderSide(color: AppColors.rim, width: 0.75)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(color: AppColors.rim, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: const LinearGradient(colors: [Color(0xFFFF7A1A), Color(0xFFFF4500)]),
                  ),
                  child: const Icon(Icons.system_update_rounded, color: Colors.white, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Có bản cập nhật mới', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                        'v${widget.currentVersion.split('+').first} → v${rel.version}'
                        '${rel.apkSizeBytes != null ? ' • ${UpdateService.formatBytes(rel.apkSizeBytes!)}' : ''}',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.accent),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (rel.notes.isNotEmpty)
              Container(
                constraints: const BoxConstraints(maxHeight: 210),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.glass,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.rim, width: 0.75),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    rel.notes,
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.45),
                  ),
                ),
              ),
            if (_downloading && prog != null) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: prog.fraction,
                  minHeight: 8,
                  color: AppColors.accent,
                  backgroundColor: Colors.white.withValues(alpha: 0.1),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    prog.total > 0
                        ? '${UpdateService.formatBytes(prog.received)} / ${UpdateService.formatBytes(prog.total)}'
                        : UpdateService.formatBytes(prog.received),
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                  const Spacer(),
                  if (prog.percent != null)
                    Text(
                      '${prog.percent}%',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.accent),
                    ),
                ],
              ),
            ],
            if (_downloadedPath != null && !_downloading) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: AppColors.good.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.good.withValues(alpha: 0.4), width: 0.75),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.check_circle_rounded, size: 17, color: AppColors.good),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Đã tải xong gói APK. Bấm "Cài đặt ngay" để nâng cấp.',
                        style: TextStyle(fontSize: 12.5, color: AppColors.good, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(fontSize: 12.5, color: AppColors.bad)),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                if (_downloading)
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.bad,
                        side: BorderSide(color: AppColors.bad.withValues(alpha: 0.45)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () => _cancelToken?.cancel(),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: const Text('Hủy tải'),
                    ),
                  )
                else ...[
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12)),
                    onPressed: () => _openExternalUrl(rel.pageUrl),
                    child: const Text('GitHub'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
                      onPressed: _startUpdate,
                      icon: Icon(
                        _downloadedPath != null
                            ? Icons.install_mobile_rounded
                            : (canInApp ? Icons.download_rounded : Icons.open_in_new_rounded),
                        size: 18,
                      ),
                      label: Text(
                        _downloadedPath != null
                            ? 'Cài đặt ngay'
                            : (canInApp ? 'Tải & cài đặt ngay' : 'Mở trang phát hành'),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
