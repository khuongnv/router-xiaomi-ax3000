import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/router/device_block_service.dart';
import '../../data/router/router_api.dart';
import '../../data/storage/device_activity_store.dart';
import '../widgets/add_whitelist_device_sheet.dart';
import '../widgets/feedback.dart';
import '../widgets/glass_stat_filter_bar.dart';

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key, required this.api, this.onOpenSystem});
  final RouterApi api;
  final VoidCallback? onOpenSystem;

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  static const _activityStore = DeviceActivityStore();
  late final _service = DeviceBlockService(widget.api);
  final _searchCtrl = TextEditingController();
  List<DeviceItem> _all = const [];
  // Mặc định khởi tạo hướng Whitelist để giữ giao diện nhất quán, tránh giật đổi bố cục khi đang tải.
  RouterBlockDiagnostics _diag = const RouterBlockDiagnostics(
    isApMode: false,
    ipv6Enabled: false,
    wifiFilterEnabled: true,
    wifiFilterMode: 1,
    activeRuleCount: 0,
  );
  String _tab = 'all';
  String _query = '';
  bool _loading = true;
  bool _hasLoaded = false;
  int _hiddenCount = 0;
  DateTime? _pairingExpiresAt;
  final Set<String> _busyMacs = {};

  @override
  void initState() {
    super.initState();
    unawaited(_hydrateCachedMode());
    _load();
  }

  Future<void> _hydrateCachedMode() async {
    final isWl = await _activityStore.loadLastWhitelistMode(defaultValue: true);
    if (!mounted || _hasLoaded) return;
    setState(() {
      _diag = RouterBlockDiagnostics(
        isApMode: _diag.isApMode,
        ipv6Enabled: _diag.ipv6Enabled,
        wifiFilterEnabled: true,
        wifiFilterMode: isWl ? 1 : 0,
        activeRuleCount: _diag.activeRuleCount,
      );
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final snap = await _service.loadSnapshot();
      var pairingExp = await _activityStore.loadPairingExpiresAt();
      // Nếu router đã bật lại Whitelist, xoá cờ cửa sổ ghép nối cũ.
      if (snap.diagnostics.isWhitelistMode && pairingExp != null) {
        await _activityStore.savePairingExpiresAt(null);
        pairingExp = null;
      }
      if (snap.diagnostics.wifiFilterEnabled) {
        unawaited(_activityStore.saveLastWhitelistMode(snap.diagnostics.isWhitelistMode));
      }
      if (mounted) {
        setState(() {
          _all = snap.devices;
          _diag = snap.diagnostics;
          _hiddenCount = snap.hiddenCount;
          _pairingExpiresAt = pairingExp;
          _hasLoaded = true;
        });
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openAddWhitelistSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: AppColors.rim, width: 0.75),
      ),
      builder: (_) => AddWhitelistDeviceSheet(
        service: _service,
        activityStore: _activityStore,
        initialExpiresAt: _pairingExpiresAt,
        onChanged: () {
          if (mounted) unawaited(_load());
        },
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _relockWhitelistNow() async {
    setState(() => _loading = true);
    try {
      final r = await _service.closePairingWindow();
      await _activityStore.savePairingExpiresAt(null);
      if (mounted) {
        if (r['code'] == 0) {
          showMessage(context, '✓ Đã khoá lại Whitelist an toàn');
        } else {
          showResult(context, r);
        }
      }
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _syncOnlineToWhitelist() async {
    final missing = _all.where((d) => d.online && !d.whitelisted).toList();
    if (missing.isEmpty) return;
    if (!await confirmAction(context, 'Thêm ${missing.length} thiết bị đang online vào Whitelist?', ok: 'Thêm')) return;
    setState(() => _loading = true);
    try {
      final added = await _service.syncOnlineToWhitelist(_all);
      if (mounted) showMessage(context, '✓ Đã thêm $added thiết bị vào Whitelist');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleAccess(DeviceItem device, bool allow) async {
    if (_busyMacs.contains(device.mac)) return;
    final isWl = _diag.isWhitelistMode;

    if (isWl && !allow && _diag.activeRuleCount <= 1) {
      showMessage(context, '⚠️ Không thể gỡ thiết bị cuối cùng trong Whitelist. Hãy đổi chế độ trong tab Hệ thống.');
      return;
    }

    if (!allow) {
      final msg = isWl
          ? 'Gỡ "${device.displayName}" khỏi Whitelist (ngắt Wi-Fi thiết bị này)?'
          : 'Chặn Wi-Fi thiết bị "${device.displayName}"?';
      if (!await confirmAction(context, msg, destructive: true, ok: isWl ? 'Gỡ quyền' : 'Chặn')) {
        return;
      }
    }

    setState(() => _busyMacs.add(device.mac));
    try {
      final Map<String, dynamic> r;
      if (isWl) {
        r = allow ? await _service.addToWhitelist(device) : await _service.removeFromWhitelist(device, _diag.activeRuleCount);
      } else {
        r = allow ? await _service.unblockDevice(device) : await _service.blockDevice(device, _diag);
      }
      if (mounted) showResult(context, r);
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busyMacs.remove(device.mac));
    }
  }

  Future<void> _rename(DeviceItem device) async {
    final ctrl = TextEditingController(text: device.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đổi tên thiết bị'),
        content: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(labelText: 'Tên mới')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Lưu')),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty) return;
    try {
      final r = await _service.renameDevice(device.mac, name);
      if (mounted) showResult(context, r);
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    }
  }

  Future<void> _cleanOffline() async {
    final cnt = _all.where((d) => d.isCleanable).length;
    if (cnt == 0) return;
    if (!await confirmAction(
      context,
      'Dọn gọn $cnt thiết bị đã offline (không thuộc Whitelist/Blacklist)?\nBạn có thể bấm Rescan bất cứ lúc nào để khôi phục lại toàn bộ danh sách từ router.',
      ok: 'Dọn gọn',
    )) {
      return;
    }
    final cleaned = await _service.cleanOfflineDevices(_all);
    if (mounted) showMessage(context, '✓ Đã dọn gọn $cleaned thiết bị offline');
    await _load();
  }

  /// Xoá toàn bộ danh sách đã ẩn cục bộ và quét lại nguyên bản từ router.
  Future<void> _rescanFromRouter() async {
    if (_loading) return;
    await _service.restoreHiddenDevices();
    await _load();
    if (mounted) showMessage(context, '✓ Đã quét lại toàn bộ danh sách thiết bị từ router');
  }

  Future<void> _unblockAll() async {
    final blocked = _all.where((x) => x.isBlocked).toList();
    if (blocked.isEmpty) return;
    if (!await confirmAction(context, 'Bỏ chặn tất cả ${blocked.length} thiết bị?', ok: 'Bỏ chặn')) return;
    try {
      await _service.unblockAll(blocked);
      if (mounted) showMessage(context, '✓ Đã bỏ chặn ${blocked.length} thiết bị');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    }
  }

  void _showWarningsDialog(List<String> warnings) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Lưu ý bộ lọc Wi-Fi'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final w in warnings)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('• $w', style: const TextStyle(fontSize: 13, height: 1.4)),
                ),
            ],
          ),
          actions: [
            if (widget.onOpenSystem != null)
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  widget.onOpenSystem?.call();
                },
                child: const Text('Mở Hệ thống'),
              ),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đã hiểu')),
          ],
        ),
      );

  void _showRandomMacHelp(DeviceItem device) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Địa chỉ MAC ngẫu nhiên'),
          content: Text(
            'Thiết bị "${device.displayName}" (${device.mac}) đang bật tính năng Địa chỉ Wi-Fi riêng tư (Randomized MAC).\n\n'
            'Khi bị chặn ở chế độ Blacklist, điện thoại có thể tự xoay sang MAC mới để kết nối lại. Hãy bật chế độ Whitelist trong tab Hệ thống hoặc tắt "Địa chỉ Wi-Fi riêng tư" trên thiết bị đó.',
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đã hiểu'))],
        ),
      );

  void _showDeviceSheet(DeviceItem d, bool isWl) {
    final allowed = d.isAllowedInMode(isWl);
    final conn = d.wifiBand != null ? '${d.wifiBand} · ${d.signal ?? 0}%' : (d.isLan ? 'LAN' : 'Không rõ');
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: AppColors.rim, width: 0.75),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)),
                ),
              ),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(d.displayName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      d.online ? 'Đang kết nối · $conn' : _lastUsedLabel(d),
                      style: TextStyle(fontSize: 12.5, color: d.online ? AppColors.good : AppColors.textSecondary),
                    ),
                  ]),
                ),
                _MicroTag(
                  label: allowed ? (isWl ? 'Trong Whitelist' : 'Cho phép') : (isWl ? 'Chưa cho phép' : 'Đang chặn'),
                  color: allowed ? AppColors.good : AppColors.bad,
                ),
              ]),
              const SizedBox(height: 14),
              _InfoLine(label: 'Địa chỉ MAC', value: d.mac),
              if (d.ips.isNotEmpty) _InfoLine(label: 'Địa chỉ IP', value: d.ips.join(', ')),
              _InfoLine(label: 'Hoạt động', value: _lastUsedLabel(d)),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _rename(d);
                    },
                    icon: const Icon(Icons.edit_rounded, size: 16),
                    label: const Text('Đổi tên'),
                  ),
                ),
                if (d.isRandomizedMac) ...[
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _showRandomMacHelp(d);
                    },
                    icon: const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.warn),
                    label: const Text('MAC ngẫu nhiên', style: TextStyle(color: AppColors.warn)),
                  ),
                ],
              ]),
            ],
          ),
        ),
      ),
    );
  }

  String _lastUsedLabel(DeviceItem d) {
    if (d.online) {
      return d.sessionSeconds > 0 ? 'Đang dùng · ${formatDuration(d.sessionSeconds)}' : 'Đang dùng';
    }
    if (d.lastSeenAt != null) {
      final base = formatLastSeen(d.lastSeenAt);
      return d.sessionSeconds > 0 ? '$base · ${formatDuration(d.sessionSeconds)}' : base;
    }
    if (d.sessionSeconds > 0) {
      return 'Phiên cuối ${formatDuration(d.sessionSeconds)}';
    }
    return 'Chưa ghi nhận';
  }

  @override
  Widget build(BuildContext context) {
    final isWl = _diag.isWhitelistMode;
    final onlineCount = _all.where((x) => x.online).length;
    final allowedCount = _all.where((x) => x.isAllowedInMode(isWl)).length;
    final deniedCount = _all.length - allowedCount;
    final blockedCount = _all.where((x) => x.isBlocked).length;

    // Cố định 4 cột đồng nhất cho cả Whitelist & Blacklist -> không bao giờ giật layout lúc load hay đổi chế độ.
    final filterOptions = [
      StatFilterOption(key: 'all', label: 'Tất cả', count: _all.length, accentColor: AppColors.accent),
      StatFilterOption(key: 'online', label: 'Online', count: onlineCount, accentColor: AppColors.good),
      StatFilterOption(key: 'allowed', label: 'Cho phép', count: allowedCount, accentColor: AppColors.blue),
      StatFilterOption(key: 'denied', label: 'Chưa phép', count: deniedCount, accentColor: AppColors.bad),
    ];

    final ql = _query.trim().toLowerCase();
    final list = _all.where((x) {
      return switch (_tab) {
        'online' => x.online,
        'allowed' => x.isAllowedInMode(isWl),
        'denied' => !x.isAllowedInMode(isWl),
        _ => true,
      };
    }).where((x) => ql.isEmpty || [x.name, x.originName, x.mac, ...x.ips].join(' ').toLowerCase().contains(ql)).toList();

    final missingOnline = isWl ? _all.where((x) => x.online && !x.whitelisted).toList() : const <DeviceItem>[];
    final cleanableCount = _all.where((x) => x.isCleanable).length;
    final warnings = [
      if (_hasLoaded) ..._diag.warnings,
      if (_hasLoaded && isWl && _all.any((x) => x.whitelisted && x.isRandomizedMac))
        'Một số máy trong Whitelist đang bật MAC ngẫu nhiên — nên tắt trên máy đó để tránh đổi MAC.',
    ];

    final modeColor = isWl ? AppColors.good : (blockedCount > 0 ? AppColors.bad : AppColors.textSecondary);
    final ruleCountText = _hasLoaded ? '${_diag.activeRuleCount}' : '...';
    final modeText = isWl ? 'Whitelist · $ruleCountText cho phép' : 'Blacklist · $ruleCountText chặn';
    final hasOpenPairingBanner = _pairingExpiresAt != null && !_diag.wifiFilterEnabled;
    final pairingExpired = hasOpenPairingBanner && _pairingExpiresAt!.isBefore(DateTime.now());

    return Column(children: [
      // 1. Header Strip siêu gọn: trạng thái chế độ (chỉ đọc) + nút Thêm (Whitelist) + nút Dọn + Menu ⋯
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
        child: Row(children: [
          Flexible(
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: widget.onOpenSystem,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: modeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: modeColor.withValues(alpha: 0.32), width: 0.75),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: modeColor)),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      modeText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: modeColor),
                    ),
                  ),
                  if (widget.onOpenSystem != null) ...[
                    const SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, size: 15, color: modeColor.withValues(alpha: 0.85)),
                  ],
                ]),
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (isWl || hasOpenPairingBanner)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: _openAddWhitelistSheet,
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: AppColors.good.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.good.withValues(alpha: 0.42), width: 0.75),
                  ),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.add_rounded, size: 15, color: AppColors.good),
                    SizedBox(width: 3),
                    Text('Thêm', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.good)),
                  ]),
                ),
              ),
            ),
          if (cleanableCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: _cleanOffline,
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: AppColors.glass,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.rim, width: 0.75),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.cleaning_services_rounded, size: 13, color: AppColors.textSecondary),
                    const SizedBox(width: 5),
                    Text('Dọn ($cleanableCount)', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
          PopupMenuButton<String>(
            tooltip: 'Tuỳ chọn',
            color: const Color(0xFF1C1C1E),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: AppColors.rim, width: 0.75),
            ),
            onSelected: (action) {
              switch (action) {
                case 'add_whitelist':
                  _openAddWhitelistSheet();
                case 'sync_online':
                  _syncOnlineToWhitelist();
                case 'unblock_all':
                  _unblockAll();
                case 'rescan':
                  _rescanFromRouter();
                case 'open_system':
                  widget.onOpenSystem?.call();
                case 'refresh':
                  _load();
              }
            },
            itemBuilder: (_) => [
              if (isWl || hasOpenPairingBanner)
                const PopupMenuItem(
                  value: 'add_whitelist',
                  child: Row(children: [
                    Icon(Icons.person_add_alt_1_rounded, size: 18, color: AppColors.good),
                    SizedBox(width: 10),
                    Text('Thêm thiết bị mới vào Whitelist'),
                  ]),
                ),
              if (isWl && missingOnline.isNotEmpty)
                PopupMenuItem(
                  value: 'sync_online',
                  child: Row(children: [
                    const Icon(Icons.add_circle_outline_rounded, size: 18, color: AppColors.good),
                    const SizedBox(width: 10),
                    Text('Thêm ${missingOnline.length} máy online vào Whitelist'),
                  ]),
                ),
              if (!isWl && blockedCount > 0)
                PopupMenuItem(
                  value: 'unblock_all',
                  child: Row(children: [
                    const Icon(Icons.lock_open_rounded, size: 18, color: AppColors.accent),
                    const SizedBox(width: 10),
                    Text('Bỏ chặn tất cả ($blockedCount)'),
                  ]),
                ),
              PopupMenuItem(
                value: 'rescan',
                child: Row(children: [
                  const Icon(Icons.radar_rounded, size: 18, color: AppColors.blue),
                  const SizedBox(width: 10),
                  Text(_hiddenCount > 0 ? 'Rescan toàn bộ từ router (+$_hiddenCount đã ẩn)' : 'Rescan toàn bộ từ router'),
                ]),
              ),
              if (widget.onOpenSystem != null)
                const PopupMenuItem(
                  value: 'open_system',
                  child: Row(children: [
                    Icon(Icons.shield_outlined, size: 18, color: AppColors.good),
                    SizedBox(width: 10),
                    Text('Đổi chế độ lọc (Hệ thống)'),
                  ]),
                ),
              const PopupMenuItem(
                value: 'refresh',
                child: Row(children: [
                  Icon(Icons.refresh_rounded, size: 18, color: AppColors.textSecondary),
                  SizedBox(width: 10),
                  Text('Làm mới danh sách'),
                ]),
              ),
            ],
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: AppColors.glass,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.rim, width: 0.75),
              ),
              child: const Icon(Icons.more_horiz_rounded, size: 17, color: AppColors.textPrimary),
            ),
          ),
        ]),
      ),

      // 1b. Banner nhắc khoá lại Whitelist nếu cửa sổ ghép nối đang mở nền / quên khoá
      if (hasOpenPairingBanner)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: (pairingExpired ? AppColors.bad : AppColors.warn).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: (pairingExpired ? AppColors.bad : AppColors.warn).withValues(alpha: 0.42),
                width: 0.75,
              ),
            ),
            child: Row(children: [
              Icon(
                pairingExpired ? Icons.lock_open_rounded : Icons.radar_rounded,
                size: 16,
                color: pairingExpired ? AppColors.bad : AppColors.warn,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: _openAddWhitelistSheet,
                  child: Text(
                    pairingExpired
                        ? 'Cửa sổ ghép nối đã hết giờ nhưng Whitelist chưa khoá!'
                        : 'Đang mở cửa ghép nối Wi-Fi · chạm để xem máy mới',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: pairingExpired ? AppColors.bad : const Color(0xFFFFD699),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: _loading ? null : _relockWhitelistNow,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.good.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.good.withValues(alpha: 0.50), width: 0.75),
                  ),
                  child: const Text('Khoá lại', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.good)),
                ),
              ),
            ]),
          ),
        ),

      // 2. Ô tìm kiếm Liquid Glass mảnh
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: SizedBox(
          height: 40,
          child: TextField(
            controller: _searchCtrl,
            style: const TextStyle(fontSize: 13.5),
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.glass,
              hintText: 'Tìm tên, IP, MAC...',
              hintStyle: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
              prefixIcon: const Icon(Icons.search_rounded, size: 18, color: AppColors.textSecondary),
              prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 38),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.cancel_rounded, size: 17, color: AppColors.textSecondary),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.rim, width: 0.75),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.rim, width: 0.75),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.accent, width: 0.9),
              ),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
      ),

      // 3. Thanh Thống kê kiêm Bộ lọc Liquid Glass (4 cột cố định cho cả Whitelist & Blacklist)
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: GlassStatFilterBar(
          options: filterOptions,
          selectedKey: _tab,
          onSelected: (k) => setState(() => _tab = k),
        ),
      ),

      // 4. Thanh Rescan trực tiếp trong tab Chưa phép (khôi phục toàn bộ list theo router)
      if (_tab == 'denied')
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF141416),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.rim, width: 0.75),
            ),
            child: Row(children: [
              const Icon(Icons.history_rounded, size: 14, color: AppColors.textSecondary),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  _hiddenCount > 0
                      ? 'Đang ẩn $_hiddenCount máy offline đã dọn'
                      : 'Khôi phục toàn bộ danh sách từ router',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: _loading ? null : _rescanFromRouter,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.blue.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.blue.withValues(alpha: 0.40), width: 0.75),
                  ),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.radar_rounded, size: 13, color: AppColors.blue),
                    SizedBox(width: 4),
                    Text('Rescan', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.blue)),
                  ]),
                ),
              ),
            ]),
          ),
        ),

      // 5. Dòng cảnh báo gọn (chạm để xem chi tiết)
      if (warnings.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _showWarningsDialog(warnings),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.warn.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.warn.withValues(alpha: 0.30), width: 0.75),
              ),
              child: Row(children: [
                const Icon(Icons.info_outline_rounded, size: 14, color: AppColors.warn),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    warnings.first,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: Color(0xFFFFD699)),
                  ),
                ),
                const SizedBox(width: 6),
                const Text('Xem', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.warn)),
              ]),
            ),
          ),
        ),

      if (_loading) const LinearProgressIndicator(minHeight: 2),

      // 6. Danh sách thiết bị
      Expanded(
        child: RefreshIndicator(
          onRefresh: _load,
          child: list.isEmpty
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(24, 48, 24, 120),
                  children: [
                    Column(children: [
                      const Icon(Icons.devices_other_rounded, size: 36, color: AppColors.textSecondary),
                      const SizedBox(height: 10),
                      const Text('Không có thiết bị phù hợp', style: TextStyle(color: AppColors.textSecondary)),
                      if (_tab == 'denied' || _hiddenCount > 0) ...[
                        const SizedBox(height: 14),
                        FilledButton.tonalIcon(
                          onPressed: _loading ? null : _rescanFromRouter,
                          icon: const Icon(Icons.radar_rounded, size: 17),
                          label: Text(_hiddenCount > 0 ? 'Rescan từ router (+$_hiddenCount đã ẩn)' : 'Rescan từ router'),
                        ),
                      ],
                    ]),
                  ],
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final d = list[i];
                    return _DeviceRowCard(
                      device: d,
                      isWhitelistMode: isWl,
                      busy: _busyMacs.contains(d.mac),
                      lastUsedText: _lastUsedLabel(d),
                      onToggle: (v) => _toggleAccess(d, v),
                      onTap: () => _showDeviceSheet(d, isWl),
                      onLongPress: () => _rename(d),
                      onRandomMacTap: () => _showRandomMacHelp(d),
                    );
                  },
                ),
        ),
      ),
    ]);
  }
}

