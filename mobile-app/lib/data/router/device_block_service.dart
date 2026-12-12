import '../storage/device_activity_store.dart';
import 'router_api.dart';

class RouterBlockDiagnostics {
  const RouterBlockDiagnostics({
    required this.isApMode,
    required this.ipv6Enabled,
    required this.wifiFilterEnabled,
    required this.wifiFilterMode,
    required this.activeRuleCount,
  });

  final bool isApMode;
  final bool ipv6Enabled;
  final bool wifiFilterEnabled;
  final int wifiFilterMode; // 0 = Blacklist, 1 = Whitelist
  final int activeRuleCount;

  bool get isWhitelistMode => wifiFilterEnabled && wifiFilterMode == 1;

  List<String> get warnings => [
        if (!wifiFilterEnabled) 'Wi-Fi MAC Filter đang tắt: khi gạt chặn hoặc bật Whitelist, app sẽ tự động bật bộ lọc Wi-Fi.',
      ];
}

class DeviceItem {
  const DeviceItem({
    required this.mac,
    required this.name,
    required this.originName,
    required this.ips,
    required this.online,
    required this.isLan,
    required this.wanBlocked,
    required this.wifiBlocked,
    required this.whitelisted,
    required this.isRandomizedMac,
    this.wifiBand,
    this.signal,
    this.lastSeenAt,
    this.sessionSeconds = 0,
  });

  final String mac;
  final String name;
  final String originName;
  final List<String> ips;
  final bool online;
  final bool isLan;
  final bool wanBlocked;
  final bool wifiBlocked;
  final bool whitelisted;
  final bool isRandomizedMac;
  final String? wifiBand;
  final int? signal;
  final DateTime? lastSeenAt;
  final int sessionSeconds;

  bool get isBlocked => wanBlocked || wifiBlocked;
  bool get isCleanable => !online && !whitelisted && !wifiBlocked && !wanBlocked;
  bool isAllowedInMode(bool whitelistMode) => whitelistMode ? whitelisted : !wifiBlocked;
  String get displayName => name.isNotEmpty ? name : (originName.isNotEmpty ? originName : mac);
}

class DevicesSnapshot {
  const DevicesSnapshot({required this.devices, required this.diagnostics, this.hiddenCount = 0});
  final List<DeviceItem> devices;
  final RouterBlockDiagnostics diagnostics;
  final int hiddenCount;
}

class SwitchWhitelistResult {
  const SwitchWhitelistResult({required this.ok, required this.addedCount, required this.message});
  final bool ok;
  final int addedCount;
  final String message;
}

/// Quản lý đồng bộ chế độ Blacklist ↔ Whitelist, chặn Wi-Fi và thời gian cuối sử dụng mạng
/// trên Router Xiaomi AX3000 (RA80), đồng bộ 1-1 với `web-app/static/index.html`.
class DeviceBlockService {
  const DeviceBlockService(this.api, {this.activityStore = const DeviceActivityStore()});
  final RouterApi api;
  final DeviceActivityStore activityStore;

  static String normalizeMac(Object? raw) => '${raw ?? ''}'.trim().toUpperCase();

  /// Chuẩn hoá mọi định dạng MAC (`aa-bb-cc-11-22-33`, `aabbcc112233`, `aa:bb:cc:11:22:33`) -> `AA:BB:CC:11:22:33`.
  /// Trả về `null` nếu không đủ đúng 12 ký tự hex hợp lệ.
  static String? parseAndFormatMac(String raw) {
    final hex = raw.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toUpperCase();
    if (hex.length != 12) return null;
    return [for (var i = 0; i < 12; i += 2) hex.substring(i, i + 2)].join(':');
  }

  /// Nhận diện MAC ngẫu nhiên (Private Wi-Fi Address) qua bit LAA (bit 1 của octet đầu).
  static bool isLocallyAdministeredMac(String mac) {
    final m = normalizeMac(mac);
    if (m.length < 2) return false;
    final firstByte = int.tryParse(m.substring(0, 2), radix: 16);
    if (firstByte == null) return false;
    return (firstByte & 0x02) != 0 && (firstByte & 0x01) == 0;
  }

  static Set<String> extractMacSet(Object? rawList) {
    final out = <String>{};
    if (rawList is! List) return out;
    for (final item in rawList) {
      if (item is String) {
        final m = normalizeMac(item);
        if (m.isNotEmpty) out.add(m);
      } else if (item is Map && item['mac'] != null) {
        final m = normalizeMac(item['mac']);
        if (m.isNotEmpty) out.add(m);
      }
    }
    return out;
  }

