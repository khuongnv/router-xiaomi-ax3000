import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

class AppRelease {
  const AppRelease({
    required this.version,
    required this.notes,
    required this.pageUrl,
    this.apkUrl,
    this.apkSizeBytes,
  });

  final String version;
  final String notes;
  final String pageUrl;
  final String? apkUrl;
  final int? apkSizeBytes;
}

class DownloadProgress {
  const DownloadProgress(this.received, this.total);
  final int received;
  final int total;

  double? get fraction => total > 0 ? (received / total).clamp(0.0, 1.0) : null;
  int? get percent => fraction == null ? null : (fraction! * 100).round();
}

class DownloadCancelToken {
  bool _cancelled = false;
  void Function()? _onCancel;

  bool get isCancelled => _cancelled;

  void attach(void Function() fn) {
    _onCancel = fn;
    if (_cancelled) fn();
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _onCancel?.call();
  }
}

class DownloadCancelledException implements Exception {
  const DownloadCancelledException();
  @override
  String toString() => 'Đã huỷ tải bản cập nhật';
}

/// Kiểm tra, tải streaming có thanh tiến độ và cài đặt APK trực tiếp trong ứng dụng (Android)
/// thông qua Native MethodChannel + FileProvider (không mở trình duyệt ngoài).
class UpdateService {
  const UpdateService();

  static const repo = 'khuongnv/router-xiaomi-ax3000';
  static final _latest = Uri.parse('https://api.github.com/repos/$repo/releases/latest');
  static const _channel = MethodChannel('com.khuongnv.mirouter/updater');

  static bool get supportsInAppInstall => !kIsWeb && Platform.isAndroid;