class _DeviceRowCard extends StatelessWidget {
  const _DeviceRowCard({
    required this.device,
    required this.isWhitelistMode,
    required this.busy,
    required this.lastUsedText,
    required this.onToggle,
    required this.onTap,
    required this.onLongPress,
    required this.onRandomMacTap,
  });

  final DeviceItem device;
  final bool isWhitelistMode;
  final bool busy;
  final String lastUsedText;
  final ValueChanged<bool> onToggle;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onRandomMacTap;

  @override
  Widget build(BuildContext context) {
    final allowed = device.isAllowedInMode(isWhitelistMode);
    final conn = device.wifiBand != null ? '${device.wifiBand} · ${device.signal ?? 0}%' : (device.isLan ? 'LAN' : '');
    final techLine = device.ips.isNotEmpty ? '${device.ips.first} · ${device.mac}' : device.mac;
    final avatarColor = !allowed ? AppColors.bad : (device.online ? AppColors.blue : AppColors.textSecondary);
    final showWanOld = !isWhitelistMode && !device.wifiBlocked && device.wanBlocked;
    final showStillOnline = !allowed && device.online;
    final hasExtraTags = showStillOnline || showWanOld || device.isRandomizedMac;

    final radius = BorderRadius.circular(18);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.5),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.glass,
          borderRadius: radius,
          border: Border.all(
            color: !allowed ? AppColors.bad.withValues(alpha: 0.25) : AppColors.rim,
            width: 0.75,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            onLongPress: onLongPress,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    // Avatar 36dp + Online dot
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: Stack(clipBehavior: Clip.none, children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: avatarColor.withValues(alpha: 0.16)),
                          child: Icon(
                            !allowed ? Icons.block_rounded : (device.isLan ? Icons.lan_rounded : Icons.devices_rounded),
                            size: 18,
                            color: avatarColor,
                          ),
                        ),
                        if (device.online)
                          Positioned(
                            right: -1,
                            bottom: -1,
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.good,
                                border: Border.all(color: const Color(0xFF1C1C1E), width: 1.8),
                              ),
                            ),
                          ),
                      ]),
                    ),
                    const SizedBox(width: 11),
                    // 3 tầng thông tin gọn gàng
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Flexible(
                            child: Text(
                              device.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (conn.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                conn,
                                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                              ),
                            ),
                          ],
                        ]),
                        const SizedBox(height: 2),
                        Text(
                          techLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textSecondary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2.5),
                        Row(children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 11.5,
                            color: device.online ? AppColors.good : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              lastUsedText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: device.online ? AppColors.good : AppColors.textSecondary,
                                fontWeight: device.online ? FontWeight.w600 : FontWeight.w400,
                              ),
                            ),
                          ),
                        ]),
                      ]),
                    ),
                    const SizedBox(width: 6),
                    // Toggle Switch tỷ lệ gọn 0.84 chuẩn iOS list row
                    SizedBox(
                      width: 48,
                      height: 32,
                      child: Center(
                        child: busy
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : Transform.scale(
                                scale: 0.84,
                                child: CupertinoSwitch(
                                  value: allowed,
                                  activeTrackColor: AppColors.good,
                                  inactiveTrackColor: AppColors.bad.withValues(alpha: 0.38),
                                  onChanged: onToggle,
                                ),
                              ),
                      ),
                    ),
                  ]),
                  if (hasExtraTags)
                    Padding(
                      padding: const EdgeInsets.only(top: 7, left: 47),
                      child: Wrap(spacing: 6, runSpacing: 5, children: [
                        if (showStillOnline) const _MicroTag(label: 'Vẫn online', color: AppColors.bad),
                        if (showWanOld) const _MicroTag(label: 'Chặn WAN cũ', color: AppColors.warn),
                        if (device.isRandomizedMac)
                          GestureDetector(
                            onTap: onRandomMacTap,
                            child: const _MicroTag(label: 'MAC ngẫu nhiên ⓘ', color: AppColors.warn),
                          ),
                      ]),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MicroTag extends StatelessWidget {
  const _MicroTag({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.32), width: 0.5),
        ),
        child: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color)),
      );
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(width: 96, child: Text(label, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary))),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ),
        ]),
      );
}
