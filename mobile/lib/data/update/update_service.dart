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
    this.apkName,
    this.apkSizeBytes,
  });

  final String version;
  final String notes;
  final String pageUrl;
  final String? apkUrl;
  final String? apkName;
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
/// thông qua Native MethodChannel + FileProvider từ GitHub Releases.
class UpdateService {
  const UpdateService();

  static const repo = 'khuongnv/router-xiaomi-ax3000';
  static final _latest = Uri.parse('https://api.github.com/repos/$repo/releases/latest');
  static const _channel = MethodChannel('com.khuongnv.mi_wifi_guard/updater');

  static bool get supportsInAppInstall => !kIsWeb && Platform.isAndroid;

  static String sanitizeVersionFileName(String version) {
    final safe = version
        .trim()
        .replaceFirst(RegExp('^[vV]'), '')
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '')
        .replaceAll(RegExp(r'\.{2,}'), '.');
    return 'MiWifiGuard-v${safe.isEmpty ? 'latest' : safe}.apk';
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Chọn tệp APK phù hợp nhất cho Mi Wi-Fi Guard (ưu tiên tên chứa miwifiguard + khớp ABI hoặc universal).
  static Map<String, dynamic>? selectBestApkAsset(
    List<Map<String, dynamic>> assets, {
    List<String> supportedAbis = const [],
  }) {
    final apks = assets.where((a) => '${a['name'] ?? ''}'.toLowerCase().endsWith('.apk')).toList();
    if (apks.isEmpty) return null;

    final guardApks = apks.where((a) {
      final n = '${a['name'] ?? ''}'.toLowerCase();
      return n.contains('miwifiguard') || n.contains('mi-wifi-guard') || n.contains('mi_wifi_guard');
    }).toList();
    final pool = guardApks.isNotEmpty ? guardApks : apks;

    for (final abi in supportedAbis) {
      final lowAbi = abi.toLowerCase();
      for (final a in pool) {
        if ('${a['name'] ?? ''}'.toLowerCase().contains(lowAbi)) {
          return a;
        }
      }
    }

    const abiTokens = ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86'];
    for (final a in pool) {
      final n = '${a['name'] ?? ''}'.toLowerCase();
      if (!abiTokens.any(n.contains)) {
        return a;
      }
    }

    return pool.first;
  }

  Future<String> currentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return '${info.version}+${info.buildNumber}';
  }

  Future<List<String>> getSupportedAbis() async {
    if (!supportsInAppInstall) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('getSupportedAbis');
      return [for (final x in (raw ?? const [])) '$x'];
    } catch (_) {
      return const [];
    }
  }

  /// Trả về [AppRelease] nếu có phiên bản mới hơn bản đang cài, ngược lại `null`.
  Future<AppRelease?> checkForUpdate({http.Client? client}) async {
    final info = await PackageInfo.fromPlatform();
    final httpClient = client ?? http.Client();
    try {
      final r = await httpClient
          .get(
            _latest,
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'MiWifiGuard-Updater',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final tag = '${j['tag_name'] ?? ''}'.replaceFirst(RegExp('^[vV]'), '');
      if (!isNewer(tag, info.version)) return null;

      final assets = [
        for (final a in (j['assets'] as List? ?? const []))
          if (a is Map) Map<String, dynamic>.from(a),
      ];
      final abis = await getSupportedAbis();
      final chosen = selectBestApkAsset(assets, supportedAbis: abis);

      return AppRelease(
        version: tag,
        notes: '${j['body'] ?? ''}'.trim(),
        pageUrl: '${j['html_url'] ?? 'https://github.com/$repo/releases'}',
        apkUrl: chosen?['browser_download_url']?.toString(),
        apkName: chosen?['name']?.toString(),
        apkSizeBytes: chosen == null ? null : int.tryParse('${chosen['size'] ?? ''}'),
      );
    } finally {
      if (client == null) httpClient.close();
    }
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

  /// Tải APK streaming trực tiếp vào bộ nhớ ứng dụng, báo tiến độ và hỗ trợ huỷ.
  /// Nếu đúng tệp APK đã tải đủ dung lượng trước đó thì tái sử dụng ngay.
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

    if (finalFile.existsSync()) {
      final len = finalFile.lengthSync();
      if (release.apkSizeBytes != null && release.apkSizeBytes! > 0 && len == release.apkSizeBytes) {
        onProgress(DownloadProgress(len, len));
        return finalFile.path;
      }
    }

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
        ..headers['User-Agent'] = 'MiWifiGuard-Updater'
        ..followRedirects = true;
      final resp = await client.send(req).timeout(const Duration(seconds: 25));
      if (resp.statusCode != 200) {
        throw Exception('GitHub trả về lỗi HTTP ${resp.statusCode}');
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

  /// So sánh SemVer `MAJOR.MINOR.PATCH` (bỏ qua build number sau `+` và hậu tố `-`).
  static bool isNewer(String remote, String local) {
    List<int> parts(String v) =>
        v.split('+').first.split('-').first.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final a = parts(remote);
    final b = parts(local);
    for (var i = 0; i < 3; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }
}