  static String sanitizeVersionFileName(String version) {
    final safe = version
        .trim()
        .replaceFirst(RegExp('^[vV]'), '')
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '')
        .replaceAll(RegExp(r'\.{2,}'), '.');
    return 'MiRouter-v${safe.isEmpty ? 'latest' : safe}.apk';
  }

  Future<String> currentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return '${info.version}+${info.buildNumber}';
  }

  /// Trả về [AppRelease] nếu có phiên bản mới hơn bản đang cài, ngược lại `null`.
  Future<AppRelease?> checkForUpdate() async {
    final info = await PackageInfo.fromPlatform();
    final r = await http
        .get(_latest, headers: const {'Accept': 'application/vnd.github+json', 'User-Agent': 'MiRouterAX3000-Updater'})
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final tag = '${j['tag_name'] ?? ''}'.replaceFirst(RegExp('^[vV]'), '');
    if (!isNewer(tag, info.version)) return null;

    String? apk;
    int? apkSize;
    for (final a in (j['assets'] as List? ?? const [])) {
      if (a is Map && '${a['name']}'.toLowerCase().endsWith('.apk')) {
        apk = '${a['browser_download_url']}';
        apkSize = int.tryParse('${a['size'] ?? ''}');
        break;
      }
    }
    return AppRelease(
      version: tag,
      notes: '${j['body'] ?? ''}'.trim(),
      pageUrl: '${j['html_url']}',
      apkUrl: apk,
      apkSizeBytes: apkSize,
    );
  }

  Future<String?> getUpdateDir() => _channel.invokeMethod<String>('getUpdateDir');

  Future<bool> canInstallPackages() async {
    if (!supportsInAppInstall) return false;
    return await _channel.invokeMethod<bool>('canRequestPackageInstalls') ?? false;
  }

  Future<void> openInstallPermissionSettings() async {
    if (!supportsInAppInstall) return;
    await _channel.invokeMethod<void>('openInstallPermissionSettings');
  }

  Future<void> installApk(String filePath) async {
    if (!supportsInAppInstall) return;
    await _channel.invokeMethod<void>('installApk', {'path': filePath});
  }

  /// Tải APK streaming trực tiếp ra bộ nhớ ứng dụng, báo tiến độ theo thời gian thực và hỗ trợ huỷ.
  /// Nếu đúng bản APK đã tải đủ dung lượng trước đó, tái sử dụng ngay không tải lại.
  Future<String> downloadApk(
    AppRelease release, {
    required void Function(DownloadProgress progress) onProgress,
    DownloadCancelToken? cancelToken,
  }) async {
    final url = release.apkUrl;
    if (url == null || url.isEmpty) {
      throw Exception('Bản phát hành không có tệp APK đính kèm');
    }
    final dirPath = await getUpdateDir();
    if (dirPath == null || dirPath.isEmpty) {
      throw Exception('Không truy cập được thư mục tải bản cập nhật');
    }

    final fileName = sanitizeVersionFileName(release.version);
    final dir = Directory(dirPath);
    if (!dir.existsSync()) dir.createSync(recursive: true);

    final finalFile = File('${dir.path}${Platform.pathSeparator}$fileName');
    final partFile = File('${finalFile.path}.part');

    // Tái sử dụng file đã tải đủ dung lượng (VD sau khi người dùng vừa đi bật quyền cài đặt)
    if (finalFile.existsSync()) {
      final len = finalFile.lengthSync();
      if (release.apkSizeBytes != null && release.apkSizeBytes! > 0 && len == release.apkSizeBytes) {
        onProgress(DownloadProgress(len, len));
        return finalFile.path;
      }
    }

    // Dọn các bản APK/part cũ để không tốn dung lượng bộ nhớ
    try {
      for (final entity in dir.listSync()) {
        if (entity is File &&
            (entity.path.endsWith('.apk') || entity.path.endsWith('.apk.part')) &&
            entity.path != finalFile.path) {
          entity.deleteSync();
        }
      }
    } catch (_) {}
    if (finalFile.existsSync()) finalFile.deleteSync();
    if (partFile.existsSync()) partFile.deleteSync();

    final client = http.Client();
    cancelToken?.attach(client.close);
    IOSink? sink;
    try {
      final req = http.Request('GET', Uri.parse(url))
        ..headers['User-Agent'] = 'MiRouterAX3000-Updater'
        ..followRedirects = true;
      final resp = await client.send(req).timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) {
        throw Exception('Máy chủ trả về lỗi HTTP ${resp.statusCode}');
      }

      final total = (resp.contentLength != null && resp.contentLength! > 0)
          ? resp.contentLength!
          : (release.apkSizeBytes ?? 0);
      var received = 0;
      var lastEmitMs = 0;

      sink = partFile.openWrite();
      await for (final chunk in resp.stream) {
        if (cancelToken?.isCancelled ?? false) {
          throw const DownloadCancelledException();
        }
        sink.add(chunk);
        received += chunk.length;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastEmitMs >= 100 || (total > 0 && received >= total)) {
          lastEmitMs = nowMs;
          onProgress(DownloadProgress(received, total));
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (cancelToken?.isCancelled ?? false) {
        throw const DownloadCancelledException();
      }
      if (received == 0) {
        throw Exception('Tệp APK tải về bị rỗng');
      }
      await partFile.rename(finalFile.path);
      onProgress(DownloadProgress(received, total > 0 ? total : received));
      return finalFile.path;
    } catch (e) {
      await sink?.close();
      if (partFile.existsSync()) {
        try {
          partFile.deleteSync();
        } catch (_) {}
      }
      if (cancelToken?.isCancelled ?? false) {
        throw const DownloadCancelledException();
      }
      rethrow;
    } finally {
      client.close();
    }
  }

  /// So sánh SemVer `MAJOR.MINOR.PATCH` (bỏ qua build number sau dấu `+`).
  static bool isNewer(String remote, String local) {
    List<int> parts(String v) => v.split('+').first.split('-').first.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final a = parts(remote), b = parts(local);
    for (var i = 0; i < 3; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }
}
