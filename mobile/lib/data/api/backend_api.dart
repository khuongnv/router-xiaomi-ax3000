import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/device_models.dart';
import '../storage/session_store.dart';

class BackendException implements Exception {
  const BackendException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// DB-First REST client kết nối tới Mi Router AX3000 Backend trên Mac M1 Pro (HTTPS / Tailscale).
class BackendApi {
  BackendApi({
    required String serverUrl,
    required this.store,
    AuthSession? initialSession,
    http.Client? httpClient,
    this.onUnauthorized,
  })  : serverUrl = normalizeServerUrl(serverUrl),
        _session = initialSession,
        _http = httpClient ?? http.Client();

  static const _timeout = Duration(seconds: 15);

  final String serverUrl;
  final SessionStore store;
  final http.Client _http;
  final void Function()? onUnauthorized;

  AuthSession? _session;
  Future<bool>? _refreshInFlight;

  AuthSession? get session => _session;

  static String normalizeServerUrl(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return SessionStore.defaultServerUrl;
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'https://$s';
    }
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$serverUrl$path').replace(queryParameters: query);

  Future<AuthSession> login({required String username, required String password}) async {
    final data = await _requestJson(
      'POST',
      '/api/v1/auth/login',
      body: {
        'username': username.trim(),
        'password': password,
        'client_info': 'Mi Wi-Fi Guard Native Mobile',
      },
      authenticated: false,
    );
    final user = data['user'] is Map ? Map<String, dynamic>.from(data['user'] as Map) : const <String, dynamic>{};
    final sess = AuthSession(
      serverUrl: serverUrl,
      username: '${user['username'] ?? username.trim()}',
      accessToken: '${data['access_token'] ?? ''}',
      refreshToken: '${data['refresh_token'] ?? ''}',
    );
    _session = sess;
    await store.saveSession(sess);
    return sess;
  }

