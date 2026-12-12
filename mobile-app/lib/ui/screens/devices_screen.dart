import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/router/device_block_service.dart';
import '../../data/router/router_api.dart';
import '../widgets/feedback.dart';
import '../widgets/glass_card.dart';

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key, required this.api});
  final RouterApi api;

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  late final _service = DeviceBlockService(widget.api);
  List<DeviceItem> _all = const [];
  RouterBlockDiagnostics _diag = const RouterBlockDiagnostics(
    isApMode: false,
    ipv6Enabled: false,
    wifiFilterEnabled: false,
    wifiFilterMode: 0,
    activeRuleCount: 0,
  );
  String _tab = 'all';
  String _query = '';
  bool _loading = true;
  bool _switchingMode = false;
  int _hiddenCount = 0;
  final Set<String> _busyMacs = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final snap = await _service.loadSnapshot();
      if (mounted) {
        setState(() {
          _all = snap.devices;
          _diag = snap.diagnostics;
          _hiddenCount = snap.hiddenCount;
          final isWl = _diag.isWhitelistMode;
          if (isWl && _tab == 'blocked') _tab = 'denied';
          if (!isWl && (_tab == 'allowed' || _tab == 'denied')) _tab = 'all';
        });
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _switchMode(bool toWhitelist) async {
    if (_switchingMode) return;
    if (toWhitelist && _diag.isWhitelistMode) return;
    if (!toWhitelist && !_diag.isWhitelistMode && _diag.wifiFilterEnabled) return;

    if (!toWhitelist) {
      if (!await confirmAction(
        context,
        'Chuyển về chế độ Blacklist? Mọi thiết bị sẽ được kết nối Wi-Fi trừ các máy nằm trong danh sách chặn.',
        ok: 'Chuyển Blacklist',
      )) {
        return;
      }
      setState(() => _switchingMode = true);
      try {
        final r = await _service.switchToBlacklist();
        if (mounted) showResult(context, r);
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        await _load();
      } catch (e) {
        if (mounted) showMessage(context, errorText(e));
      } finally {
        if (mounted) setState(() => _switchingMode = false);
      }
      return;
    }

    final onlineList = _all.where((d) => d.online).toList();
    final preview = onlineList.take(8).map((d) => '• ${d.displayName}${d.isRandomizedMac ? ' (MAC ngẫu nhiên)' : ''}').join('\n');
    final more = onlineList.length > 8 ? '\n... và ${onlineList.length - 8} thiết bị khác' : '';
    final ok = await confirmAction(
      context,
      'Chuyển sang chế độ Whitelist (Chỉ cho phép danh sách)?\n\n'
      'Hệ thống sẽ tự động đưa toàn bộ ${onlineList.length} thiết bị đang online vào Whitelist trước khi bật để không làm gián đoạn mạng:\n'
      '${preview.isNotEmpty ? '$preview$more' : '(sử dụng danh sách Whitelist hiện có)'}',
      ok: 'Bật Whitelist',
    );
    if (!ok || !mounted) return;

    setState(() => _switchingMode = true);
    try {
      final res = await _service.switchToWhitelist(_all);
      if (mounted) showMessage(context, res.message);
      if (res.ok) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        await _load();
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _switchingMode = false);
    }
  }

  Future<void> _syncOnlineToWhitelist() async {
    final missing = _all.where((d) => d.online && !d.whitelisted).toList();
    if (missing.isEmpty) return;
    if (!await confirmAction(context, 'Thêm ${missing.length} thiết bị đang online vào Whitelist?', ok: 'Thêm')) return;
    setState(() => _switchingMode = true);
    try {
      final added = await _service.syncOnlineToWhitelist(_all);
      if (mounted) showMessage(context, '✓ Đã thêm $added thiết bị vào Whitelist');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _switchingMode = false);
    }
  }

  Future<void> _toggleAccess(DeviceItem device, bool allow) async {
    if (_busyMacs.contains(device.mac)) return;
    final isWl = _diag.isWhitelistMode;

    if (isWl && !allow && _diag.activeRuleCount <= 1) {
      showMessage(context, '⚠️ Không thể gỡ thiết bị cuối cùng trong Whitelist. Hãy chuyển sang Blacklist trước.');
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
      'Dọn gọn $cnt thiết bị đã offline (không thuộc Whitelist/Blacklist)?\nThiết bị sẽ tự hiện lại nếu kết nối lại Wi-Fi.',
      ok: 'Dọn gọn',
    )) {
      return;
    }
    final cleaned = await _service.cleanOfflineDevices(_all);
    if (mounted) showMessage(context, '✓ Đã dọn gọn $cleaned thiết bị offline');
    await _load();
  }

  Future<void> _restoreHidden() async {
    await _service.restoreHiddenDevices();
    if (mounted) showMessage(context, '✓ Đã khôi phục danh sách thiết bị đã ẩn');
    await _load();
  }

  Future<void> _unblockAll() async {
    final blocked = _all.where((x) => x.isBlocked).toList();
    if (!await confirmAction(context, 'Bỏ chặn tất cả ${blocked.length} thiết bị?', ok: 'Bỏ chặn')) return;
    try {
      await _service.unblockAll(blocked);
      if (mounted) showMessage(context, '✓ Đã bỏ chặn ${blocked.length} thiết bị');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    }
  }

  void _showRandomMacHelp(DeviceItem device) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Địa chỉ MAC ngẫu nhiên'),
          content: Text(
            'Thiết bị "${device.displayName}" (${device.mac}) đang bật tính năng Địa chỉ Wi-Fi riêng tư (Randomized MAC).\n\n'
            'Khi bị chặn ở chế độ Blacklist, điện thoại có thể tự xoay sang MAC mới để kết nối lại. Hãy bật chế độ Whitelist hoặc tắt "Địa chỉ Wi-Fi riêng tư" trên thiết bị đó.',
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đã hiểu'))],
        ),
      );

  String _lastUsedLabel(DeviceItem d) {
    if (d.online) {
      return d.sessionSeconds > 0 ? 'Đang dùng · phiên ${formatDuration(d.sessionSeconds)}' : 'Đang dùng';
    }
    if (d.lastSeenAt != null) {
      final base = 'Dùng cuối: ${formatLastSeen(d.lastSeenAt)}';
      return d.sessionSeconds > 0 ? '$base · ${formatDuration(d.sessionSeconds)}' : base;
    }
    if (d.sessionSeconds > 0) {
      return 'Phiên gần nhất: ${formatDuration(d.sessionSeconds)}';
    }
    return 'Dùng cuối: Chưa ghi nhận';
  }

  @override
  Widget build(BuildContext context) {
    final isWl = _diag.isWhitelistMode;
    final tabs = isWl
        ? [
            ('all', 'Tất cả', _all.length),
            ('online', 'Online', _all.where((x) => x.online).length),
            ('allowed', '✅ Được phép', _all.where((x) => x.whitelisted).length),
            ('denied', '🚫 Chưa phép', _all.where((x) => !x.whitelisted).length),
          ]
        : [
            ('all', 'Tất cả', _all.length),
            ('online', 'Online', _all.where((x) => x.online).length),
            ('blocked', '🚫 Đang chặn', _all.where((x) => x.isBlocked).length),
          ];

    final ql = _query.trim().toLowerCase();
    final list = _all.where((x) {
      return switch (_tab) {
        'online' => x.online,
        'allowed' => x.whitelisted,
        'denied' => !x.whitelisted,
        'blocked' => x.isBlocked,
        _ => true,
      };
    }).where((x) => ql.isEmpty || [x.name, x.originName, x.mac, ...x.ips].join(' ').toLowerCase().contains(ql)).toList();

    final missingOnline = isWl ? _all.where((x) => x.online && !x.whitelisted).toList() : const <DeviceItem>[];
    final cleanableCount = _all.where((x) => x.isCleanable).length;
    final warnings = [
      ..._diag.warnings,
      if (isWl && _all.any((x) => x.whitelisted && x.isRandomizedMac))
        'Một số máy trong Whitelist đang bật MAC ngẫu nhiên — nên tắt trên máy đó để tránh đổi MAC.',
    ];

    return Column(children: [
      // Thanh chuyển đổi Blacklist <-> Whitelist (Liquid Glass Segmented Control)
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        child: GlassCard(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: _ModeSegment(
                  label: '🚫 Blacklist',
                  selected: !isWl,
                  activeColor: AppColors.bad,
                  busy: _switchingMode,
                  onTap: () => _switchMode(false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ModeSegment(
                  label: '✅ Whitelist',
                  selected: isWl,
                  activeColor: AppColors.good,
                  busy: _switchingMode,
                  onTap: () => _switchMode(true),
                ),
              ),
            ]),
            const SizedBox(height: 6),
            Text(
              isWl
                  ? 'Chỉ cho phép ${_diag.activeRuleCount} thiết bị trong danh sách — chặn mọi máy lạ & MAC ngẫu nhiên.'
                  : 'Chặn theo danh sách (${_diag.activeRuleCount} thiết bị) — gạt tắt Toggle để ngắt Wi-Fi.',
              style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            ),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
        child: TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search_rounded),
            hintText: 'Tìm tên, IP, MAC...',
            isDense: true,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          for (final t in tabs)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text('${t.$2} (${t.$3})'),
                selected: _tab == t.$1,
                onSelected: (_) => setState(() => _tab = t.$1),
              ),
            ),
        ]),
      ),
      if (warnings.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.warn.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.warn.withValues(alpha: 0.35), width: 0.75),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final w in warnings)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: Text('⚠️ $w', style: const TextStyle(fontSize: 11.5, color: Color(0xFFFFD699), height: 1.35)),
                ),
            ]),
          ),
        ),
      if (cleanableCount > 0 || _hiddenCount > 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Row(children: [
            if (cleanableCount > 0)
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _cleanOffline,
                  icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                  label: Text('Dọn offline ($cleanableCount)'),
                ),
              ),
            if (cleanableCount > 0 && _hiddenCount > 0) const SizedBox(width: 8),
            if (_hiddenCount > 0)
              OutlinedButton(
                onPressed: _restoreHidden,
                child: Text('Hiện lại ($_hiddenCount)'),
              ),
          ]),
        ),
      if (isWl && missingOnline.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.tonal(
              onPressed: _switchingMode ? null : _syncOnlineToWhitelist,
              child: Text('+ Thêm ${missingOnline.length} máy đang online vào Whitelist'),
            ),
          ),
        )
      else if (!isWl && _tab == 'blocked' && list.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.tonal(onPressed: _unblockAll, child: Text('Bỏ chặn tất cả (${list.length})')),
          ),
        ),
      if (_loading || _switchingMode)
        const Padding(padding: EdgeInsets.only(top: 6), child: LinearProgressIndicator(minHeight: 2)),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _load,
          child: list.isEmpty
              ? ListView(
                  padding: const EdgeInsets.all(40),
                  children: const [Center(child: Text('Không có thiết bị', style: TextStyle(color: AppColors.textSecondary)))],
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final d = list[i];
                    final allowed = d.isAllowedInMode(isWl);
                    final busy = _busyMacs.contains(d.mac);
                    final conn = d.wifiBand != null ? '${d.wifiBand} · ${d.signal ?? 0}%' : (d.isLan ? 'LAN' : '');
                    final meta = [if (d.ips.isNotEmpty) d.ips.join(', '), d.mac, if (conn.isNotEmpty) conn].join(' · ');
                    final statusColor = !allowed ? AppColors.bad : (d.online ? AppColors.good : AppColors.textSecondary);
                    final stateTag = isWl
                        ? (d.whitelisted ? ('Trong Whitelist', AppColors.good) : ('Chưa cho phép', AppColors.bad))
                        : (d.wifiBlocked
                            ? ('Đang chặn Wi-Fi', AppColors.bad)
                            : d.wanBlocked
                                ? ('Chặn WAN cũ', AppColors.warn)
                                : null);

                    return GlassCard(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      onLongPress: () => _rename(d),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: statusColor.withValues(alpha: 0.16)),
                            child: Icon(!allowed ? Icons.block_rounded : Icons.devices_rounded, size: 20, color: statusColor),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(d.displayName, style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 2),
                              Text(meta, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.35)),
                              const SizedBox(height: 3),
                              Row(children: [
                                Icon(Icons.schedule_rounded, size: 13, color: d.online ? AppColors.good : AppColors.textSecondary),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    _lastUsedLabel(d),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: d.online ? AppColors.good : AppColors.textSecondary,
                                      fontWeight: d.online ? FontWeight.w600 : FontWeight.w400,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ]),
                            ]),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 54,
                            height: 32,
                            child: Center(
                              child: busy
                                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                  : CupertinoSwitch(
                                      value: allowed,
                                      activeTrackColor: AppColors.good,
                                      inactiveTrackColor: AppColors.bad.withValues(alpha: 0.38),
                                      onChanged: (v) => _toggleAccess(d, v),
                                    ),
                            ),
                          ),
                        ]),
                        if (stateTag != null || d.isRandomizedMac || (!allowed && d.online))
                          Padding(
                            padding: const EdgeInsets.only(top: 8, left: 52),
                            child: Wrap(spacing: 6, runSpacing: 6, children: [
                              if (stateTag != null) _PillTag(label: stateTag.$1, color: stateTag.$2),
                              if (!allowed && d.online) const _PillTag(label: 'Vẫn online', color: AppColors.bad),
                              if (d.isRandomizedMac)
                                GestureDetector(
                                  onTap: () => _showRandomMacHelp(d),
                                  child: const _PillTag(label: 'MAC ngẫu nhiên ⓘ', color: AppColors.warn),
                                ),
                            ]),
                          ),
                      ]),
                    );
                  },
                ),
        ),
      ),
    ]);
  }
}

class _ModeSegment extends StatelessWidget {
  const _ModeSegment({
    required this.label,
    required this.selected,
    required this.activeColor,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color activeColor;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: busy ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutBack,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? activeColor.withValues(alpha: 0.22) : Colors.black.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? activeColor.withValues(alpha: 0.55) : AppColors.rim,
              width: 0.75,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected ? activeColor : AppColors.textSecondary,
            ),
          ),
        ),
      );
}

class _PillTag extends StatelessWidget {
  const _PillTag({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.35), width: 0.5),
        ),
        child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
      );
}