  static int _extractSessionSec(Map<String, dynamic> x, Map<String, Map<String, dynamic>> statusByMac) {
    var sec = 0;
    final ips = (x['ip'] as List?) ?? const [];
    for (final entry in ips) {
      if (entry is Map && entry['active'] == 1) {
        final v = int.tryParse('${entry['online'] ?? 0}') ?? 0;
        if (v > 0) return v;
      }
    }
    for (final entry in ips) {
      if (entry is Map) {
        final v = int.tryParse('${entry['online'] ?? 0}') ?? 0;
        if (v > sec) sec = v;
      }
    }
    if (sec > 0) return sec;
    final stats = x['statistics'];
    if (stats is Map) {
      sec = int.tryParse('${stats['online'] ?? 0}') ?? 0;
      if (sec > 0) return sec;
    }
    final st = statusByMac['${x['mac']}'];
    if (st != null) {
      sec = int.tryParse('${st['online'] ?? 0}') ?? 0;
    }
    return sec;
  }

  static DateTime? _extractRouterLastSeen(Map<String, dynamic> x) {
    for (final key in const ['last_online', 'lastOnline', 'last_seen', 'lastSeen', 'utime']) {
      final v = int.tryParse('${x[key] ?? 0}') ?? 0;
      if (v > 1000000000000) return DateTime.fromMillisecondsSinceEpoch(v);
      if (v > 1000000000) return DateTime.fromMillisecondsSinceEpoch(v * 1000);
    }
    return null;
  }