  Future<void> logout() async {
    final rt = _session?.refreshToken;
    try {
      await _http
          .post(
            _uri('/api/v1/auth/logout'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': rt}),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Ignore network issues during logout
    } finally {
      _session = null;
      await store.clearTokens();
    }
  }

  Future<bool> _refreshToken() => _refreshInFlight ??= _doRefresh().whenComplete(() => _refreshInFlight = null);

  Future<bool> _doRefresh() async {
    final rt = _session?.refreshToken;
    if (rt == null || rt.isEmpty) return false;
    try {
      final resp = await _http
          .post(
            _uri('/api/v1/auth/refresh'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': rt, 'client_info': 'Mi Wi-Fi Guard Native Mobile'}),
          )
          .timeout(_timeout);
      if (resp.statusCode != 200) {
        await store.clearTokens();
        _session = null;
        return false;
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final user = data['user'] is Map ? Map<String, dynamic>.from(data['user'] as Map) : const <String, dynamic>{};
      final next = AuthSession(
        serverUrl: serverUrl,
        username: '${user['username'] ?? _session?.username ?? 'admin'}',
        accessToken: '${data['access_token'] ?? ''}',
        refreshToken: '${data['refresh_token'] ?? ''}',
      );
      _session = next;
      await store.saveSession(next);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool authenticated = true,
    bool retryAuth = true,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (authenticated && _session != null) 'Authorization': 'Bearer ${_session!.accessToken}',
    };
    final uri = _uri(path, query);
    final http.Response resp;
    try {
      switch (method) {
        case 'GET':
          resp = await _http.get(uri, headers: headers).timeout(_timeout);
          break;
        case 'POST':
          resp = await _http.post(uri, headers: headers, body: body != null ? jsonEncode(body) : null).timeout(_timeout);
          break;
        case 'PUT':
          resp = await _http.put(uri, headers: headers, body: body != null ? jsonEncode(body) : null).timeout(_timeout);
          break;
        case 'PATCH':
          resp = await _http.patch(uri, headers: headers, body: body != null ? jsonEncode(body) : null).timeout(_timeout);
          break;
        case 'DELETE':
          resp = await _http.delete(uri, headers: headers).timeout(_timeout);
          break;
        default:
          throw BackendException('HTTP method không hỗ trợ: $method');
      }
    } on TimeoutException {
      throw BackendException('Hết thời gian kết nối tới $serverUrl.');
    } catch (_) {
      throw BackendException('Không kết nối được tới $serverUrl. Kiểm tra lại mạng.');
    }

    if (resp.statusCode == 401 && authenticated && retryAuth) {
      final ok = await _refreshToken();
      if (ok) {
        return _requestJson(method, path, query: query, body: body, authenticated: true, retryAuth: false);
      }
      onUnauthorized?.call();
      throw const BackendException('Phiên đăng nhập đã hết hạn, vui lòng đăng nhập lại.', statusCode: 401);
    }

    Map<String, dynamic> decoded = const {};
    if (resp.body.isNotEmpty) {
      try {
        final raw = jsonDecode(resp.body);
        decoded = raw is Map<String, dynamic> ? raw : {'data': raw};
      } catch (_) {
        decoded = {'detail': resp.body};
      }
    }

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final msg = decoded['detail']?.toString() ?? decoded['msg']?.toString() ?? 'Lỗi máy chủ (HTTP ${resp.statusCode})';
      throw BackendException(msg, statusCode: resp.statusCode);
    }
    return decoded;
  }

  // ---- DB-First Devices, Sync, Rescan, Reconcile ----
  Future<DevicesSnapshot> getDevicesFromDb() async {
    final data = await _requestJson('GET', '/api/v1/devices', query: const {'source': 'db'});
    return DevicesSnapshot.fromJson(data);
  }

  Future<SyncResult> syncWithRouter() async {
    final data = await _requestJson('POST', '/api/v1/devices/sync', body: const <String, dynamic>{});
    return SyncResult.fromJson(data);
  }

  Future<SyncResult> rescanRouter() async {
    final data = await _requestJson('POST', '/api/v1/devices/rescan', body: const <String, dynamic>{});
    return SyncResult.fromJson(data);
  }

  Future<({String message, DevicesSnapshot snapshot})> reconcile({
    required String strategy,
    String? mac,
  }) async {
    final data = await _requestJson(
      'POST',
      '/api/v1/devices/reconcile',
      body: {'strategy': strategy, if (mac != null) 'mac': mac},
    );
    return (
      message: '${data['message'] ?? 'Đã đồng bộ.'}',
      snapshot: DevicesSnapshot.fromJson(
        data['snapshot'] is Map ? Map<String, dynamic>.from(data['snapshot'] as Map) : const {},
      ),
    );
  }

  Future<List<OperationLog>> getOperations({int limit = 120}) async {
    final data = await _requestJson('GET', '/api/v1/devices/operations', query: {'limit': '$limit'});
    return [
      for (final x in (data['operations'] as List? ?? const []))
        if (x is Map) OperationLog.fromJson(Map<String, dynamic>.from(x)),
    ];
  }

  Future<DeviceHistoryData> getDeviceHistory(String mac, {int limit = 60}) async {
    final data = await _requestJson(
      'GET',
      '/api/v1/devices/${Uri.encodeComponent(mac)}/history',
      query: {'limit': '$limit'},
    );
    return DeviceHistoryData(
      events: [
        for (final e in (data['events'] as List? ?? const []))
          if (e is Map) DeviceEvent.fromJson(Map<String, dynamic>.from(e)),
      ],
      operations: [
        for (final o in (data['operations'] as List? ?? const []))
          if (o is Map) OperationLog.fromJson(Map<String, dynamic>.from(o)),
      ],
    );
  }

  Future<String> manageDevice(
    String mac, {
    String? name,
    String allowMode = 'permanent',
    int? durationMinutes,
    String? notes,
  }) async {
    final data = await _requestJson(
      'POST',
      '/api/v1/devices/${Uri.encodeComponent(mac)}/manage',
      body: {
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
        'allow_mode': allowMode,
        if (allowMode == 'timed' && durationMinutes != null) 'duration_minutes': durationMinutes,
        if (notes != null) 'notes': notes.trim(),
      },
    );
    return '${data['message'] ?? 'Đã thêm vào quản lý.'}';
  }

  Future<String> setAccessPolicy(
    String mac, {
    required String mode,
    int? durationMinutes,
    bool extend = false,
  }) async {
    final data = await _requestJson(
      'POST',
      '/api/v1/devices/${Uri.encodeComponent(mac)}/access',
      body: {
        'mode': mode,
        if (mode == 'timed' && durationMinutes != null) 'duration_minutes': durationMinutes,
        'extend': extend,
      },
    );
    return '${data['message'] ?? 'Đã cập nhật quyền truy cập.'}';
  }

  Future<String> deleteDevice(String mac) async {
    final data = await _requestJson('DELETE', '/api/v1/devices/${Uri.encodeComponent(mac)}');
    return '${data['message'] ?? 'Đã xóa thiết bị.'}';
  }

  Future<int> restoreDeleted() async {
    final data = await _requestJson('POST', '/api/v1/devices/restore-deleted', body: const <String, dynamic>{});
    return int.tryParse('${data['restored_count'] ?? 0}') ?? 0;
  }

  Future<void> renameDevice(String mac, String name, {String? notes}) async {
    await _requestJson(
      'PATCH',
      '/api/v1/devices/${Uri.encodeComponent(mac)}',
      body: {'name': name.trim(), if (notes != null) 'notes': notes.trim()},
    );
  }

  Future<String> addManualMac({
    required String mac,
    String name = '',
    String allowMode = 'permanent',
    int? durationMinutes,
    String notes = '',
  }) async {
    final data = await _requestJson(
      'POST',
      '/api/v1/devices/manual',
      body: {
        'mac': mac.trim(),
        'name': name.trim(),
        'allow_mode': allowMode,
        if (allowMode == 'timed' && durationMinutes != null) 'duration_minutes': durationMinutes,
        'notes': notes.trim(),
      },
    );
    return '${data['message'] ?? 'Đã thêm MAC vào quản lý.'}';
  }

  Future<String> switchFilterMode(String mode) async {
    final res = await _requestJson('POST', '/api/v1/devices/filter-mode', body: {'mode': mode});
    return '${res['message'] ?? 'Đã chuyển chế độ lọc MAC.'}';
  }

  // ---- Pairing ----
  Future<PairingStatus> getPairingStatus({bool force = false}) async {
    final res = await _requestJson(
      'GET',
      '/api/v1/devices/pairing/status',
      query: force ? const {'force': 'true'} : null,
    );
    return PairingStatus.fromJson(res);
  }

  Future<PairingStatus> startPairing({int durationSeconds = 300}) async {
    final res = await _requestJson('POST', '/api/v1/devices/pairing/start', body: {'duration_seconds': durationSeconds});
    return PairingStatus.fromJson(res);
  }

  Future<void> stopPairing() async {
    await _requestJson('POST', '/api/v1/devices/pairing/stop', body: const <String, dynamic>{});
  }

  // ---- Wi-Fi ----
  Future<WifiInfo> getWifi() async {
    final res = await _requestJson('GET', '/api/v1/wifi');
    return WifiInfo.fromJson(res);
  }

  Future<void> updateWifi({
    required int wifiIndex,
    required bool on,
    String? ssid,
    String? pwd,
    String? encryption,
    String? channel,
    String? bandwidth,
    String? txpwr,
    bool? hidden,
  }) async {
    await _requestJson(
      'PUT',
      '/api/v1/wifi',
      body: {
        'wifi_index': wifiIndex,
        'on': on,
        if (ssid != null) 'ssid': ssid,
        if (pwd != null) 'pwd': pwd,
        if (encryption != null) 'encryption': encryption,
        if (channel != null) 'channel': channel,
        if (bandwidth != null) 'bandwidth': bandwidth,
        if (txpwr != null) 'txpwr': txpwr,
        if (hidden != null) 'hidden': hidden,
      },
    );
  }

  Future<String> changePassword(String currentPassword, String newPassword) async {
    final res = await _requestJson(
      'POST',
      '/api/v1/auth/change-password',
      body: {'current_password': currentPassword, 'new_password': newPassword},
    );
    return '${res['message'] ?? 'Đã đổi mật khẩu.'}';
  }

  void dispose() => _http.close();
}
