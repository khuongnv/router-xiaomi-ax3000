import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mirouter/core/theme/app_colors.dart';
import 'package:mirouter/core/theme/app_theme.dart';
import 'package:mirouter/core/utils/formatters.dart';
import 'package:mirouter/data/router/device_block_service.dart';
import 'package:mirouter/data/router/router_api.dart';
import 'package:mirouter/data/storage/device_activity_store.dart';
import 'package:mirouter/data/update/update_service.dart';
import 'package:mirouter/ui/widgets/glass_stat_filter_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('RouterApi.normalizeHost', () {
    test('strips scheme and trailing slash', () {
      expect(RouterApi.normalizeHost('http://192.168.31.1/'), '192.168.31.1');
      expect(RouterApi.normalizeHost('  https://192.168.31.1/// '), '192.168.31.1');
      expect(RouterApi.normalizeHost(''), RouterApi.defaultHost);
    });
  });

  group('UpdateService.isNewer', () {
    test('compares semver correctly', () {
      expect(UpdateService.isNewer('1.0.1', '1.0.0'), isTrue);
      expect(UpdateService.isNewer('1.1.0', '1.0.9'), isTrue);
      expect(UpdateService.isNewer('2.0.0', '1.9.9'), isTrue);
      expect(UpdateService.isNewer('1.0.0', '1.0.0'), isFalse);
      expect(UpdateService.isNewer('1.0.0', '1.0.1'), isFalse);
      expect(UpdateService.isNewer('1.0.1+5', '1.0.0+1'), isTrue);
    });

    test('sanitizeVersionFileName produces safe APK filename', () {
      expect(UpdateService.sanitizeVersionFileName('v1.2.0'), 'MiRouter-v1.2.0.apk');
      expect(UpdateService.sanitizeVersionFileName('1.2.0-beta/..\\bad'), 'MiRouter-v1.2.0-beta.bad.apk');
      expect(UpdateService.sanitizeVersionFileName(''), 'MiRouter-vlatest.apk');
    });

    test('DownloadProgress computes fraction and percent safely', () {
      expect(const DownloadProgress(50, 100).fraction, 0.5);
      expect(const DownloadProgress(50, 100).percent, 50);
      expect(const DownloadProgress(10, 0).fraction, isNull);
      expect(const DownloadProgress(10, 0).percent, isNull);
    });
  });

  group('formatters', () {
    test('formatSpeed, formatBytes, formatDuration', () {
      expect(formatSpeed(512), '512 B/s');
      expect(formatSpeed(2048), '2 KB/s');
      expect(formatSpeed(2 * 1048576), '2.0 MB/s');
      expect(formatBytes(5 * 1048576), '5.0 MB');
      expect(formatBytes(2 * 1073741824), '2.00 GB');
      expect(formatDuration(90061), '1d 1h 1m');
    });

    test('formatLastSeen handles relative and calendar dates', () {
      final now = DateTime(2026, 12, 12, 12, 30, 0);
      expect(formatLastSeen(null, now: now), '');
      expect(formatLastSeen(DateTime(2026, 12, 12, 12, 29, 30), now: now), 'Vừa dùng xong');
      expect(formatLastSeen(DateTime(2026, 12, 12, 12, 15, 0), now: now), '15 phút trước (12:15)');
      expect(formatLastSeen(DateTime(2026, 12, 12, 9, 5, 0), now: now), 'Hôm nay, 09:05');
      expect(formatLastSeen(DateTime(2026, 12, 11, 22, 15, 0), now: now), 'Hôm qua, 22:15');
      expect(formatLastSeen(DateTime(2026, 12, 8, 8, 3, 0), now: now), '08/12 08:03');
    });
  });

  group('DeviceBlockService', () {
    test('normalizeMac trims and uppercases', () {
      expect(DeviceBlockService.normalizeMac(' aa:bb:cc:11:22:33 '), 'AA:BB:CC:11:22:33');
    });

    test('parseAndFormatMac accepts common formats and rejects invalid input', () {
      expect(DeviceBlockService.parseAndFormatMac('aa:bb:cc:11:22:33'), 'AA:BB:CC:11:22:33');
      expect(DeviceBlockService.parseAndFormatMac('aa-bb-cc-11-22-33'), 'AA:BB:CC:11:22:33');
      expect(DeviceBlockService.parseAndFormatMac('aabbcc112233'), 'AA:BB:CC:11:22:33');
      expect(DeviceBlockService.parseAndFormatMac('aa.bb.cc.11.22.33'), 'AA:BB:CC:11:22:33');
      expect(DeviceBlockService.parseAndFormatMac('ZZ:BB:CC:11:22:33'), isNull);
      expect(DeviceBlockService.parseAndFormatMac('aa:bb:cc'), isNull);
      expect(DeviceBlockService.parseAndFormatMac(''), isNull);
    });

    test('isLocallyAdministeredMac detects randomized MACs via LAA bit', () {
      expect(DeviceBlockService.isLocallyAdministeredMac('02:11:22:33:44:55'), isTrue);
      expect(DeviceBlockService.isLocallyAdministeredMac('DA:A1:19:00:11:22'), isTrue);
      expect(DeviceBlockService.isLocallyAdministeredMac('76:54:32:10:AB:CD'), isTrue);
      expect(DeviceBlockService.isLocallyAdministeredMac('00:11:22:33:44:55'), isFalse);
      expect(DeviceBlockService.isLocallyAdministeredMac('DC:A6:32:11:22:33'), isFalse);
      expect(DeviceBlockService.isLocallyAdministeredMac('B8:27:EB:AA:BB:CC'), isFalse);
    });

    test('parseSnapshot merges Blacklist, lastSeen, sessionSeconds and sorting', () {
      final now = DateTime(2026, 12, 12, 12, 30);
      final recentOffline = DateTime(2026, 12, 12, 11, 0);
      final snap = DeviceBlockService.parseSnapshot(
        deviceListResp: {
          'list': [
            {
              'mac': 'da:11:22:33:44:55',
              'name': 'iPhone Test',
              'online': 1,
              'type': 1,
              'authority': {'wan': 0},
              'ip': [
                {'ip': '192.168.31.101', 'active': 1, 'online': '3600'},
              ],
            },
            {
              'mac': 'DC:A6:32:00:00:01',
              'name': 'PC Offline Recent',
              'online': 0,
              'type': 0,
              'authority': {'wan': 1},
              'ip': [],
            },
          ],
        },
        wifiMacFilterResp: {
          'enable': 1,
          'model': 0,
          'macfilter': ['DA:11:22:33:44:55', 'AA:BB:CC:DD:EE:FF'],
          // list chứa thiết bị đang online trên RA80 -> KHÔNG được đánh dấu bị chặn
          'list': [
            {'mac': 'DC:A6:32:00:00:01', 'online': 0, 'added': 0},
          ],
          'flist': [],
        },
        wifiConnectResp: {
          'list': [
            {'mac': 'DA:11:22:33:44:55', 'wifiIndex': 2, 'signal': 82},
          ],
        },
        newStatusResp: {'netmode': 0},
        cachedLastSeen: {'DC:A6:32:00:00:01': recentOffline},
        now: now,
      );

      expect(snap.diagnostics.isWhitelistMode, isFalse);
      expect(snap.diagnostics.activeRuleCount, 2);

      // Sắp xếp: Online -> Offline có lastSeen gần nhất -> Chưa ghi nhận
      expect(snap.devices.map((d) => d.mac).toList(), [
        'DA:11:22:33:44:55',
        'DC:A6:32:00:00:01',
        'AA:BB:CC:DD:EE:FF',
      ]);

      final iphone = snap.devices.first;
      expect(iphone.wifiBlocked, isTrue);
      expect(iphone.isAllowedInMode(false), isFalse);
      expect(iphone.sessionSeconds, 3600);
      expect(iphone.lastSeenAt, now);

      final pc = snap.devices[1];
      expect(pc.isBlocked, isFalse);
      expect(pc.isAllowedInMode(false), isTrue);
      expect(pc.lastSeenAt, recentOffline);
    });

    test('parseSnapshot handles Whitelist mode (model=1) accurately', () {
      final snap = DeviceBlockService.parseSnapshot(
        deviceListResp: {
          'list': [
            {'mac': '68:34:21:05:6D:1F', 'name': 'matebook-gt', 'online': 1, 'type': 2, 'ip': []},
            {'mac': '92:E4:CE:29:4B:D7', 'name': 'OnePlus-13T', 'online': 0, 'type': 2, 'ip': []},
          ],
        },
        wifiMacFilterResp: {
          'enable': 1,
          'model': 1,
          'macfilter': ['68:34:21:05:6D:1F'],
          'flist': [],
        },
        wifiConnectResp: {'list': []},
        newStatusResp: {'netmode': 0},
      );

      expect(snap.diagnostics.isWhitelistMode, isTrue);
      expect(snap.diagnostics.activeRuleCount, 1);

      final laptop = snap.devices.firstWhere((d) => d.mac == '68:34:21:05:6D:1F');
      expect(laptop.whitelisted, isTrue);
      expect(laptop.wifiBlocked, isFalse);
      expect(laptop.isAllowedInMode(true), isTrue);

      final phone = snap.devices.firstWhere((d) => d.mac == '92:E4:CE:29:4B:D7');
      expect(phone.whitelisted, isFalse);
      expect(phone.isAllowedInMode(true), isFalse);
      expect(phone.isCleanable, isTrue);
    });

    test('parseSnapshot hides only cleanable offline MACs and protects online/ruled devices', () {
      final snap = DeviceBlockService.parseSnapshot(
        deviceListResp: {
          'list': [
            {'mac': '11:11:11:11:11:11', 'name': 'Online Device', 'online': 1, 'type': 2, 'ip': []},
            {'mac': '22:22:22:22:22:22', 'name': 'Whitelisted Offline', 'online': 0, 'type': 2, 'ip': []},
            {'mac': '33:33:33:33:33:33', 'name': 'Old Offline Junk', 'online': 0, 'type': 2, 'ip': []},
          ],
        },
        wifiMacFilterResp: {
          'enable': 1,
          'model': 1,
          'macfilter': ['22:22:22:22:22:22'],
          'flist': [],
        },
        wifiConnectResp: {'list': []},
        newStatusResp: {'netmode': 0},
        hiddenMacs: {'11:11:11:11:11:11', '22:22:22:22:22:22', '33:33:33:33:33:33'},
      );

      expect(snap.hiddenCount, 1);
      expect(snap.devices.map((d) => d.mac).toList(), ['11:11:11:11:11:11', '22:22:22:22:22:22']);
    });
  });

  group('GlassStatFilterBar', () {
    testWidgets('renders 4 Whitelist options on narrow 360dp screen without ChoiceChip or overflow', (tester) async {
      String selected = 'all';
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: StatefulBuilder(
                builder: (ctx, setState) => GlassStatFilterBar(
                  options: const [
                    StatFilterOption(key: 'all', label: 'Tất cả', count: 39, accentColor: AppColors.accent),
                    StatFilterOption(key: 'online', label: 'Online', count: 7, accentColor: AppColors.good),
                    StatFilterOption(key: 'allowed', label: 'Cho phép', count: 7, accentColor: AppColors.blue),
                    StatFilterOption(key: 'denied', label: 'Chưa phép', count: 32, accentColor: AppColors.bad),
                  ],
                  selectedKey: selected,
                  onSelected: (k) => setState(() => selected = k),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('39'), findsOneWidget);
      expect(find.text('Tất cả'), findsOneWidget);
      expect(find.text('Cho phép'), findsOneWidget);
      expect(find.text('Chưa phép'), findsOneWidget);

      await tester.tap(find.text('Chưa phép'));
      await tester.pumpAndSettle();
      expect(selected, 'denied');
    });
  });

  group('DeviceActivityStore', () {
    test('defaults lastWhitelistMode to true and persists updates', () async {
      SharedPreferences.setMockInitialValues({});
      const store = DeviceActivityStore();
      expect(await store.loadLastWhitelistMode(), isTrue);

      await store.saveLastWhitelistMode(false);
      expect(await store.loadLastWhitelistMode(), isFalse);

      await store.saveLastWhitelistMode(true);
      expect(await store.loadLastWhitelistMode(), isTrue);
    });

    test('saves and clears pairingExpiresAt safely', () async {
      SharedPreferences.setMockInitialValues({});
      const store = DeviceActivityStore();
      expect(await store.loadPairingExpiresAt(), isNull);

      final exp = DateTime(2026, 12, 12, 20, 15, 0);
      await store.savePairingExpiresAt(exp);
      expect(await store.loadPairingExpiresAt(), exp);

      await store.savePairingExpiresAt(null);
      expect(await store.loadPairingExpiresAt(), isNull);
    });
  });
}
