import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

class AppRelease {
  const AppRelease({required this.version, required this.notes, required this.pageUrl, this.apkUrl});
  final String version;
  final String notes;
  final String pageUrl;
  final String? apkUrl;
}

/// Kiểm tra bản phát hành mới trên GitHub Releases (cơ chế giống dự án Ping).
class UpdateService {
  const UpdateService();

  static const repo = 'khuongnv/router-xiaomi-ax3000';
  static final _latest = Uri.parse('https://api.github.com/repos/$repo/releases/latest');

  Future<String> currentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return '${info.version}+${info.buildNumber}';
  }

  /// Trả về [AppRelease] nếu có phiên bản mới hơn bản đang cài, ngược lại `null`.
  Future<AppRelease?> checkForUpdate() async {
    final info = await PackageInfo.fromPlatform();
    final r = await http
        .get(_latest, headers: const {'Accept': 'application/vnd.github+json'})
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final tag = '${j['tag_name'] ?? ''}'.replaceFirst(RegExp('^[vV]'), '');
    if (!isNewer(tag, info.version)) return null;

    String? apk;
    for (final a in (j['assets'] as List? ?? const [])) {
      if (a is Map && '${a['name']}'.toLowerCase().endsWith('.apk')) {
        apk = '${a['browser_download_url']}';
        break;
      }
    }
    return AppRelease(version: tag, notes: '${j['body'] ?? ''}', pageUrl: '${j['html_url']}', apkUrl: apk);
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
