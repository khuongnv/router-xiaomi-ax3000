import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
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
  List<Map<String, dynamic>> _all = [];
  String _tab = 'all';
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await Future.wait([
        widget.api.call('misystem/devicelist'),
        widget.api.call('xqnetwork/wifi_macfilter_info'),
        widget.api.call('xqnetwork/wifi_connect_devices'),
      ]);
      final sig = {
        for (final x in (r[2]['list'] as List? ?? const []))
          if (x is Map) '${x['mac']}': Map<String, dynamic>.from(x),
      };
      final list = <Map<String, dynamic>>[
        for (final x in (r[0]['list'] as List? ?? const []))
          if (x is Map) Map<String, dynamic>.from(x),
      ];
      for (final x in (r[1]['flist'] as List? ?? const [])) {
        if (x is Map && !list.any((a) => a['mac'] == x['mac'])) {
          list.add({
            'mac': x['mac'],
            'name': x['name'] ?? x['origin_name'],
            'online': 0,
            'authority': x['authority'] ?? const <String, dynamic>{},
            'ip': const <dynamic>[],
          });
        }
      }
      for (final x in list) {
        x['sig'] = sig['${x['mac']}'];
        final auth = x['authority'];
        x['blocked'] = auth is Map && auth['wan'] == 0;
      }
      if (mounted) setState(() => _all = list);
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleBlock(Map<String, dynamic> x, bool doBlock) async {
    final name = '${x['name'] ?? x['oname'] ?? x['mac']}';
    if (!await confirmAction(
      context,
      '${doBlock ? 'Chặn Internet' : 'Bỏ chặn'} $name?',
      destructive: doBlock,
      ok: doBlock ? 'Chặn' : 'Bỏ chặn',
    )) {
      return;
    }
    try {
      final r = await widget.api.call(
        'xqsystem/set_mac_filter',
        params: {'mac': '${x['mac']}', 'wan': doBlock ? '0' : '1'},
        post: true,
      );
      if (mounted) showResult(context, r);
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    }
  }

  Future<void> _rename(Map<String, dynamic> x) async {
    final ctrl = TextEditingController(text: '${x['name'] ?? ''}');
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
      final r = await widget.api.call('xqnetwork/edit_device', params: {'mac': '${x['mac']}', 'name': name}, post: true);
      if (mounted) showResult(context, r);
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    }
  }

  Future<void> _unblockAll() async {
    final blocked = _all.where((x) => x['blocked'] == true).toList();
    if (!await confirmAction(context, 'Bỏ chặn tất cả ${blocked.length} thiết bị?', ok: 'Bỏ chặn')) return;
    try {
      for (final x in blocked) {
        await widget.api.call('xqsystem/set_mac_filter', params: {'mac': '${x['mac']}', 'wan': '1'}, post: true);
      }
      if (mounted) showMessage(context, '✓ Đã bỏ chặn ${blocked.length} thiết bị');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cnt = {
      'all': _all.length,
      'online': _all.where((x) => x['online'] == 1).length,
      'blocked': _all.where((x) => x['blocked'] == true).length,
    };
    final ql = _query.trim().toLowerCase();
    final list = _all
        .where((x) => _tab == 'all' || (_tab == 'online' ? x['online'] == 1 : x['blocked'] == true))
        .where((x) =>
            ql.isEmpty ||
            [x['name'], x['oname'], x['mac'], ...((x['ip'] as List?) ?? const []).map((i) => i is Map ? i['ip'] : '')]
                .join(' ')
                .toLowerCase()
                .contains(ql))
        .toList();

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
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
          for (final e in const {'all': 'Tất cả', 'online': 'Online', 'blocked': '🚫 Đang chặn'}.entries)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text('${e.value} (${cnt[e.key]})'),
                selected: _tab == e.key,
                onSelected: (_) => setState(() => _tab = e.key),
              ),
            ),
        ]),
      ),
      if (_tab == 'blocked' && list.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.tonal(onPressed: _unblockAll, child: Text('Bỏ chặn tất cả (${list.length})')),
          ),
        ),
      if (_loading) const Padding(padding: EdgeInsets.only(top: 6), child: LinearProgressIndicator(minHeight: 2)),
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
                    final x = list[i];
                    final blocked = x['blocked'] == true;
                    final online = x['online'] == 1;
                    final s = x['sig'] as Map?;
                    final ips = ((x['ip'] as List?) ?? const []).map((e) => e is Map ? '${e['ip']}' : '').where((e) => e.isNotEmpty).join(', ');
                    final conn = s != null
                        ? '${s['wifiIndex'] == 1 ? '2.4G' : '5G'} · ${s['signal']}%'
                        : (x['type'] == 0 ? 'LAN' : '');
                    final meta = [if (ips.isNotEmpty) ips, '${x['mac']}', if (conn.isNotEmpty) conn].join(' · ');
                    return GlassCard(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      onLongPress: () => _rename(x),
                      child: Row(children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: (blocked ? AppColors.bad : (online ? AppColors.good : AppColors.textSecondary))
                                .withValues(alpha: 0.16),
                          ),
                          child: Icon(
                            blocked ? Icons.block_rounded : Icons.devices_rounded,
                            size: 20,
                            color: blocked ? AppColors.bad : (online ? AppColors.good : AppColors.textSecondary),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${x['name'] ?? x['oname'] ?? x['mac']}',
                                style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                            const SizedBox(height: 2),
                            Text(meta, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.35)),
                          ]),
                        ),
                        const SizedBox(width: 8),
                        blocked
                            ? FilledButton(onPressed: () => _toggleBlock(x, false), child: const Text('Bỏ chặn'))
                            : OutlinedButton(
                                style: OutlinedButton.styleFrom(foregroundColor: AppColors.bad),
                                onPressed: () => _toggleBlock(x, true),
                                child: const Text('Chặn'),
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
