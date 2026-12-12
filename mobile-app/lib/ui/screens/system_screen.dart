import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/router/device_block_service.dart';
import '../../data/router/router_api.dart';
import '../../data/update/update_service.dart';
import '../widgets/feedback.dart';
import '../widgets/glass_card.dart';
import '../widgets/stat_card.dart';

class SystemScreen extends StatefulWidget {
  const SystemScreen({
    super.key,
    required this.api,
    required this.onLogout,
    this.initialRelease,
    this.onReleaseChanged,
  });

  final RouterApi api;
  final VoidCallback onLogout;
  final AppRelease? initialRelease;
  final ValueChanged<AppRelease?>? onReleaseChanged;

  @override
  State<SystemScreen> createState() => _SystemScreenState();
}

class _SystemScreenState extends State<SystemScreen> {
  final _updater = const UpdateService();
  late final _blockService = DeviceBlockService(widget.api);
  final _routerName = TextEditingController();
  Map<String, dynamic> _sys = {}, _rom = {}, _wan = {}, _ppp = {}, _lan = {}, _dhcp = {};
  List<DeviceItem> _devices = const [];
  RouterBlockDiagnostics _filterDiag = const RouterBlockDiagnostics(
    isApMode: false,
    ipv6Enabled: false,
    wifiFilterEnabled: false,
    wifiFilterMode: 0,
    activeRuleCount: 0,
  );
  bool _switchingMode = false;
  String _appVersion = '...';
  AppRelease? _latestRelease;
  bool _checkingUpdate = false;
  bool _downloading = false;
  DownloadProgress? _downloadProgress;
  DownloadCancelToken? _cancelToken;
  String? _downloadedApkPath;

  @override
  void initState() {
    super.initState();
    _latestRelease = widget.initialRelease;
    _load();
    _loadAppVersion();
    if (_latestRelease == null) {
      unawaited(_checkAppUpdate(silent: true));
    }
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    _routerName.dispose();
    super.dispose();
  }

