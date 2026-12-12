import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/router/device_block_service.dart';
import '../../data/router/router_api.dart';
import '../../data/storage/device_activity_store.dart';
import '../../data/update/update_service.dart';
import '../widgets/feedback.dart';
import '../widgets/glass_card.dart';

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
  static const _activityStore = DeviceActivityStore();
  final _updater = const UpdateService();
  late final _blockService = DeviceBlockService(widget.api);
  final _routerName = TextEditingController();
  Map<String, dynamic> _sys = {}, _rom = {}, _wan = {}, _ppp = {}, _lan = {}, _dhcp = {};
  List<DeviceItem> _devices = const [];
  // Mặc định khởi tạo hướng Whitelist + nạp cache để tránh nháy sai trạng thái lúc đang tải.
  RouterBlockDiagnostics _filterDiag = const RouterBlockDiagnostics(
    isApMode: false,
    ipv6Enabled: false,
    wifiFilterEnabled: true,
    wifiFilterMode: 1,
    activeRuleCount: 0,
  );
  bool _hasLoadedFilter = false;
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
    unawaited(_hydrateCachedMode());
    _load();
    _loadAppVersion();
    if (_latestRelease == null) {
      unawaited(_checkAppUpdate(silent: true));
    }
  }

  Future<void> _hydrateCachedMode() async {
    final isWl = await _activityStore.loadLastWhitelistMode(defaultValue: true);
    if (!mounted || _hasLoadedFilter) return;
    setState(() {
      _filterDiag = RouterBlockDiagnostics(
        isApMode: _filterDiag.isApMode,
        ipv6Enabled: _filterDiag.ipv6Enabled,
        wifiFilterEnabled: true,
        wifiFilterMode: isWl ? 1 : 0,
        activeRuleCount: _filterDiag.activeRuleCount,
      );
    });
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
      if (filterSnap != null) {
        unawaited(_activityStore.saveLastWhitelistMode(filterSnap.diagnostics.isWhitelistMode));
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
            _hasLoadedFilter = true;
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
        unawaited(_activityStore.saveLastWhitelistMode(false));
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
          _hasLoadedFilter = true;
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
        unawaited(_activityStore.saveLastWhitelistMode(true));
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

    if (!UpdateService.supportsInAppInstall || rel.apkUrl == null) {
      await _openUrl(rel.apkUrl ?? rel.pageUrl);
      return;
    }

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
    final lanIp = lanIpv4.isNotEmpty && lanIpv4.first is Map ? '${lanIpv4.first['ip'] ?? '-'}' : '-';
    final wanIp = '${(_ppp['ip'] as Map?)?['address'] ?? '-'}';
    final wanSub = [
      if ('${(wi['details'] as Map?)?['wanType'] ?? ''}'.isNotEmpty) '${(wi['details'] as Map?)?['wanType']}',
      if ('${wi['gateWay'] ?? _ppp['gw'] ?? ''}'.isNotEmpty) 'GW ${wi['gateWay'] ?? _ppp['gw']}',
      if (((_ppp['dns'] as List?) ?? const []).isNotEmpty) 'DNS ${((_ppp['dns'] as List?) ?? const []).join(', ')}',
    ].join(' · ');
    final dhcpOn = di['ignore'] == '0';
    final needRomUpdate = _rom['needUpdate'] == 1;
    final newVer = RegExp(r'_([\d.]+)\.bin').firstMatch('${_rom['downloadUrl'] ?? ''}')?.group(1);

    final rel = _latestRelease;
    final prog = _downloadProgress;
    final isWl = _filterDiag.isWhitelistMode;
    final ruleCountLabel = _hasLoadedFilter ? '${_filterDiag.activeRuleCount}' : '...';
    final missingOnline = isWl ? _devices.where((d) => d.online && !d.whitelisted).toList() : const <DeviceItem>[];
    final filterWarnings = [
      if (_hasLoadedFilter) ..._filterDiag.warnings,
      if (_hasLoadedFilter && isWl && _devices.any((d) => d.whitelisted && d.isRandomizedMac))
        'Một số máy trong Whitelist đang bật MAC ngẫu nhiên — nên tắt trên máy đó để tránh đổi MAC.',
    ];

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [
        // 1. Hero Router Card (gom Model + Firmware + SN/MAC/Uptime)
        GlassCard(
          padding: const EdgeInsets.all(15),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.accent.withValues(alpha: 0.16),
                ),
                child: const Icon(Icons.router_rounded, size: 22, color: AppColors.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    '${hw['platform'] ?? 'Mi Router AX3000'}',
                    style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Uptime ${formatDuration(li['uptime'] ?? 0)}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: (needRomUpdate ? AppColors.warn : AppColors.good).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: (needRomUpdate ? AppColors.warn : AppColors.good).withValues(alpha: 0.35),
                    width: 0.65,
                  ),
                ),
                child: Text(
                  needRomUpdate ? 'Mới: ${newVer ?? '?'}' : 'fw ${hw['version'] ?? '-'}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: needRomUpdate ? AppColors.warn : AppColors.good,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.30),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: AppColors.rim, width: 0.6),
              ),
              child: Column(children: [
                _KvRow(label: 'Serial', value: '${hw['sn'] ?? '-'}'),
                const SizedBox(height: 4),
                _KvRow(label: 'MAC', value: '${hw['mac'] ?? '-'}'),
              ]),
            ),
          ]),
        ),

        // 2. Grouped Network Card (gom WAN + LAN + DHCP vào 1 GlassCard gọn gàng)
        const SectionTitle('Thông số mạng'),
        GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
          child: Column(children: [
            _NetRow(
              icon: Icons.public_rounded,
              iconColor: AppColors.blue,
              title: 'WAN',
              value: wanIp,
              sub: wanSub.isNotEmpty ? wanSub : 'Chưa có thông tin WAN',
            ),
            const Divider(height: 18, thickness: 0.5, color: AppColors.rim),
            _NetRow(
              icon: Icons.lan_rounded,
              iconColor: AppColors.good,
              title: 'LAN',
              value: lanIp,
              sub: 'Cổng nội bộ · Uptime ${formatDuration(li['uptime'] ?? 0)}',
            ),
            const Divider(height: 18, thickness: 0.5, color: AppColors.rim),
            _NetRow(
              icon: Icons.hub_rounded,
              iconColor: dhcpOn ? AppColors.accent : AppColors.textSecondary,
              title: 'DHCP',
              value: dhcpOn ? 'Đang bật' : 'Đang tắt',
              valueColor: dhcpOn ? AppColors.good : AppColors.textSecondary,
              sub: 'Từ .${di['start'] ?? '-'}, ${di['limit'] ?? '-'} địa chỉ · lease ${di['leasetime'] ?? '-'}',
            ),
          ]),
        ),

        // 3. Kiểm soát truy cập Wi-Fi (Blacklist <-> Whitelist)
        const SectionTitle('Kiểm soát truy cập Wi-Fi'),
        GlassCard(
          padding: const EdgeInsets.all(15),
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
                  isWl ? '$ruleCountLabel cho phép' : '$ruleCountLabel đang chặn',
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

        // 4. Tên router
        const SectionTitle('Tên router'),
        GlassCard(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Expanded(
              child: SizedBox(
                height: 42,
                child: TextField(
                  controller: _routerName,
                  style: const TextStyle(fontSize: 13.5),
                  decoration: InputDecoration(
                    labelText: 'Tên hiển thị',
                    labelStyle: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.rim, width: 0.75),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.rim, width: 0.75),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(height: 42, child: FilledButton(onPressed: _saveRouterName, child: const Text('Lưu'))),
          ]),
        ),

        // 5. Ứng dụng & Cập nhật (In-App OTA + App Icon)
        const SectionTitle('Ứng dụng & Cập nhật'),
        GlassCard(
          padding: const EdgeInsets.all(15),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Image.asset(
                  'assets/images/app_icon.png',
                  width: 38,
                  height: 38,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    width: 38,
                    height: 38,
                    color: AppColors.accent.withValues(alpha: 0.18),
                    child: const Icon(Icons.router_rounded, color: AppColors.accent),
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Mi Router AX3000', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                  Text('v$_appVersion · Zero Ads', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ]),
              ),
              FilledButton.tonal(
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: (_checkingUpdate || _downloading) ? null : () => _checkAppUpdate(),
                child: _checkingUpdate
                    ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Kiểm tra', style: TextStyle(fontSize: 12.5)),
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

        // 6. Nút Khởi động lại phong cách Liquid Glass Destructive
        const SizedBox(height: 14),
        InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _reboot,
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              color: AppColors.bad.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.bad.withValues(alpha: 0.42), width: 0.75),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.restart_alt_rounded, size: 19, color: AppColors.bad),
                SizedBox(width: 8),
                Text('Khởi động lại router', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.bad)),
              ],
            ),
          ),
        ),
        kDockSpacer,
      ]),
    );
  }
}

class _KvRow extends StatelessWidget {
  const _KvRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(children: [
        SizedBox(width: 58, child: Text(label, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary))),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ),
      ]);
}

class _NetRow extends StatelessWidget {
  const _NetRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.value,
    required this.sub,
    this.valueColor,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String value;
  final String sub;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(shape: BoxShape.circle, color: iconColor.withValues(alpha: 0.14)),
          child: Icon(icon, size: 16, color: iconColor),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
              const Spacer(),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: valueColor ?? AppColors.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ]),
            const SizedBox(height: 2.5),
            Text(
              sub,
              style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.35),
            ),
          ]),
        ),
      ]);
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
