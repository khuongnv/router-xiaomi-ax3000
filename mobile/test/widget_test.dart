import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mi_wifi_guard/core/theme/app_theme.dart';
import 'package:mi_wifi_guard/core/utils/formatters.dart';
import 'package:mi_wifi_guard/data/api/backend_api.dart';
import 'package:mi_wifi_guard/data/models/device_models.dart';
import 'package:mi_wifi_guard/data/storage/session_store.dart';
import 'package:mi_wifi_guard/data/update/update_service.dart';
import 'package:mi_wifi_guard/ui/screens/login_screen.dart';

void main() {
  test('formatDuration and formatCountdown format Vietnamese time & HH:MM:SS cleanly', () {
    expect(formatDuration(45), '45s');
    expect(formatDuration(130), '2p');
    expect(formatDuration(3720), '1g 2p');
    expect(formatDuration(90000), '1ng 1g');
    expect(formatCountdown(0), '00:00:00');
    expect(formatCountdown(7103), '01:58:23');
  });

  test('buildWifiQrPayload escapes special characters properly', () {
    expect(
      buildWifiQrPayload(ssid: 'Home;WiFi:5G', password: r'a\b,c"d', encryption: 'psk2', hidden: false),
      r'WIFI:T:WPA;S:Home\;WiFi\:5G;P:a\\b\,c\"d;H:false;;',
    );
    expect(
      buildWifiQrPayload(ssid: 'Guest', password: '', encryption: 'none', hidden: true),
      'WIFI:T:nopass;S:Guest;P:;H:true;;',
    );
  });

  test('BackendApi.normalizeServerUrl defaults to https and trims trailing slashes', () {
    expect(BackendApi.normalizeServerUrl(''), SessionStore.defaultServerUrl);
    expect(BackendApi.normalizeServerUrl('khuongnv-m1pro.tail658f00.ts.net/'), 'https://khuongnv-m1pro.tail658f00.ts.net');
    expect(BackendApi.normalizeServerUrl('http://100.111.29.5:8088///'), 'http://100.111.29.5:8088');
  });

  test('DevicesSnapshot parses DB-first management status, timed access, and discrepancies', () {
    final snap = DevicesSnapshot.fromJson({
      'managed_count': 1,
      'pending_count': 1,
      'timed_count': 1,
      'deleted_count': 2,
      'diagnostics': {
        'wifi_filter_enabled': true,
        'wifi_filter_mode': 1,
        'is_whitelist_mode': true,
        'active_rule_count': 1,
        'router_reachable': false,
        'consecutive_sync_errors': 2,
        'last_sync_error': 'Router busy',
        'pairing': {'active': false, 'remaining_seconds': 0},
      },
      'discrepancies': [
        {
          'id': 'disc-1',
          'type': 'missing_on_router',
          'mac': 'AA:BB:CC:11:22:33',
          'display_name': 'iPad Bé Bi',
          'db_state': 'allowed',
          'router_state': 'blocked',
          'message': 'DB cho phép nhưng Router chưa cấp Whitelist',
        }
      ],
      'devices': [
        {
          'mac': 'AA:BB:CC:11:22:33',
          'display_name': 'iPad Bé Bi',
          'ips': ['192.168.31.50'],
          'online': true,
          'management_status': 'managed',
          'desired_allowed': true,
          'router_whitelisted': false,
          'has_discrepancy': true,
          'sync_status': 'push_failed',
          'sync_error': 'uci busy',
          'access_expires_at': '2030-01-01T00:00:00Z',
          'access_remaining_seconds': 3600,
        },
        {
          'mac': 'DD:EE:FF:44:55:66',
          'display_name': 'Unknown Phone',
          'ips': [],
          'online': false,
          'management_status': 'pending',
          'desired_allowed': false,
          'router_whitelisted': false,
        },
      ],
    });
    expect(snap.managedCount, 1);
    expect(snap.pendingCount, 1);
    expect(snap.timedCount, 1);
    expect(snap.deletedCount, 2);
    expect(snap.diagnostics.routerReachable, isFalse);
    expect(snap.diagnostics.consecutiveSyncErrors, 2);
    expect(snap.diagnostics.lastSyncError, 'Router busy');
    expect(snap.discrepancies.length, 1);
    expect(snap.devices.first.isManaged, isTrue);
    expect(snap.devices.first.hasDiscrepancy, isTrue);
    expect(snap.devices.first.syncStatus, 'push_failed');
    expect(snap.devices.first.syncError, 'uci busy');
    expect(snap.devices.last.isPending, isTrue);
    expect(operationActionLabel('auto_reconcile'), 'Tự động đồng bộ DB → Router');
    expect(operationActionLabel('startup_recovery'), 'Tự khóa Whitelist sau khởi động lại');
  });

  test('UpdateService compares SemVer and picks best MiWifiGuard APK asset by ABI', () {
    expect(UpdateService.isNewer('2.0.1', '2.0.0'), isTrue);
    expect(UpdateService.isNewer('2.1.0', '2.0.9+5'), isTrue);
    expect(UpdateService.isNewer('2.0.0', '2.0.0'), isFalse);
    expect(UpdateService.isNewer('1.3.0', '2.0.0'), isFalse);
    expect(UpdateService.sanitizeVersionFileName('v2.1.0'), 'MiWifiGuard-v2.1.0.apk');
    expect(UpdateService.formatBytes(18 * 1024 * 1024), '18.0 MB');

    final assets = [
      {'name': 'MiRouter-v2.0.1.apk', 'browser_download_url': 'https://example.com/legacy.apk'},
      {'name': 'MiWifiGuard-v2.0.1.apk', 'browser_download_url': 'https://example.com/universal.apk'},
      {'name': 'MiWifiGuard-v2.0.1-arm64-v8a.apk', 'browser_download_url': 'https://example.com/arm64.apk'},
    ];
    final arm64Pick = UpdateService.selectBestApkAsset(assets, supportedAbis: const ['arm64-v8a', 'armeabi-v7a']);
    expect(arm64Pick?['name'], 'MiWifiGuard-v2.0.1-arm64-v8a.apk');

    final x86Pick = UpdateService.selectBestApkAsset(assets, supportedAbis: const ['x86_64']);
    expect(x86Pick?['name'], 'MiWifiGuard-v2.0.1.apk');
  });

  testWidgets('LoginScreen renders hero app logo and password-only login form', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: LoginScreen(store: const SessionStore(), onLoggedIn: (_, __) {}),
      ),
    );
    expect(find.text('Mi Wi-Fi Guard'), findsOneWidget);
    expect(find.text('Mật khẩu quản trị'), findsOneWidget);
    expect(find.text('Đăng nhập'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text(SessionStore.defaultServerUrl), findsNothing);
  });
}
