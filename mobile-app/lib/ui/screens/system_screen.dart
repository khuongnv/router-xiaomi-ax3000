import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/router/router_api.dart';
import '../../data/update/update_service.dart';
import '../widgets/feedback.dart';
import '../widgets/glass_card.dart';
import '../widgets/stat_card.dart';

class SystemScreen extends StatefulWidget {
  const SystemScreen({super.key, required this.api, required this.onLogout});
  final RouterApi api;
  final VoidCallback onLogout;

  @override
  State<SystemScreen> createState() => _SystemScreenState();
}

class _SystemScreenState extends State<SystemScreen> {
  final _updater = const UpdateService();
  final _routerName = TextEditingController();
  Map<String, dynamic> _sys = {}, _rom = {}, _wan = {}, _ppp = {}, _lan = {}, _dhcp = {};
  String _appVersion = '...';
  AppRelease? _latestRelease;
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _load();
    _loadAppVersion();
  }

  @override
  void dispose() {
    _routerName.dispose();
    super.dispose();
  }

  Future<void> _loadAppVersion() async {
    final v = await _updater.currentVersion();
    if (mounted) setState(() => _appVersion = v);
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([
        widget.api.call('misystem/newstatus'),
        widget.api.call('xqsystem/check_rom_update'),
        widget.api.call('xqnetwork/wan_info'),
        widget.api.call('xqnetwork/pppoe_status'),
        widget.api.call('xqnetwork/lan_info'),
        widget.api.call('xqnetwork/lan_dhcp'),
        widget.api.call('misystem/router_name'),
      ]);
      if (mounted) {
        setState(() {
          _sys = r[0];
          _rom = r[1];
          _wan = r[2];
          _ppp = r[3];
          _lan = r[4];
          _dhcp = r[5];
          _routerName.text = '${r[6]['name'] ?? ''}';
        });
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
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

  Future<void> _checkAppUpdate() async {
    setState(() => _checkingUpdate = true);
    try {
      final rel = await _updater.checkForUpdate();
      if (!mounted) return;
      setState(() => _latestRelease = rel);
      if (rel == null) {
        showMessage(context, '✓ Ứng dụng đang ở phiên bản mới nhất ($_appVersion)');
      }
    } catch (e) {
      if (mounted) showMessage(context, 'Không kiểm tra được bản cập nhật: ${errorText(e)}');
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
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
                onPressed: _checkingUpdate ? null : _checkAppUpdate,
                child: _checkingUpdate
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Kiểm tra'),
              ),
            ]),
            if (_latestRelease != null) ...[
              const SizedBox(height: 12),
              Text('Có bản mới v${_latestRelease!.version}', style: const TextStyle(color: AppColors.good, fontWeight: FontWeight.w600)),
              if (_latestRelease!.notes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_latestRelease!.notes, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () => _openUrl(_latestRelease!.apkUrl ?? _latestRelease!.pageUrl),
                icon: const Icon(Icons.download_rounded),
                label: Text(_latestRelease!.apkUrl != null ? 'Tải bản cài đặt APK' : 'Mở GitHub Release'),
              ),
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
