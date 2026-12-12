import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/router/router_api.dart';
import '../../data/storage/device_activity_store.dart';
import '../widgets/feedback.dart';
import '../widgets/glass_card.dart';
import '../widgets/stat_card.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.api});
  final RouterApi api;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Map<String, dynamic> _status = {}, _wan = {}, _sys = {};
  String? _error;
  Timer? _timer;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return; // tránh chồng request khi mạng chậm
    _loading = true;
    try {
      final r = await Future.wait([
        widget.api.call('misystem/status'),
        widget.api.call('xqnetwork/wan_statistics'),
        widget.api.call('misystem/newstatus'),
      ]);
      if (mounted) {
        setState(() {
          _status = r[0];
          _wan = r[1];
          _sys = r[2];
          _error = null;
        });
        final onlineMacs = [
          for (final d in (r[0]['dev'] as List? ?? const []))
            if (d is Map && d['mac'] != null) '${d['mac']}',
        ];
        if (onlineMacs.isNotEmpty) {
          unawaited(const DeviceActivityStore().recordOnline(onlineMacs));
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ws = (_wan['statistics'] ?? {}) as Map;
    final hw = (_sys['hardware'] ?? {}) as Map;
    final devs = List<Map>.from(_status['dev'] ?? const [])
      ..sort((a, b) => asInt(b['downspeed']).compareTo(asInt(a['downspeed'])));
    final cpu = _status['cpu'] as Map?;
    final mem = _status['mem'] as Map?;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [
        if (_error != null)
          GlassCard(child: Text('⚠️ $_error', style: const TextStyle(color: AppColors.warn)))
        else if (hw.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('● Online · ${hw['platform'] ?? ''} · fw ${hw['version'] ?? ''}',
                style: const TextStyle(color: AppColors.good, fontSize: 12)),
          ),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.55,
          children: [
            StatCard(title: 'Download', value: formatSpeed(ws['downspeed']), sub: 'max ${formatSpeed(ws['maxdownloadspeed'])}', valueColor: AppColors.good),
            StatCard(title: 'Upload', value: formatSpeed(ws['upspeed']), sub: 'max ${formatSpeed(ws['maxuploadspeed'])}', valueColor: AppColors.blue),
            StatCard(title: 'Tổng tải xuống', value: formatBytes(ws['download']), sub: 'lên ${formatBytes(ws['upload'])}'),
            StatCard(title: 'Thiết bị', value: '${_sys['count'] ?? devs.length}', sub: 'đang online'),
            if (cpu != null)
              StatCard(title: 'CPU', value: '${((double.tryParse('${cpu['load']}') ?? 0) * 100).toStringAsFixed(0)}%', sub: '${cpu['core']} core · ${cpu['hz']}'),
            if (mem != null)
              StatCard(title: 'RAM', value: '${((double.tryParse('${mem['usage']}') ?? 0) * 100).toStringAsFixed(0)}%', sub: '${mem['total'] ?? ''}'),
          ],
        ),
        const SectionTitle('Top băng thông'),
        for (final d in devs)
          GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${d['devname']}', style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                  Text('${d['mac']} · ${formatDuration(d['online'])}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('↓ ${formatSpeed(d['downspeed'])}', style: const TextStyle(color: AppColors.good)),
                Text('↑ ${formatSpeed(d['upspeed'])}', style: const TextStyle(color: AppColors.blue)),
              ]),
            ]),
          ),
        kDockSpacer,
      ]),
    );
  }
}
