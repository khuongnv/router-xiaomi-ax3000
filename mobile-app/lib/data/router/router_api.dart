import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

class RouterException implements Exception {
  const RouterException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Client cho Xiaomi router LuCI API (đã kiểm thử trên AX3000 / RA80).
///
/// Logic đăng nhập phải giữ đồng bộ với `web-app/router_client.py`
/// (xem docs/rules/rule_router_api.md).
class RouterApi {
  RouterApi(String host, this.password, {this.username = 'admin', http.Client? client})
      : host = normalizeHost(host),
        _http = client ?? http.Client();

  static const defaultHost = '192.168.31.1';
  static const _loginTimeout = Duration(seconds: 8);
  static const _callTimeout = Duration(seconds: 15);

  final String host;
  final String password;
  final String username;
  final http.Client _http;

  String? _token;
  Future<void>? _loginInFlight;

  bool get isLoggedIn => _token != null;

  static String normalizeHost(String raw) {
    var s = raw.trim().replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s.isEmpty ? defaultHost : s;
  }

  Uri _u(String path, [Map<String, String>? q]) =>
      Uri.parse('http://$host$path').replace(queryParameters: (q == null || q.isEmpty) ? null : q);

  /// Đăng nhập; các lời gọi đồng thời dùng chung một request.
  Future<void> login() => _loginInFlight ??= _doLogin().whenComplete(() => _loginInFlight = null);

  Future<void> _doLogin() async {
    final http.Response page;
    try {
      page = await _http.get(_u('/cgi-bin/luci/web')).timeout(_loginTimeout);
    } on TimeoutException {
      throw RouterException('Hết thời gian chờ kết nối tới $host');
    } catch (_) {
      throw RouterException('Không kết nối được router tại $host');
    }
    final key = RegExp(r"key:\s*'([^']+)'").firstMatch(page.body)?.group(1);
    if (key == null) throw RouterException('Không tìm thấy router Xiaomi tại $host');
    final mac = RegExp(r"deviceId\s*=\s*'([^']*)'").firstMatch(page.body)?.group(1) ?? '';

    var useSha256 = false;
    try {
      final r = await _http.get(_u('/cgi-bin/luci/api/xqsystem/init_info')).timeout(_loginTimeout);
      final init = jsonDecode(r.body);
      final mode = init is Map ? init['newEncryptMode'] : null;
      useSha256 = mode != null && mode != 0 && mode != false;
    } catch (_) {
      // Firmware cũ không có init_info -> dùng SHA1.
    }
    String h(String s) => (useSha256 ? sha256 : sha1).convert(utf8.encode(s)).toString();

    Object? lastCode;
    // Web UI chính thức đưa MAC vào nonce; firmware cũ chấp nhận MAC rỗng.
    for (final m in {mac, ''}) {
      final nonce = '0_${m}_${DateTime.now().millisecondsSinceEpoch ~/ 1000}_${Random().nextInt(9999)}';
      final r = await _http.post(_u('/cgi-bin/luci/api/xqsystem/login'), body: {
        'username': username,
        'password': h(nonce + h(password + key)),
        'logtype': '2',
        'nonce': nonce,
      }).timeout(_loginTimeout);
      final j = jsonDecode(r.body);
      if (j is Map && j['code'] == 0 && j['token'] != null) {
        _token = '${j['token']}';
        return;
      }
      lastCode = j is Map ? j['code'] : r.statusCode;
    }
    throw RouterException('Sai mật khẩu (code $lastCode)');
  }

  /// Gọi `/api/<ep>`; tự đăng nhập lại một lần khi token hết hạn.
  Future<Map<String, dynamic>> call(String ep,
      {Map<String, String>? params, bool post = false, bool retry = true}) async {
    if (_token == null) await login();
    final path = '/cgi-bin/luci/;stok=$_token/api/$ep';
    final r = post
        ? await _http.post(_u(path), body: params ?? const <String, String>{}).timeout(_callTimeout)
        : await _http.get(_u(path, params)).timeout(_callTimeout);
    Map<String, dynamic> j;
    try {
      final decoded = jsonDecode(r.body);
      j = decoded is Map<String, dynamic> ? decoded : {'code': r.statusCode, 'data': decoded};
    } catch (_) {
      j = {'code': r.statusCode, 'msg': 'HTTP ${r.statusCode}'};
    }
    if (retry && (r.statusCode == 401 || r.statusCode == 403 || j['code'] == 401)) {
      _token = null;
      return call(ep, params: params, post: post, retry: false);
    }
    return j;
  }

  void dispose() => _http.close();
}