  static DevicesSnapshot parseSnapshot({
    required Map<String, dynamic> deviceListResp,
    required Map<String, dynamic> wifiMacFilterResp,
    required Map<String, dynamic> wifiConnectResp,
    required Map<String, dynamic> newStatusResp,
    Map<String, dynamic> ipv6Resp = const {},
    Map<String, dynamic> statusResp = const {},
    Map<String, DateTime> cachedLastSeen = const {},
    Set<String> hiddenMacs = const {},
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final wfEnable = '${wifiMacFilterResp['enable'] ?? 0}' == '1' || wifiMacFilterResp['enable'] == true;
    final wfModel = int.tryParse('${wifiMacFilterResp['model'] ?? 0}') ?? 0;
    // Trên RA80: chỉ `macfilter` là danh sách MAC bị lọc (`list` là các thiết bị đang online, `flist` là toàn bộ thiết bị).
    final wfMacs = extractMacSet(wifiMacFilterResp['macfilter']);

    final netmode = newStatusResp['netmode'];
    final isApMode = netmode != null && '$netmode' != '0' && '$netmode'.isNotEmpty;

    final v6Info = ipv6Resp['info'] is Map ? Map<String, dynamic>.from(ipv6Resp['info'] as Map) : ipv6Resp;
    final v6Mode = '${v6Info['mode'] ?? v6Info['ipv6_mode'] ?? 'off'}'.toLowerCase();
    final ipv6Enabled = ipv6Resp['code'] == 0 && !const {'off', '0', 'none', 'disabled', ''}.contains(v6Mode);

    final diagnostics = RouterBlockDiagnostics(
      isApMode: isApMode,
      ipv6Enabled: ipv6Enabled,
      wifiFilterEnabled: wfEnable,
      wifiFilterMode: wfModel,
      activeRuleCount: wfMacs.length,
    );

    final sigByMac = <String, Map<String, dynamic>>{};
    for (final x in (wifiConnectResp['list'] as List? ?? const [])) {
      if (x is Map) {
        final m = normalizeMac(x['mac']);
        if (m.isNotEmpty) sigByMac[m] = Map<String, dynamic>.from(x);
      }
    }

    final statusByMac = <String, Map<String, dynamic>>{};
    for (final x in (statusResp['dev'] as List? ?? const [])) {
      if (x is Map) {
        final m = normalizeMac(x['mac']);
        if (m.isNotEmpty) statusByMac[m] = Map<String, dynamic>.from(x);
      }
    }

    final rawByMac = <String, Map<String, dynamic>>{};
    for (final x in (deviceListResp['list'] as List? ?? const [])) {
      if (x is Map) {
        final m = normalizeMac(x['mac']);
        if (m.isNotEmpty) rawByMac[m] = Map<String, dynamic>.from(x)..['mac'] = m;
      }
    }
    for (final x in (wifiMacFilterResp['flist'] as List? ?? const [])) {
      if (x is Map) {
        final m = normalizeMac(x['mac']);
        if (m.isNotEmpty && !rawByMac.containsKey(m)) {
          rawByMac[m] = {
            'mac': m,
            'name': x['name'] ?? x['origin_name'] ?? '',
            'oname': x['origin_name'] ?? '',
            'online': 0,
            'authority': x['authority'] ?? const <String, dynamic>{},
            'ip': const <dynamic>[],
            if (x['statistics'] is Map) 'statistics': x['statistics'],
          };
        }
      }
    }
    for (final m in wfMacs) {
      rawByMac.putIfAbsent(m, () => {'mac': m, 'name': m, 'online': 0, 'authority': const <String, dynamic>{}, 'ip': const <dynamic>[]});
    }

    final normalizedHidden = {for (final m in hiddenMacs) normalizeMac(m)};
    var hiddenCount = 0;
    final devices = <DeviceItem>[];
    for (final x in rawByMac.values) {
      final mac = '${x['mac']}';
      final online = x['online'] == 1;
      final sig = sigByMac[mac];
      final auth = x['authority'];
      final wanBlocked = auth is Map && auth['wan'] == 0;
      final wifiBlocked = wfEnable && wfModel == 0 && wfMacs.contains(mac);
      final whitelisted = wfModel == 1 && wfMacs.contains(mac);
      final ips = ((x['ip'] as List?) ?? const [])
          .map((e) => e is Map ? '${e['ip'] ?? ''}' : '')
          .where((e) => e.isNotEmpty)
          .toList();
      final band = sig == null ? null : (sig['wifiIndex'] == 1 ? '2.4G' : (sig['wifiIndex'] == 2 ? '5G' : null));
      final signal = sig == null ? null : int.tryParse('${sig['signal']}');
      final sessionSec = _extractSessionSec(x, statusByMac);
      final routerSeen = _extractRouterLastSeen(x);
      final cachedSeen = cachedLastSeen[mac];
      DateTime? lastSeenAt;
      if (online) {
        lastSeenAt = refNow;
      } else if (routerSeen != null && cachedSeen != null) {
        lastSeenAt = routerSeen.isAfter(cachedSeen) ? routerSeen : cachedSeen;
      } else {
        lastSeenAt = routerSeen ?? cachedSeen;
      }
      final item = DeviceItem(
        mac: mac,
        name: '${x['name'] ?? ''}'.trim(),
        originName: '${x['oname'] ?? ''}'.trim(),
        ips: ips,
        online: online,
        isLan: x['type'] == 0,
        wanBlocked: wanBlocked,
        wifiBlocked: wifiBlocked,
        whitelisted: whitelisted,
        isRandomizedMac: isLocallyAdministeredMac(mac),
        wifiBand: band,
        signal: signal,
        lastSeenAt: lastSeenAt,
        sessionSeconds: sessionSec,
      );
      if (item.isCleanable && normalizedHidden.contains(mac)) {
        hiddenCount++;
        continue;
      }
      devices.add(item);
    }

    devices.sort((a, b) {
      if (a.online != b.online) return a.online ? -1 : 1;
      final aMs = a.lastSeenAt?.millisecondsSinceEpoch ?? 0;
      final bMs = b.lastSeenAt?.millisecondsSinceEpoch ?? 0;
      if (aMs != bMs) return bMs.compareTo(aMs);
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });

    return DevicesSnapshot(devices: devices, diagnostics: diagnostics, hiddenCount: hiddenCount);
  }

  Future<Map<String, dynamic>> _safeCall(String ep) async {
    try {
      return await api.call(ep);
    } catch (_) {
      return const {'code': -1};
    }
  }

  Future<DevicesSnapshot> loadSnapshot() async {
    final r = await Future.wait([
      api.call('misystem/devicelist'),
      api.call('xqnetwork/wifi_macfilter_info'),
      api.call('xqnetwork/wifi_connect_devices'),
      _safeCall('misystem/newstatus'),
      _safeCall('misystem/status'),
    ]);
    final onlineMacs = <String>[
      for (final x in (r[0]['list'] as List? ?? const []))
        if (x is Map && x['online'] == 1 && x['mac'] != null) normalizeMac(x['mac']),
    ];
    final activeRuleMacs = extractMacSet(r[1]['macfilter']);
    final cached = await activityStore.recordOnline(onlineMacs);
    final hidden = await activityStore.unhideMacs({...onlineMacs, ...activeRuleMacs});
    return parseSnapshot(
      deviceListResp: r[0],
      wifiMacFilterResp: r[1],
      wifiConnectResp: r[2],
      newStatusResp: r[3],
      statusResp: r[4],
      cachedLastSeen: cached,
      hiddenMacs: hidden,
    );
  }

  Future<int> cleanOfflineDevices(List<DeviceItem> devices) async {
    final toHide = devices.where((d) => d.isCleanable).map((d) => d.mac).toList();
    if (toHide.isEmpty) return 0;
    await activityStore.hideMacs(toHide);
    return toHide.length;
  }

  Future<void> restoreHiddenDevices() => activityStore.clearHiddenMacs();

  /// Chuyển từ Blacklist sang Whitelist an toàn 3 bước:
  /// 1. Đưa toàn bộ thiết bị đang online vào Whitelist (`model=1, option=0`).
  /// 2. Xác minh danh sách Whitelist trên router không rỗng.
  /// 3. Bật chế độ Whitelist (`set_wifi_macfilter?enable=1&model=1`).
  Future<SwitchWhitelistResult> switchToWhitelist(List<DeviceItem> devices) async {
    final online = devices.where((d) => d.online).toList();
    final wlInfo = await api.call('xqnetwork/wifi_macfilter_info', params: const {'model': '1'});
    final existing = extractMacSet(wlInfo['macfilter']);
    final toAdd = online.where((d) => !existing.contains(d.mac)).toList();

    if (existing.isEmpty && toAdd.isEmpty) {
      return const SwitchWhitelistResult(
        ok: false,
        addedCount: 0,
        message: 'Không có thiết bị nào đang online hoặc trong Whitelist — đã hủy để tránh khóa mạng.',
      );
    }

    for (final d in toAdd) {
      await api.call(
        'xqnetwork/edit_device',
        params: {'mac': d.mac, 'model': '1', 'option': '0', 'name': d.displayName},
      );
    }

    final verify = await api.call('xqnetwork/wifi_macfilter_info', params: const {'model': '1'});
    if (extractMacSet(verify['macfilter']).isEmpty) {
      return const SwitchWhitelistResult(
        ok: false,
        addedCount: 0,
        message: 'Không xác minh được danh sách Whitelist — đã hủy kích hoạt để đảm bảo an toàn.',
      );
    }

    final r = await api.call('xqnetwork/set_wifi_macfilter', params: const {'enable': '1', 'model': '1'});
    final ok = r['code'] == 0;
    return SwitchWhitelistResult(
      ok: ok,
      addedCount: toAdd.length,
      message: ok ? '✓ Đã bật Whitelist (tự động thêm ${toAdd.length} thiết bị đang online)' : '✗ ${r['msg'] ?? 'Lỗi ${r['code']}'}',
    );
  }

  Future<Map<String, dynamic>> switchToBlacklist() =>
      api.call('xqnetwork/set_wifi_macfilter', params: const {'enable': '1', 'model': '0'});

  Future<Map<String, dynamic>> addToWhitelist(DeviceItem device) => api.call(
        'xqnetwork/edit_device',
        params: {'mac': normalizeMac(device.mac), 'model': '1', 'option': '0', 'name': device.displayName},
      );

  /// Thêm trực tiếp một địa chỉ MAC thủ công vào Whitelist (không cần thiết bị đã từng kết nối).
  Future<Map<String, dynamic>> addManualMacToWhitelist(String rawMac, {String name = ''}) async {
    final mac = parseAndFormatMac(rawMac);
    if (mac == null) {
      return const {'code': -1, 'msg': 'Địa chỉ MAC không hợp lệ (cần đúng 12 ký tự hex)'};
    }
    final display = name.trim().isNotEmpty ? name.trim() : mac;
    return api.call(
      'xqnetwork/edit_device',
      params: {'mac': mac, 'model': '1', 'option': '0', 'name': display},
    );
  }

  /// Lấy tập hợp MAC hiện đang nằm trong danh sách Whitelist (`model=1`).
  Future<Set<String>> loadCurrentWhitelistMacs() async {
    final wlInfo = await api.call('xqnetwork/wifi_macfilter_info', params: const {'model': '1'});
    return extractMacSet(wlInfo['macfilter']);
  }

  /// Mở cửa tạm thời để thiết bị mới kết nối Wi-Fi (giữ nguyên danh sách Whitelist trên router).
  Future<Map<String, dynamic>> openPairingWindow() =>
      api.call('xqnetwork/set_wifi_macfilter', params: const {'enable': '0', 'model': '1'});

  /// Khoá lại chế độ Whitelist sau khi hoàn tất ghép nối.
  Future<Map<String, dynamic>> closePairingWindow() =>
      api.call('xqnetwork/set_wifi_macfilter', params: const {'enable': '1', 'model': '1'});

  /// Quét nhanh các thiết bị đang online chưa có trong Whitelist trong phiên ghép nối.
  Future<List<DeviceItem>> fetchOnlineDevicesForPairing(Set<String> existingWhitelistMacs) async {
    final dl = await api.call('misystem/devicelist');
    final out = <DeviceItem>[];
    for (final raw in (dl['list'] as List? ?? const [])) {
      if (raw is! Map) continue;
      if (raw['online'] != 1 && raw['online'] != '1' && raw['online'] != true) continue;
      final mac = normalizeMac(raw['mac']);
      if (mac.isEmpty || existingWhitelistMacs.contains(mac)) continue;
      final ips = <String>[
        for (final ip in (raw['ip'] as List? ?? const []))
          if (ip is Map && ip['ip'] != null && '${ip['ip']}'.isNotEmpty) '${ip['ip']}',
      ];
      out.add(DeviceItem(
        mac: mac,
        name: '${raw['name'] ?? ''}'.trim(),
        originName: '${raw['oname'] ?? ''}'.trim(),
        ips: ips,
        online: true,
        isLan: raw['type'] == 0,
        wanBlocked: false,
        wifiBlocked: false,
        whitelisted: false,
        isRandomizedMac: isLocallyAdministeredMac(mac),
      ));
    }
    return out;
  }

  Future<Map<String, dynamic>> removeFromWhitelist(DeviceItem device, int currentWhitelistCount) async {
    if (currentWhitelistCount <= 1) {
      return const {
        'code': -1,
        'msg': 'Không thể gỡ thiết bị cuối cùng trong Whitelist. Hãy chuyển sang Blacklist trước.',
      };
    }
    return api.call(
      'xqnetwork/edit_device',
      params: {'mac': normalizeMac(device.mac), 'model': '1', 'option': '1'},
    );
  }

  Future<int> syncOnlineToWhitelist(List<DeviceItem> devices) async {
    final missing = devices.where((d) => d.online && !d.whitelisted).toList();
    for (final d in missing) {
      await addToWhitelist(d);
    }
    return missing.length;
  }

  /// Chặn thiết bị trực tiếp bằng Wi-Fi MAC Blacklist (đá văng khỏi Wi-Fi ngay lập tức).
  Future<Map<String, dynamic>> blockDevice(DeviceItem device, RouterBlockDiagnostics diag) async {
    final mac = normalizeMac(device.mac);
    if (!diag.wifiFilterEnabled) {
      await api.call('xqnetwork/set_wifi_macfilter', params: const {'enable': '1', 'model': '0'});
    }
    return api.call(
      'xqnetwork/edit_device',
      params: {'mac': mac, 'model': '0', 'option': '0', 'name': device.displayName},
    );
  }

  /// Gỡ chặn khỏi Wi-Fi Blacklist (đồng thời gỡ `wan=1` nếu còn trạng thái chặn WAN cũ).
  Future<Map<String, dynamic>> unblockDevice(DeviceItem device) async {
    final mac = normalizeMac(device.mac);
    final rWifi = await api.call('xqnetwork/edit_device', params: {'mac': mac, 'model': '0', 'option': '1'});
    if (device.wanBlocked) {
      await api.call('xqsystem/set_mac_filter', params: {'mac': mac, 'wan': '1'});
    }
    return rWifi;
  }

  Future<void> unblockAll(List<DeviceItem> blocked) async {
    for (final d in blocked) {
      await unblockDevice(d);
    }
  }

  Future<Map<String, dynamic>> renameDevice(String mac, String newName) =>
      api.call('xqnetwork/edit_device', params: {'mac': normalizeMac(mac), 'name': newName}, post: true);
}
