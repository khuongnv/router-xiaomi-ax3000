import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Lưu bền vững mốc thời gian cuối sử dụng mạng và danh sách MAC offline đã dọn (`SharedPreferences`).
class DeviceActivityStore {
  const DeviceActivityStore();

  static const _lastSeenKey = 'device_last_seen_v1';
  static const _hiddenKey = 'device_hidden_macs_v1';
  static const _lastWhitelistKey = 'device_last_whitelist_mode_v1';
  static const _pairingExpiresKey = 'device_pairing_expires_at_ms_v1';
  static const _maxEntries = 500;

  static String _norm(String mac) => mac.trim().toUpperCase();

  Future<Map<String, DateTime>> loadAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_lastSeenKey);
      if (raw == null || raw.isEmpty) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final out = <String, DateTime>{};
      decoded.forEach((k, v) {
        final ms = int.tryParse('$v');
        if (ms != null && ms > 0) {
          out[_norm('$k')] = DateTime.fromMillisecondsSinceEpoch(ms);
        }
      });
      return out;
    } catch (_) {
      return const {};
    }
  }

  /// Cập nhật mốc thời gian hoạt động cho danh sách MAC đang online.
  Future<Map<String, DateTime>> recordOnline(Iterable<String> macs, {DateTime? at}) async {
    final map = Map<String, DateTime>.from(await loadAll());
    final ts = at ?? DateTime.now();
    var changed = false;
    for (final raw in macs) {
      final m = _norm(raw);
      if (m.isEmpty) continue;
      map[m] = ts;
      changed = true;
    }
    if (!changed) return map;

    final entries = map.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final trimmed = entries.take(_maxEntries);
    final result = <String, DateTime>{for (final e in trimmed) e.key: e.value};
    await _saveLastSeen(result);
    return result;
  }

  Future<void> _saveLastSeen(Map<String, DateTime> map) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonMap = {for (final e in map.entries) e.key: e.value.millisecondsSinceEpoch};
      await prefs.setString(_lastSeenKey, jsonEncode(jsonMap));
    } catch (_) {}
  }

  Future<Set<String>> loadHiddenMacs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_hiddenKey) ?? const [];
      return {for (final m in list) if (_norm(m).isNotEmpty) _norm(m)};
    } catch (_) {
      return const {};
    }
  }

  /// Ẩn các MAC offline đã dọn và xóa luôn mốc `lastSeen` cũ của chúng.
  Future<Set<String>> hideMacs(Iterable<String> macs) async {
    final hidden = Set<String>.from(await loadHiddenMacs());
    final seen = Map<String, DateTime>.from(await loadAll());
    var seenChanged = false;
    for (final raw in macs) {
      final m = _norm(raw);
      if (m.isEmpty) continue;
      hidden.add(m);
      if (seen.remove(m) != null) seenChanged = true;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_hiddenKey, hidden.toList());
    } catch (_) {}
    if (seenChanged) await _saveLastSeen(seen);
    return hidden;
  }

  /// Tự động gỡ ẩn khi thiết bị kết nối lại (`online`) hoặc có rule lọc.
  Future<Set<String>> unhideMacs(Iterable<String> macs) async {
    final hidden = Set<String>.from(await loadHiddenMacs());
    var changed = false;
    for (final raw in macs) {
      if (hidden.remove(_norm(raw))) changed = true;
    }
    if (changed) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(_hiddenKey, hidden.toList());
      } catch (_) {}
    }
    return hidden;
  }

  Future<void> clearHiddenMacs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_hiddenKey);
    } catch (_) {}
  }

  /// Đọc chế độ lọc MAC gần nhất (mặc định `true` = Whitelist để tránh nhảy layout lúc đang tải).
  Future<bool> loadLastWhitelistMode({bool defaultValue = true}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_lastWhitelistKey) ?? defaultValue;
    } catch (_) {
      return defaultValue;
    }
  }

  /// Lưu chế độ lọc MAC gần nhất sau khi đồng bộ thành công với router.
  Future<void> saveLastWhitelistMode(bool isWhitelist) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_lastWhitelistKey, isWhitelist);
    } catch (_) {}
  }

  /// Đọc mốc hết hạn cửa sổ ghép nối Whitelist (nếu đang mở cửa tạm thời).
  Future<DateTime?> loadPairingExpiresAt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ms = prefs.getInt(_pairingExpiresKey);
      if (ms == null || ms <= 0) return null;
      return DateTime.fromMillisecondsSinceEpoch(ms);
    } catch (_) {
      return null;
    }
  }

  /// Lưu hoặc xoá mốc hết hạn cửa sổ ghép nối Whitelist (chống quên khoá khi tắt app).
  Future<void> savePairingExpiresAt(DateTime? expiresAt) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (expiresAt == null) {
        await prefs.remove(_pairingExpiresKey);
      } else {
        await prefs.setInt(_pairingExpiresKey, expiresAt.millisecondsSinceEpoch);
      }
    } catch (_) {}
  }
}