  Future<void> _loadAppVersion() async {
    final v = await _updater.currentVersion();
    if (mounted) setState(() => _appVersion = v);
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        widget.api.call('misystem/newstatus'),
        widget.api.call('xqsystem/check_rom_update'),
        widget.api.call('xqnetwork/wan_info'),
        widget.api.call('xqnetwork/pppoe_status'),
        widget.api.call('xqnetwork/lan_info'),
        widget.api.call('xqnetwork/lan_dhcp'),
        widget.api.call('misystem/router_name'),
      ]);
      DevicesSnapshot? filterSnap;
      try {
        filterSnap = await _blockService.loadSnapshot();
      } catch (_) {
        // Không làm hỏng phần thông tin hệ thống nếu API MAC filter tạm lỗi.
      }
      if (mounted) {
        setState(() {
          _sys = results[0];
          _rom = results[1];
          _wan = results[2];
          _ppp = results[3];
          _lan = results[4];
          _dhcp = results[5];
          _routerName.text = '${results[6]['name'] ?? ''}';
          if (filterSnap != null) {
            _devices = filterSnap.devices;
            _filterDiag = filterSnap.diagnostics;
          }
        });
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    }
  }

  Future<void> _switchFilterMode(bool toWhitelist) async {
    if (_switchingMode) return;
    if (toWhitelist && _filterDiag.isWhitelistMode) return;
    if (!toWhitelist && !_filterDiag.isWhitelistMode && _filterDiag.wifiFilterEnabled) return;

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
        final r = await _blockService.switchToBlacklist();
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

    // Luôn nạp snapshot mới nhất trước khi chuyển sang Whitelist để danh sách máy online chính xác tuyệt đối.
    setState(() => _switchingMode = true);
    List<DeviceItem> latestDevices = _devices;
    try {
      final snap = await _blockService.loadSnapshot();
      latestDevices = snap.devices;
      if (mounted) {
        setState(() {
          _devices = snap.devices;
          _filterDiag = snap.diagnostics;
        });
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() => _switchingMode = false);

    final onlineList = latestDevices.where((d) => d.online).toList();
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
      final res = await _blockService.switchToWhitelist(latestDevices);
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
    final missing = _devices.where((d) => d.online && !d.whitelisted).toList();
    if (missing.isEmpty) return;
    if (!await confirmAction(context, 'Thêm ${missing.length} thiết bị đang online vào Whitelist?', ok: 'Thêm')) return;
    setState(() => _switchingMode = true);
    try {
      final added = await _blockService.syncOnlineToWhitelist(_devices);
      if (mounted) showMessage(context, '✓ Đã thêm $added thiết bị vào Whitelist');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _switchingMode = false);
    }
  }

  Future<void> _saveRouterName() async {
    final name = _routerName.text.trim();
    if (name.isEmpty) return;
    try {
      final r = await widget.api.call('misystem/set_router_name', params: {'name': name, 'locale': 'Gia đình'}, post: true);
      if (mounted) showResult(context, r);
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    }
  }

  Future<void> _reboot() async {
    if (!await confirmAction(context, 'Khởi động lại router? Mạng sẽ mất khoảng 1-2 phút.', destructive: true, ok: 'Khởi động lại')) {
      return;
    }
    try {
      final r = await widget.api.call('xqsystem/reboot', params: const {'client': 'web'});
      if (mounted) showResult(context, r);
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    }
  }

  Future<void> _checkAppUpdate({bool silent = false}) async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final rel = await _updater.checkForUpdate();
      if (!mounted) return;
      setState(() {
        if (rel?.version != _latestRelease?.version) {
          _downloadedApkPath = null;
        }
        _latestRelease = rel;
      });
      widget.onReleaseChanged?.call(rel);
      if (!silent && rel == null) {
        showMessage(context, '✓ Ứng dụng đang ở phiên bản mới nhất ($_appVersion)');
      }
    } catch (e) {
      if (!silent && mounted) {
        showMessage(context, 'Không kiểm tra được bản cập nhật: ${errorText(e)}');
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _startDownloadAndInstall() async {
    final rel = _latestRelease;
    if (rel == null || _downloading) return;

    // Trên iOS hoặc release không có APK -> mở trang GitHub Release
    if (!UpdateService.supportsInAppInstall || rel.apkUrl == null) {
      await _openUrl(rel.apkUrl ?? rel.pageUrl);
      return;
    }

    // Nếu đã tải sẵn bản này (VD vừa bật quyền xong quay lại), mở cài đặt ngay!
    if (_downloadedApkPath != null) {
      await _triggerInstall(_downloadedApkPath!);
      return;
    }

    final token = DownloadCancelToken();
    setState(() {
      _downloading = true;
      _cancelToken = token;
      _downloadProgress = DownloadProgress(0, rel.apkSizeBytes ?? 0);
    });

    try {
      final apkPath = await _updater.downloadApk(
        rel,
        cancelToken: token,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _downloadedApkPath = apkPath;
        _downloading = false;
        _cancelToken = null;
      });
      await _triggerInstall(apkPath);
    } on DownloadCancelledException {
      if (mounted) showMessage(context, 'Đã huỷ tải bản cập nhật');
    } catch (e) {
      if (mounted) showMessage(context, 'Tải cập nhật thất bại: ${errorText(e)}');
    } finally {
      if (mounted) {
        setState(() {
          _downloading = false;
          _cancelToken = null;
        });
      }
    }
  }

  Future<void> _triggerInstall(String apkPath) async {
    try {
      final canInstall = await _updater.canInstallPackages();
      if (!mounted) return;
      if (!canInstall) {
        final openSettings = await confirmAction(
          context,
          'Android yêu cầu cấp quyền "Cài đặt ứng dụng không rõ nguồn gốc" cho Mi Router AX3000.\n\n'
          'Bấm "Mở Cài đặt", bật cho phép rồi quay lại bấm "Cài đặt ngay" (tệp APK đã tải sẵn, không phải tải lại).',
          ok: 'Mở Cài đặt',
        );
        if (openSettings) {
          await _updater.openInstallPermissionSettings();
        }
        return;
      }
      await _updater.installApk(apkPath);
    } catch (e) {
      if (mounted) showMessage(context, 'Không mở được trình cài đặt: ${errorText(e)}');
    }
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final hw = (_sys['hardware'] ?? const <String, dynamic>{}) as Map;
    final wi = (_wan['info'] ?? const <String, dynamic>{}) as Map;
    final li = (_lan['info'] ?? const <String, dynamic>{}) as Map;
    final di = (_dhcp['info'] ?? const <String, dynamic>{}) as Map;
    final lanIpv4 = (li['ipv4'] as List? ?? const []);
    final newVer = RegExp(r'_([\d.]+)\.bin').firstMatch('${_rom['downloadUrl'] ?? ''}')?.group(1);

    final rel = _latestRelease;
    final prog = _downloadProgress;
    final isWl = _filterDiag.isWhitelistMode;
    final missingOnline = isWl ? _devices.where((d) => d.online && !d.whitelisted).toList() : const <DeviceItem>[];
    final filterWarnings = [
      ..._filterDiag.warnings,
      if (isWl && _devices.any((d) => d.whitelisted && d.isRandomizedMac))
        'Một số máy trong Whitelist đang bật MAC ngẫu nhiên — nên tắt trên máy đó để tránh đổi MAC.',
    ];

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [
        StatCard(title: 'Model', value: '${hw['platform'] ?? '-'}', sub: 'SN ${hw['sn'] ?? ''}\nMAC ${hw['mac'] ?? ''}'),
        const SizedBox(height: 10),
        StatCard(
          title: 'Firmware Router',
          value: '${hw['version'] ?? '-'}',
          sub: _rom['needUpdate'] == 1 ? 'Có bản mới: ${newVer ?? '?'}' : 'Đang ở bản mới nhất',
        ),
        const SizedBox(height: 10),
        StatCard(
          title: 'WAN',
          value: '${(_ppp['ip'] as Map?)?['address'] ?? '-'}',
          sub: '${(wi['details'] as Map?)?['wanType'] ?? ''} · GW ${wi['gateWay'] ?? _ppp['gw'] ?? ''}\n'
              'DNS ${((_ppp['dns'] as List?) ?? const []).join(', ')}',
        ),
        const SizedBox(height: 10),
        StatCard(
          title: 'LAN',
          value: '${lanIpv4.isNotEmpty && lanIpv4.first is Map ? lanIpv4.first['ip'] : '-'}',
          sub: 'Uptime ${formatDuration(li['uptime'] ?? 0)}',
        ),
        const SizedBox(height: 10),
        StatCard(
          title: 'DHCP',
          value: di['ignore'] == '0' ? 'Đang bật' : 'Đang tắt',
          sub: 'Từ .${di['start'] ?? '-'}, ${di['limit'] ?? '-'} địa chỉ, lease ${di['leasetime'] ?? '-'}',
        ),
        const SectionTitle('Kiểm soát truy cập Wi-Fi'),
        GlassCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(
                child: Text('Chế độ lọc MAC', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (isWl ? AppColors.good : AppColors.bad).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: (isWl ? AppColors.good : AppColors.bad).withValues(alpha: 0.35), width: 0.6),
                ),
                child: Text(
                  isWl ? '${_filterDiag.activeRuleCount} cho phép' : '${_filterDiag.activeRuleCount} đang chặn',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: isWl ? AppColors.good : AppColors.bad),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: const Color(0xFF0E0E10),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppColors.rim, width: 0.75),
              ),
              child: Row(children: [
                Expanded(
                  child: _FilterModePill(
                    icon: Icons.block_rounded,
                    label: 'Blacklist',
                    selected: !isWl,
                    activeColor: AppColors.bad,
                    busy: _switchingMode,
                    onTap: () => _switchFilterMode(false),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _FilterModePill(
                    icon: Icons.verified_user_rounded,
                    label: 'Whitelist',
                    selected: isWl,
                    activeColor: AppColors.good,
                    busy: _switchingMode,
                    onTap: () => _switchFilterMode(true),
                  ),
                ),
              ]),
            ),
            if (_switchingMode) ...[
              const SizedBox(height: 10),
              const ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(99)),
                child: LinearProgressIndicator(minHeight: 2.5),
              ),
            ],
            const SizedBox(height: 9),
            Text(
              isWl
                  ? 'Chỉ cho phép thiết bị nằm trong Whitelist kết nối Wi-Fi — tự động chặn mọi máy lạ và MAC ngẫu nhiên mới.'
                  : 'Mọi thiết bị được kết nối Wi-Fi trừ các máy đã gạt chặn trong tab Thiết bị.',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
            ),
            if (isWl && missingOnline.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: _switchingMode ? null : _syncOnlineToWhitelist,
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 17),
                  label: Text('Thêm ${missingOnline.length} máy đang online vào Whitelist'),
                ),
              ),
            ],
            if (filterWarnings.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.warn.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.warn.withValues(alpha: 0.30), width: 0.75),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final w in filterWarnings)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1.5),
                      child: Text('• $w', style: const TextStyle(fontSize: 11.5, color: Color(0xFFFFD699), height: 1.35)),
                    ),
                ]),
              ),
            ],
          ]),
        ),
        const SectionTitle('Tên router'),
        GlassCard(
          child: Row(children: [
            Expanded(child: TextField(controller: _routerName, decoration: const InputDecoration(labelText: 'Tên hiển thị', isDense: true))),
            const SizedBox(width: 10),
            FilledButton(onPressed: _saveRouterName, child: const Text('Lưu')),
          ]),
        ),
        const SectionTitle('Ứng dụng & Cập nhật'),
        GlassCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Mi Router AX3000', style: TextStyle(fontWeight: FontWeight.w700)),
                  Text('Phiên bản $_appVersion · Zero Ads', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ]),
              ),
              FilledButton.tonal(
                onPressed: (_checkingUpdate || _downloading) ? null : () => _checkAppUpdate(),
                child: _checkingUpdate
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Kiểm tra'),
              ),
            ]),
            if (rel != null) ...[
              const SizedBox(height: 12),
              Row(children: [
                Text('Có bản mới v${rel.version}', style: const TextStyle(color: AppColors.good, fontWeight: FontWeight.w700)),
                if (rel.apkSizeBytes != null && rel.apkSizeBytes! > 0) ...[
                  const SizedBox(width: 8),
                  Text('· ${formatBytes(rel.apkSizeBytes)}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ],
              ]),
              if (rel.notes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    rel.notes,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
                  ),
                ),
              const SizedBox(height: 12),
              if (_downloading && prog != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(value: prog.fraction, minHeight: 7),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: Text(
                      prog.percent != null
                          ? 'Đang tải ${prog.percent}% · ${formatBytes(prog.received)} / ${formatBytes(prog.total)}'
                          : 'Đang tải ${formatBytes(prog.received)}...',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _cancelToken?.cancel(),
                    child: const Text('Huỷ', style: TextStyle(color: AppColors.bad)),
                  ),
                ]),
              ] else
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _startDownloadAndInstall,
                      icon: Icon(_downloadedApkPath != null ? Icons.install_mobile_rounded : Icons.system_update_rounded),
                      label: Text(
                        _downloadedApkPath != null
                            ? 'Cài đặt ngay'
                            : (UpdateService.supportsInAppInstall && rel.apkUrl != null
                                ? 'Tải & Cài đặt ngay'
                                : 'Mở GitHub Release'),
                      ),
                    ),
                  ),
                  if (UpdateService.supportsInAppInstall && rel.apkUrl != null) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Xem trên GitHub',
                      onPressed: () => _openUrl(rel.pageUrl),
                      icon: const Icon(Icons.open_in_new_rounded, size: 20),
                    ),
                  ],
                ]),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 50,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.bad),
            onPressed: _reboot,
            icon: const Icon(Icons.restart_alt_rounded),
            label: const Text('Khởi động lại router'),
          ),
        ),
        kDockSpacer,
      ]),
    );
  }
}

class _FilterModePill extends StatelessWidget {
  const _FilterModePill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.activeColor,
    required this.busy,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color activeColor;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: busy ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutBack,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? activeColor.withValues(alpha: 0.20) : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? activeColor.withValues(alpha: 0.50) : Colors.transparent,
              width: 0.75,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: selected ? activeColor : AppColors.textSecondary),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? activeColor : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
}
