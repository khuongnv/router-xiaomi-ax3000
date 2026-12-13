import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/api/backend_api.dart';
import '../../data/models/device_models.dart';
import '../../data/security/biometric_service.dart';
import '../../data/storage/session_store.dart';
import '../../data/update/update_service.dart';
import '../widgets/access_sheets.dart';
import '../widgets/device_history_sheet.dart';
import '../widgets/feedback.dart';
import '../widgets/glass_card.dart';
import '../widgets/pairing_qr_sheet.dart';
import '../widgets/update_sheet.dart';

enum _MainTab { managed, pending, logs }

enum _ManagedFilter { all, online, timed, blocked }

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({
    super.key,
    required this.api,
    required this.store,
    required this.biometric,
    required this.onLogout,
  });

  final BackendApi api;
  final SessionStore store;
  final BiometricService biometric;
  final VoidCallback onLogout;

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  DevicesSnapshot? _snapshot;
  List<OperationLog> _operations = const [];
  bool _loadingDb = true;
  bool _syncing = false;
  bool _rescanning = false;
  bool _loadingLogs = false;
  bool _reconciling = false;
  String? _busyMac;
  String? _error;

  _MainTab _tab = _MainTab.managed;
  _ManagedFilter _filter = _ManagedFilter.all;
  final _searchCtrl = TextEditingController();
  String _query = '';

  bool _biometricSupported = false;
  bool _biometricEnabled = true;
  String _biometricLabel = 'Face ID / Vân tay';

  final _updater = const UpdateService();
  String _appVersion = '';
  AppRelease? _availableUpdate;
  bool _checkingUpdate = false;
  bool _updateBannerDismissed = false;

  Timer? _clockTimer;
  Timer? _autoSyncTimer;
  DateTime _now = DateTime.now();
  DateTime? _lastAutoExpireSync;

  @override
  void initState() {
    super.initState();
    _initBiometricState();
    _initUpdaterState();
    _loadInitialDbThenSync();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final now = DateTime.now();
      setState(() => _now = now);
      _checkExpiredTimers(now);
    });
    _autoSyncTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted || _syncing || _rescanning) return;
      if (_snapshot?.diagnostics.pairing.active == true) return;
      _syncSilent();
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _autoSyncTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initBiometricState() async {
    final supported = await widget.biometric.isDeviceSupported();
    final enabled = await widget.store.isBiometricLockEnabled();
    final label = await widget.biometric.getLabel();
    if (!mounted) return;
    setState(() {
      _biometricSupported = supported;
      _biometricEnabled = enabled;
      _biometricLabel = label;
    });
  }

  Future<void> _initUpdaterState() async {
    try {
      final v = await _updater.currentVersion();
      if (mounted) setState(() => _appVersion = v);
    } catch (_) {}
    await _checkAppUpdate(silent: true);
  }

  Future<void> _checkAppUpdate({required bool silent}) async {
    if (_checkingUpdate) return;
    if (mounted) setState(() => _checkingUpdate = true);
    try {
      final rel = await _updater.checkForUpdate();
      if (!mounted) return;
      setState(() {
        _availableUpdate = rel;
        if (rel != null) _updateBannerDismissed = false;
      });
      if (!silent) {
        if (rel != null) {
          await showAppUpdateSheet(
            context,
            updater: _updater,
            currentVersion: _appVersion.isEmpty ? '2.0.0' : _appVersion,
            release: rel,
          );
        } else {
          showMessage(context, 'Bạn đang dùng phiên bản mới nhất (${_appVersion.isEmpty ? '2.0.0' : 'v$_appVersion'}).');
        }
      }
    } catch (e) {
      if (!silent && mounted) {
        showMessage(context, 'Không kiểm tra được cập nhật: $e');
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  void _checkExpiredTimers(DateTime now) {
    final snap = _snapshot;
    if (snap == null || _syncing) return;
    final hasZero = snap.devices.any((d) {
      if (!d.isManaged || !d.desiredAllowed || d.accessExpiresAt == null) return false;
      final rem = computeRemainingSeconds(d.accessExpiresAt, now);
      return rem != null && rem <= 0;
    });
    if (!hasZero) return;
    if (_lastAutoExpireSync != null && now.difference(_lastAutoExpireSync!).inSeconds < 12) return;
    _lastAutoExpireSync = now;
    _syncSilent();
  }

  Future<void> _loadInitialDbThenSync() async {
    try {
      final dbSnap = await widget.api.getDevicesFromDb();
      if (!mounted) return;
      setState(() {
        _snapshot = dbSnap;
        _loadingDb = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loadingDb = false;
      });
    }
    await _syncSilent();
  }

  Future<void> _reloadDbOnly() async {
    try {
      final dbSnap = await widget.api.getDevicesFromDb();
      if (!mounted) return;
      setState(() {
        _snapshot = dbSnap;
        _error = null;
      });
      if (_tab == _MainTab.logs) {
        await _loadOperations();
      }
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _syncSilent() async {
    if (_syncing) return;
    if (mounted) setState(() => _syncing = true);
    try {
      final res = await widget.api.syncWithRouter();
      if (!mounted) return;
      setState(() {
        _snapshot = res.snapshot;
        _error = null;
      });
      if (_tab == _MainTab.logs) {
        await _loadOperations(silent: true);
      }
    } catch (_) {
      // Giữ dữ liệu DB hiện có khi router bận thoáng qua
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _rescan() async {
    if (_rescanning) return;
    HapticFeedback.lightImpact();
    setState(() => _rescanning = true);
    try {
      final res = await widget.api.rescanRouter();
      if (!mounted) return;
      setState(() {
        _snapshot = res.snapshot;
        _error = null;
      });
      if (res.newPendingCount > 0) {
        showMessage(context, 'Phát hiện ${res.newPendingCount} thiết bị mới trong Hàng chờ.');
      } else if (res.discrepancyCount > 0) {
        showMessage(context, 'Quét xong: có ${res.discrepancyCount} sai lệch với Router.');
      } else {
        showMessage(context, 'Đã quét Router — mọi thiết bị khớp với DB.');
      }
      if (_tab == _MainTab.logs) {
        await _loadOperations(silent: true);
      }
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => _rescanning = false);
    }
  }

  Future<void> _loadOperations({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loadingLogs = true);
    try {
      final ops = await widget.api.getOperations(limit: 120);
      if (!mounted) return;
      setState(() => _operations = ops);
    } catch (e) {
      if (!silent && mounted) showMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => _loadingLogs = false);
    }
  }

  Future<void> _openPairing() async {
    HapticFeedback.mediumImpact();
    PairingStatus pairing = _snapshot?.diagnostics.pairing ?? const PairingStatus(active: false, remainingSeconds: 0);
    if (!pairing.active) {
      try {
        pairing = await widget.api.startPairing(durationSeconds: 300);
        await _reloadDbOnly();
      } catch (e) {
        if (mounted) showMessage(context, e.toString());
        return;
      }
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PairingQrSheet(
        api: widget.api,
        initialPairing: pairing,
        onChanged: _reloadDbOnly,
        onStopped: _reloadDbOnly,
        onApproveCustom: (c) async {
          if (!mounted) return;
          final ok = await showApproveDeviceSheet(
            context,
            api: widget.api,
            mac: c.mac,
            initialName: c.displayName,
          );
          if (ok) await _reloadDbOnly();
        },
      ),
    );
  }

  Future<void> _stopPairingQuick() async {
    try {
      await widget.api.stopPairing();
      HapticFeedback.mediumImpact();
      if (mounted) showMessage(context, 'Đã khóa Whitelist lại ngay.');
      await _reloadDbOnly();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _reconcile(String strategy, {String? mac}) async {
    setState(() => _reconciling = true);
    try {
      final res = await widget.api.reconcile(strategy: strategy, mac: mac);
      HapticFeedback.lightImpact();
      if (!mounted) return;
      setState(() => _snapshot = res.snapshot);
      showMessage(context, res.message);
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => _reconciling = false);
    }
  }

  Future<void> _togglePolicy(DeviceItem d, String mode) async {
    setState(() => _busyMac = d.mac);
    try {
      final msg = await widget.api.setAccessPolicy(d.mac, mode: mode);
      HapticFeedback.lightImpact();
      if (mounted) showMessage(context, msg);
      await _reloadDbOnly();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => _busyMac = null);
    }
  }

  Future<void> _openTimer(DeviceItem d) async {
    final ok = await showTimedAccessSheet(context, api: widget.api, device: d);
    if (ok) await _reloadDbOnly();
  }

  Future<void> _openApprove(DeviceItem d) async {
    final ok = await showApproveDeviceSheet(
      context,
      api: widget.api,
      mac: d.mac,
      initialName: d.displayName,
      initialNotes: d.notes,
    );
    if (ok) await _reloadDbOnly();
  }

  Future<void> _renameDevice(DeviceItem d) async {
    final nameCtrl = TextEditingController(text: d.displayName);
    final notesCtrl = TextEditingController(text: d.notes);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đổi tên thiết bị', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Tên quản lý'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(labelText: 'Ghi chú'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lưu')),
        ],
      ),
    );
    final newName = nameCtrl.text.trim();
    final newNotes = notesCtrl.text.trim();
    nameCtrl.dispose();
    notesCtrl.dispose();
    if (saved != true || newName.isEmpty) return;

    setState(() => _busyMac = d.mac);
    try {
      await widget.api.renameDevice(d.mac, newName, notes: newNotes);
      HapticFeedback.lightImpact();
      if (mounted) showMessage(context, 'Đã đổi tên thành "$newName".');
      await _reloadDbOnly();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => _busyMac = null);
    }
  }

  Future<void> _deleteDevice(DeviceItem d) async {
    final ok = await confirmAction(
      context,
      title: 'Xóa "${d.displayName}"?',
      message: 'Thiết bị sẽ bị gỡ khỏi danh sách quản lý và chặn Wi-Fi trên Router. Bạn vẫn có thể khôi phục sau.',
      confirmLabel: 'Xóa',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busyMac = d.mac);
    try {
      final msg = await widget.api.deleteDevice(d.mac);
      HapticFeedback.mediumImpact();
      if (mounted) showMessage(context, msg);
      await _reloadDbOnly();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => _busyMac = null);
    }
  }

  void _openDetailSheet(DeviceItem d) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DeviceHistorySheet(
        api: widget.api,
        device: d,
        onApprove: d.isPending ? () => _openApprove(d) : null,
        onTimer: d.isManaged ? () => _openTimer(d) : null,
        onTogglePolicy: d.isManaged ? (mode) => _togglePolicy(d, mode) : null,
        onRename: d.isManaged ? () => _renameDevice(d) : null,
        onDelete: () => _deleteDevice(d),
      ),
    );
  }

  Future<void> _handleOverflowAction(String action) async {
    final diag = _snapshot?.diagnostics;
    switch (action) {
      case 'manual':
        final ok = await showManualMacSheet(context, api: widget.api);
        if (ok) await _reloadDbOnly();
        break;
      case 'filter_mode':
        final isWl = diag?.isWhitelistMode ?? true;
        final target = isWl ? 'blacklist' : 'whitelist';
        final confirm = await confirmAction(
          context,
          title: 'Chuyển sang ${isWl ? 'Blacklist' : 'Whitelist'}?',
          message: isWl
              ? 'Chế độ Blacklist cho phép mọi máy biết mật khẩu vào Wi-Fi trừ máy bị chặn.'
              : 'Chế độ Whitelist chỉ cho phép các thiết bị đã duyệt trong danh sách quản lý.',
          confirmLabel: 'Chuyển ngay',
        );
        if (!confirm || !mounted) return;
        try {
          final msg = await widget.api.switchFilterMode(target);
          if (mounted) showMessage(context, msg);
          await _syncSilent();
        } catch (e) {
          if (mounted) showMessage(context, e.toString());
        }
        break;
      case 'restore':
        try {
          final n = await widget.api.restoreDeleted();
          if (mounted) showMessage(context, 'Đã khôi phục $n thiết bị đã xóa.');
          await _reloadDbOnly();
        } catch (e) {
          if (mounted) showMessage(context, e.toString());
        }
        break;
      case 'biometric':
        if (!_biometricSupported) {
          showMessage(context, 'Thiết bị này chưa cài đặt Face ID / Vân tay / Mã PIN.');
          return;
        }
        final next = !_biometricEnabled;
        if (next) {
          final ok = await widget.biometric.authenticate(reason: 'Xác nhận bật khóa $_biometricLabel');
          if (!ok || !mounted) return;
        }
        await widget.store.setBiometricLockEnabled(next);
        if (!mounted) return;
        setState(() => _biometricEnabled = next);
        showMessage(context, next ? 'Đã bật khóa $_biometricLabel.' : 'Đã tắt khóa $_biometricLabel.');
        break;
      case 'change_pwd':
        await _showChangePasswordDialog();
        break;
      case 'update':
        if (_availableUpdate != null) {
          await showAppUpdateSheet(
            context,
            updater: _updater,
            currentVersion: _appVersion.isEmpty ? '2.0.0' : _appVersion,
            release: _availableUpdate!,
          );
        } else {
          await _checkAppUpdate(silent: false);
        }
        break;
      case 'logout':
        final ok = await confirmAction(
          context,
          title: 'Đăng xuất tài khoản?',
          message: 'Bạn sẽ cần nhập lại mật khẩu cho phiên đăng nhập tiếp theo.',
          confirmLabel: 'Đăng xuất',
          destructive: true,
        );
        if (ok && mounted) widget.onLogout();
        break;
    }
  }

  Future<void> _showChangePasswordDialog() async {
    final curCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đổi mật khẩu đăng nhập', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: curCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Mật khẩu hiện tại'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: newCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Mật khẩu mới (≥ 6 ký tự)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cập nhật')),
        ],
      ),
    );
    final cur = curCtrl.text;
    final nxt = newCtrl.text;
    curCtrl.dispose();
    newCtrl.dispose();
    if (ok != true) return;
    if (nxt.length < 6) {
      if (mounted) showMessage(context, 'Mật khẩu mới cần ít nhất 6 ký tự.');
      return;
    }
    try {
      final msg = await widget.api.changePassword(cur, nxt);
      if (mounted) showMessage(context, msg);
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  List<DeviceItem> _filteredDevices() {
    final all = _snapshot?.devices ?? const <DeviceItem>[];
    final q = _query.trim().toLowerCase();
    final isWl = _snapshot?.diagnostics.isWhitelistMode ?? true;

    final list = all.where((d) {
      if (_tab == _MainTab.managed && !d.isManaged) return false;
      if (_tab == _MainTab.pending && !d.isPending) return false;

      if (_tab == _MainTab.managed) {
        final allowed = d.isAllowedInMode(isWl);
        final hasTimer = d.accessExpiresAt != null && allowed;
        switch (_filter) {
          case _ManagedFilter.all:
            break;
          case _ManagedFilter.online:
            if (!d.online) return false;
            break;
          case _ManagedFilter.timed:
            if (!hasTimer) return false;
            break;
          case _ManagedFilter.blocked:
            if (allowed) return false;
            break;
        }
      }

      if (q.isNotEmpty) {
        final hay = '${d.displayName} ${d.originName} ${d.mac} ${d.ips.join(' ')} ${d.notes}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    list.sort((a, b) {
      if (a.hasDiscrepancy != b.hasDiscrepancy) return a.hasDiscrepancy ? -1 : 1;
      if (a.online != b.online) return a.online ? -1 : 1;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return list;
  }

  Widget _buildSyncPill() {
    final driftCount = _snapshot?.discrepancies.length ?? 0;
    Color color = AppColors.good;
    String label = 'Khớp Router';
    if (_syncing || _rescanning) {
      color = AppColors.blue;
      label = 'Đang đối soát...';
    } else if (driftCount > 0) {
      color = AppColors.warn;
      label = '$driftCount lệch Router';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 0.75),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
  }

  Widget _buildDeviceCard(DeviceItem d, bool isWl) {
    final allowed = d.isAllowedInMode(isWl);
    final rem = (d.isManaged && allowed && d.accessExpiresAt != null)
        ? (computeRemainingSeconds(d.accessExpiresAt, _now) ?? d.accessRemainingSeconds)
        : null;
    final hasTimer = rem != null;
    final busy = _busyMac == d.mac;

    // Unified left status icon: combines Drift / Blocked / Timed / Online / Offline so device name gets 100% width.
    IconData statusIcon;
    Color statusColor;
    if (d.hasDiscrepancy) {
      statusIcon = Icons.warning_amber_rounded;
      statusColor = AppColors.warn;
    } else if (d.isManaged && !allowed) {
      statusIcon = Icons.block_rounded;
      statusColor = AppColors.bad;
    } else if (hasTimer) {
      statusIcon = Icons.hourglass_top_rounded;
      statusColor = AppColors.warn;
    } else if (d.online) {
      statusIcon = Icons.wifi_rounded;
      statusColor = AppColors.good;
    } else {
      statusIcon = Icons.wifi_off_rounded;
      statusColor = AppColors.textSecondary;
    }

    String subtitle;
    Color subtitleColor = AppColors.textSecondary;
    if (hasTimer) {
      final conn = d.online ? (d.wifiBand ?? 'Online') : 'Offline';
      subtitle = '⏱ ${formatCountdown(rem)} • $conn';
      subtitleColor = const Color(0xFFFFD166);
    } else if (d.isManaged && !allowed) {
      subtitle = 'Đang chặn${d.ips.isNotEmpty ? ' • ${d.ips.first}' : ''}';
      subtitleColor = AppColors.bad;
    } else if (d.online) {
      final parts = <String>[
        if (d.wifiBand != null && d.wifiBand!.isNotEmpty) d.wifiBand!,
        if (d.ips.isNotEmpty) d.ips.first,
      ];
      subtitle = parts.isEmpty ? 'Đang online' : parts.join(' • ');
    } else {
      subtitle = 'Offline • ${formatRelativeIso(d.lastSeenAt)}';
    }

    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      margin: const EdgeInsets.only(bottom: 10),
      borderColor: d.hasDiscrepancy
          ? AppColors.warn.withValues(alpha: 0.55)
          : (d.isManaged && !allowed ? AppColors.bad.withValues(alpha: 0.32) : null),
      onTap: () => _openDetailSheet(d),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: statusColor.withValues(alpha: 0.35), width: 0.75),
            ),
            child: Icon(statusIcon, color: statusColor, size: 20),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d.displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.2),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: subtitleColor),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (d.isManaged) ...[
            SizedBox(
              width: 34,
              height: 34,
              child: IconButton(
                padding: EdgeInsets.zero,
                tooltip: hasTimer ? 'Gia hạn hẹn giờ' : 'Hẹn giờ 2g',
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.warn.withValues(alpha: 0.14),
                  foregroundColor: const Color(0xFFFFD166),
                  side: BorderSide(color: AppColors.warn.withValues(alpha: 0.4), width: 0.75),
                ),
                onPressed: busy ? null : () => _openTimer(d),
                icon: const Icon(Icons.timer_outlined, size: 17),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              height: 34,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: allowed ? AppColors.bad.withValues(alpha: 0.88) : AppColors.good,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(56, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: busy ? null : () => _togglePolicy(d, allowed ? 'blocked' : 'permanent'),
                child: busy
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(allowed ? 'Chặn' : 'Mở', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              ),
            ),
          ] else ...[
            SizedBox(
              height: 34,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.good,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(64, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: busy ? null : () => _openApprove(d),
                child: const Text('Quản lý', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 4),
            SizedBox(
              width: 34,
              height: 34,
              child: IconButton(
                padding: EdgeInsets.zero,
                onPressed: busy ? null : () => _deleteDevice(d),
                icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.bad),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snapshot;
    final diag = snap?.diagnostics;
    final pairing = diag?.pairing;
    final isWl = diag?.isWhitelistMode ?? true;
    final discrepancies = snap?.discrepancies ?? const <SyncDiscrepancy>[];
    final items = _filteredDevices();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.accent,
          onRefresh: () async {
            if (_tab == _MainTab.logs) {
              await _loadOperations();
            } else {
              await _syncSilent();
            }
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
            children: [
              // Header
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Thiết bị',
                      style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.6),
                    ),
                  ),
                  _buildSyncPill(),
                ],
              ),
              const SizedBox(height: 12),

              // Primary Actions Row: Ghép nối + QR, Rescan, and ⋯ overflow
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: pairing?.active == true ? AppColors.warn : AppColors.accent,
                        foregroundColor: pairing?.active == true ? Colors.black : Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      onPressed: _openPairing,
                      icon: Icon(pairing?.active == true ? Icons.qr_code_2_rounded : Icons.add_link_rounded, size: 18),
                      label: Text(
                        pairing?.active == true ? 'Đang mở QR' : 'Ghép nối + QR',
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    ),
                    onPressed: _rescanning ? null : _rescan,
                    icon: _rescanning
                        ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.radar_rounded, size: 18),
                    label: const Text('Rescan', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 6),
                  PopupMenuButton<String>(
                    onSelected: _handleOverflowAction,
                    color: const Color(0xFF1C1C1E),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: AppColors.rim, width: 0.75),
                    ),
                    icon: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppColors.glass,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppColors.rim, width: 0.75),
                          ),
                          child: const Icon(Icons.more_horiz_rounded, size: 20),
                        ),
                        if (_availableUpdate != null)
                          Positioned(
                            top: 1,
                            right: 1,
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: const BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                            ),
                          ),
                      ],
                    ),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'manual',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.add_circle_outline_rounded, size: 19),
                          title: Text('Thêm MAC thủ công'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'filter_mode',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.shield_outlined, size: 19),
                          title: Text(isWl ? 'Chuyển sang Blacklist' : 'Chuyển sang Whitelist'),
                        ),
                      ),
                      if ((snap?.deletedCount ?? 0) > 0)
                        PopupMenuItem(
                          value: 'restore',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.restore_rounded, size: 19),
                            title: Text('Khôi phục ${snap!.deletedCount} máy đã xóa'),
                          ),
                        ),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'biometric',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            _biometricEnabled ? Icons.fingerprint_rounded : Icons.lock_open_rounded,
                            size: 19,
                            color: _biometricEnabled ? AppColors.good : AppColors.textSecondary,
                          ),
                          title: Text('Khóa $_biometricLabel'),
                          subtitle: Text(
                            _biometricSupported ? (_biometricEnabled ? 'Đang bật' : 'Đang tắt') : 'Chưa hỗ trợ',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'change_pwd',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.password_rounded, size: 19),
                          title: Text('Đổi mật khẩu'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'update',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            Icons.system_update_rounded,
                            size: 19,
                            color: _availableUpdate != null ? AppColors.accent : null,
                          ),
                          title: Text(
                            _availableUpdate != null ? 'Cập nhật v${_availableUpdate!.version}' : 'Kiểm tra cập nhật',
                            style: TextStyle(color: _availableUpdate != null ? AppColors.accent : null),
                          ),
                          subtitle: Text(
                            _checkingUpdate
                                ? 'Đang kiểm tra GitHub...'
                                : (_appVersion.isEmpty ? 'GitHub Releases' : 'Hiện tại: v$_appVersion'),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'logout',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.logout_rounded, size: 19, color: AppColors.bad),
                          title: Text('Đăng xuất', style: TextStyle(color: AppColors.bad)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              // App Update Available Banner (GitHub Releases)
              if (_availableUpdate != null && !_updateBannerDismissed) ...[
                const SizedBox(height: 12),
                GlassCard(
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                  margin: EdgeInsets.zero,
                  borderColor: AppColors.accent.withValues(alpha: 0.6),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.system_update_rounded, color: AppColors.accent, size: 19),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Có bản cập nhật v${_availableUpdate!.version}',
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                            ),
                            const Text(
                              'Tải & tự cài đặt trực tiếp từ GitHub Releases',
                              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => showAppUpdateSheet(
                          context,
                          updater: _updater,
                          currentVersion: _appVersion.isEmpty ? '2.0.0' : _appVersion,
                          release: _availableUpdate!,
                        ),
                        child: const Text('Cập nhật', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        icon: const Icon(Icons.close_rounded, size: 17, color: AppColors.textSecondary),
                        onPressed: () => setState(() => _updateBannerDismissed = true),
                      ),
                    ],
                  ),
                ),
              ],

              // Active Pairing Banner
              if (pairing != null && pairing.active) ...[
                const SizedBox(height: 12),
                GlassCard(
                  padding: const EdgeInsets.all(13),
                  borderColor: AppColors.warn.withValues(alpha: 0.6),
                  child: Row(
                    children: [
                      const Icon(Icons.auto_awesome_rounded, color: AppColors.warn, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Đang mở ghép nối Wi-Fi', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                            Text(
                              'Tự khóa sau ${formatCountdown(computeRemainingSeconds(pairing.expiresAt, _now) ?? pairing.remainingSeconds)}',
                              style: const TextStyle(fontSize: 12, color: Color(0xFFFFD166)),
                            ),
                          ],
                        ),
                      ),
                      TextButton(onPressed: _openPairing, child: const Text('Mở QR')),
                      TextButton(
                        onPressed: _stopPairingQuick,
                        child: const Text('Khóa', style: TextStyle(color: AppColors.bad)),
                      ),
                    ],
                  ),
                ),
              ],

              // Discrepancy Banner
              if (discrepancies.isNotEmpty) ...[
                const SizedBox(height: 10),
                GlassCard(
                  padding: const EdgeInsets.all(14),
                  borderColor: AppColors.warn.withValues(alpha: 0.65),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.sync_problem_rounded, color: AppColors.warn, size: 19),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Có ${discrepancies.length} sai lệch giữa DB và Router',
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Color(0xFFFFD166)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final d in discrepancies.take(3))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '• ${d.displayName}: ${d.message}',
                            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                        ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.warn,
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(vertical: 9),
                              ),
                              onPressed: _reconciling ? null : () => _reconcile('push_db_to_router'),
                              child: const Text('Đẩy DB → Router', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 9)),
                              onPressed: _reconciling ? null : () => _reconcile('pull_router_to_db'),
                              child: const Text('Theo Router', style: TextStyle(fontSize: 12.5)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 12),

              // 3 Sub-tabs: Quản lý | Hàng chờ | Nhật ký
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.glass,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.rim, width: 0.75),
                ),
                child: Row(
                  children: [
                    _mainTabButton('Quản lý (${snap?.managedCount ?? 0})', _MainTab.managed),
                    _mainTabButton('Hàng chờ (${snap?.pendingCount ?? 0})', _MainTab.pending),
                    _mainTabButton('Nhật ký', _MainTab.logs),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              if (_tab != _MainTab.logs) ...[
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Tìm tên thiết bị, MAC, IP...',
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                  ),
                ),
                if (_tab == _MainTab.managed) ...[
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _filterChip('Tất cả', _ManagedFilter.all),
                        const SizedBox(width: 6),
                        _filterChip('Online', _ManagedFilter.online),
                        const SizedBox(width: 6),
                        _filterChip('Hẹn giờ (${snap?.timedCount ?? 0})', _ManagedFilter.timed),
                        const SizedBox(width: 6),
                        _filterChip('Đang chặn', _ManagedFilter.blocked),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
              ],

              // Content Area
              if (_loadingDb)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 64),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null && snap == null)
                GlassCard(
                  borderColor: AppColors.bad.withValues(alpha: 0.5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(_error!, style: const TextStyle(color: AppColors.bad)),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: _loadInitialDbThenSync, child: const Text('Thử lại')),
                    ],
                  ),
                )
              else if (_tab == _MainTab.logs)
                _buildLogsView()
              else if (items.isEmpty)
                GlassCard(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      _tab == _MainTab.pending
                          ? 'Hàng chờ đang trống. Bấm Rescan hoặc mở Ghép nối + QR để nhận thiết bị mới.'
                          : 'Không có thiết bị nào khớp bộ lọc hiện tại.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.textSecondary, height: 1.45),
                    ),
                  ),
                )
              else
                for (final d in items) _buildDeviceCard(d, isWl),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mainTabButton(String label, _MainTab tab) {
    final active = _tab == tab;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _tab = tab);
          if (tab == _MainTab.logs && _operations.isEmpty) {
            _loadOperations();
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: active ? AppColors.accent.withValues(alpha: 0.24) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _filterChip(String label, _ManagedFilter f) {
    final selected = _filter == f;
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
      selected: selected,
      selectedColor: AppColors.accent.withValues(alpha: 0.25),
      side: BorderSide(color: selected ? AppColors.accent.withValues(alpha: 0.65) : AppColors.rim, width: 0.75),
      onSelected: (_) {
        HapticFeedback.selectionClick();
        setState(() => _filter = f);
      },
    );
  }

  Widget _buildLogsView() {
    if (_loadingLogs) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_operations.isEmpty) {
      return const GlassCard(
        child: Text('Chưa có lịch sử thao tác nào.', style: TextStyle(color: AppColors.textSecondary)),
      );
    }
    return Column(
      children: [
        for (final op in _operations)
          GlassCard(
            padding: const EdgeInsets.all(13),
            margin: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        operationActionLabel(op.action),
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.accent),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      formatFullDateTime(op.createdAt),
                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ],
                ),
                if (op.targetName.isNotEmpty || op.targetMac.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    op.targetName.isNotEmpty ? '${op.targetName} (${op.targetMac})' : op.targetMac,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ],
                const SizedBox(height: 4),
                Text(op.summary, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.35)),
              ],
            ),
          ),
      ],
    );
  }
}
