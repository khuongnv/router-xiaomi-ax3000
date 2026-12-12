import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../data/router/router_api.dart';
import '../widgets/feedback.dart';
import '../widgets/glass_card.dart';

class WifiScreen extends StatefulWidget {
  const WifiScreen({super.key, required this.api});
  final RouterApi api;

  @override
  State<WifiScreen> createState() => _WifiScreenState();
}

class _WifiScreenState extends State<WifiScreen> {
  List<Map<String, dynamic>> _info = [];
  bool _bsd = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final w = await widget.api.call('xqnetwork/wifi_detail_all');
      if (mounted) {
        setState(() {
          _info = [
            for (final x in (w['info'] as List? ?? const []))
              if (x is Map) Map<String, dynamic>.from(x),
          ];
          _bsd = w['bsd'] == 1 || w['bsd'] == true;
        });
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          if (_loading) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(minHeight: 2)),
          for (final x in _info) _WifiCard(key: ValueKey('${x['ifname']}-${x['ssid']}-${x['status']}'), api: widget.api, data: x, onDone: _load),
          GlassCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('LƯU Ý', style: TextStyle(fontSize: 11, letterSpacing: 0.6, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
              const SizedBox(height: 6),
              Text(
                'Đổi cấu hình WiFi sẽ làm điện thoại mất kết nối vài giây.\nBand steering (gộp SSID): ${_bsd ? 'Đang bật' : 'Đang tắt'}',
                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.45),
              ),
            ]),
          ),
          kDockSpacer,
        ]),
      );
}

class _WifiCard extends StatefulWidget {
  const _WifiCard({super.key, required this.api, required this.data, required this.onDone});
  final RouterApi api;
  final Map<String, dynamic> data;
  final VoidCallback onDone;

  @override
  State<_WifiCard> createState() => _WifiCardState();
}

class _WifiCardState extends State<_WifiCard> {
  late final _ssid = TextEditingController(text: '${widget.data['ssid'] ?? ''}');
  late final _pwd = TextEditingController(text: '${widget.data['password'] ?? ''}');
  late final _ch = TextEditingController(text: '${widget.data['channel'] ?? '0'}');
  late String _txpwr = '${widget.data['txpwr'] ?? 'max'}';
  late bool _hidden = widget.data['hidden'] == 1 || widget.data['hidden'] == '1';
  bool _obscure = true;
  bool _saving = false;

  int get _idx => widget.data['ifname'] == 'wl1' ? 1 : 2;
  bool get _on => '${widget.data['status']}' == '1';

  @override
  void dispose() {
    _ssid.dispose();
    _pwd.dispose();
    _ch.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!await confirmAction(context, 'Áp dụng cấu hình WiFi ${_idx == 1 ? '2.4' : '5'} GHz? Mạng sẽ gián đoạn vài giây.', ok: 'Áp dụng')) {
      return;
    }
    setState(() => _saving = true);
    try {
      final r = await widget.api.call(
        'xqnetwork/set_wifi',
        params: {
          'wifiIndex': '$_idx',
          'on': '1',
          'ssid': _ssid.text,
          'pwd': _pwd.text,
          'encryption': '${widget.data['encryption'] ?? 'psk2'}',
          'channel': _ch.text,
          'bandwidth': '${widget.data['bandwidth'] ?? '0'}',
          'txpwr': _txpwr,
          'hidden': _hidden ? '1' : '0',
        },
        post: true,
      );
      if (mounted) showResult(context, r);
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggle() async {
    final nextOn = !_on;
    if (!await confirmAction(context, '${nextOn ? 'Bật' : 'Tắt'} WiFi ${_idx == 1 ? '2.4' : '5'} GHz?', destructive: !nextOn)) {
      return;
    }
    try {
      final r = await widget.api.call('xqnetwork/set_wifi', params: {'wifiIndex': '$_idx', 'on': nextOn ? '1' : '0'}, post: true);
      if (mounted) showResult(context, r);
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) widget.onDone();
      });
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final curCh = (widget.data['channelInfo'] as Map?)?['channel'];
    return GlassCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.wifi_rounded, color: _on ? AppColors.good : AppColors.textSecondary),
          const SizedBox(width: 8),
          Text('${_idx == 1 ? '2.4' : '5'} GHz', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          Text('${widget.data['ifname'] ?? ''}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const Spacer(),
          Switch(value: _on, onChanged: (_) => _toggle()),
        ]),
        const SizedBox(height: 10),
        TextField(controller: _ssid, decoration: const InputDecoration(labelText: 'SSID', isDense: true)),
        const SizedBox(height: 10),
        TextField(
          controller: _pwd,
          obscureText: _obscure,
          decoration: InputDecoration(
            labelText: 'Mật khẩu WiFi',
            isDense: true,
            suffixIcon: IconButton(
              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _ch,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: 'Kênh (0 = tự động, hiện tại ${curCh ?? '-'})', isDense: true),
        ),
        const SizedBox(height: 10),
        Row(children: [
          const Text('Công suất: ', style: TextStyle(color: AppColors.textSecondary)),
          DropdownButton<String>(
            value: const ['min', 'mid', 'max'].contains(_txpwr) ? _txpwr : 'max',
            underline: const SizedBox.shrink(),
            items: const ['min', 'mid', 'max'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
            onChanged: (v) {
              if (v != null) setState(() => _txpwr = v);
            },
          ),
          const Spacer(),
          const Text('Ẩn SSID', style: TextStyle(color: AppColors.textSecondary)),
          Checkbox(value: _hidden, onChanged: (v) => setState(() => _hidden = v ?? false)),
        ]),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Lưu cấu hình'),
          ),
        ),
      ]),
    );
  }
}
