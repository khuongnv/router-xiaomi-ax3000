import 'package:flutter/cupertino.dart';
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
  Widget build(BuildContext context) {
    final activeBands = _info.where((x) => '${x['status']}' == '1').length;
    final bsdColor = _bsd ? AppColors.good : AppColors.textSecondary;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [
        // Header Strip 1 dòng đồng bộ với DevicesScreen
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 8),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: bsdColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: bsdColor.withValues(alpha: 0.30), width: 0.75),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: bsdColor)),
                const SizedBox(width: 6),
                Text(
                  'Band Steering: ${_bsd ? 'Bật' : 'Tắt'}',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: bsdColor),
                ),
              ]),
            ),
            const Spacer(),
            if (_info.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.glass,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.rim, width: 0.75),
                ),
                child: Text(
                  '$activeBands/${_info.length} băng tần phát',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                ),
              ),
          ]),
        ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: ClipRRect(borderRadius: BorderRadius.all(Radius.circular(99)), child: LinearProgressIndicator(minHeight: 2)),
          ),
        for (final x in _info)
          _WifiCard(
            key: ValueKey('${x['ifname']}-${x['ssid']}-${x['status']}'),
            api: widget.api,
            data: x,
            onDone: _load,
          ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFF121214),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.rim, width: 0.75),
          ),
          child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.info_outline_rounded, size: 15, color: AppColors.textSecondary),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Khi áp dụng cấu hình Wi-Fi, các thiết bị đang kết nối có thể gián đoạn vài giây.',
                style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.4),
              ),
            ),
          ]),
        ),
        kDockSpacer,
      ]),
    );
  }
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
  bool _toggling = false;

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
    if (!await confirmAction(context, 'Áp dụng cấu hình Wi-Fi ${_idx == 1 ? '2.4' : '5'} GHz? Mạng sẽ gián đoạn vài giây.', ok: 'Áp dụng')) {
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

  Future<void> _toggle(bool nextOn) async {
    if (_toggling) return;
    if (!await confirmAction(context, '${nextOn ? 'Bật' : 'Tắt'} Wi-Fi ${_idx == 1 ? '2.4' : '5'} GHz?', destructive: !nextOn)) {
      return;
    }
    setState(() => _toggling = true);
    try {
      final r = await widget.api.call('xqnetwork/set_wifi', params: {'wifiIndex': '$_idx', 'on': nextOn ? '1' : '0'}, post: true);
      if (mounted) showResult(context, r);
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) widget.onDone();
      });
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  InputDecoration _compactInput(String label, {Widget? suffixIcon}) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
        filled: true,
        fillColor: Colors.black.withValues(alpha: 0.36),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        suffixIcon: suffixIcon,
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
      );

  @override
  Widget build(BuildContext context) {
    final curCh = (widget.data['channelInfo'] as Map?)?['channel'];
    final bandColor = _idx == 1 ? AppColors.accent : AppColors.blue;
    final currentPower = const ['min', 'mid', 'max'].contains(_txpwr) ? _txpwr : 'max';

    return GlassCard(
      padding: const EdgeInsets.all(15),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Header băng tần
        Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: (_on ? bandColor : AppColors.textSecondary).withValues(alpha: 0.16),
            ),
            child: Icon(Icons.wifi_rounded, size: 19, color: _on ? bandColor : AppColors.textSecondary),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('${_idx == 1 ? '2.4' : '5'} GHz', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(width: 7),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: (_on ? AppColors.good : AppColors.textSecondary).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _on ? 'Đang phát' : 'Đã tắt',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: _on ? AppColors.good : AppColors.textSecondary),
                  ),
                ),
              ]),
              const SizedBox(height: 1.5),
              Text(
                '${widget.data['ifname'] ?? ''} · Kênh hiện tại ${curCh ?? '-'}',
                style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
              ),
            ]),
          ),
          SizedBox(
            width: 48,
            height: 32,
            child: Center(
              child: _toggling
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : Transform.scale(
                      scale: 0.84,
                      child: CupertinoSwitch(
                        value: _on,
                        activeTrackColor: AppColors.good,
                        inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
                        onChanged: _toggle,
                      ),
                    ),
            ),
          ),
        ]),
        const SizedBox(height: 12),

        // Các ô nhập liệu mảnh Liquid Glass
        TextField(controller: _ssid, style: const TextStyle(fontSize: 13.5), decoration: _compactInput('Tên mạng (SSID)')),
        const SizedBox(height: 10),
        TextField(
          controller: _pwd,
          obscureText: _obscure,
          style: const TextStyle(fontSize: 13.5),
          decoration: _compactInput(
            'Mật khẩu Wi-Fi',
            suffixIcon: IconButton(
              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: AppColors.textSecondary),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _ch,
          keyboardType: TextInputType.number,
          style: const TextStyle(fontSize: 13.5, fontFeatures: [FontFeature.tabularFigures()]),
          decoration: _compactInput('Kênh phát (0 = tự động, hiện tại ${curCh ?? '-'})'),
        ),
        const SizedBox(height: 12),

        // Công suất phát dạng Liquid Glass Segmented Pill (thay DropdownButton)
        const Text('Công suất phát', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: const Color(0xFF0E0E10),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: AppColors.rim, width: 0.75),
          ),
          child: Row(children: [
            for (final item in const [('min', 'Thấp'), ('mid', 'Vừa'), ('max', 'Mạnh')])
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _txpwr = item.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: BoxDecoration(
                      color: currentPower == item.$1 ? bandColor.withValues(alpha: 0.20) : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: currentPower == item.$1 ? bandColor.withValues(alpha: 0.45) : Colors.transparent,
                        width: 0.75,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      item.$2,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: currentPower == item.$1 ? bandColor : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),

        // Hàng Ẩn SSID chuẩn iOS Settings (thay Checkbox)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: AppColors.rim, width: 0.6),
          ),
          child: Row(children: [
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Ẩn tên Wi-Fi (SSID)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                Text('Không hiển thị tên mạng khi dò Wi-Fi', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              ]),
            ),
            Transform.scale(
              scale: 0.80,
              child: CupertinoSwitch(
                value: _hidden,
                activeTrackColor: bandColor,
                inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
                onChanged: (v) => setState(() => _hidden = v),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),

        SizedBox(
          width: double.infinity,
          height: 42,
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Áp dụng cấu hình'),
          ),
        ),
      ]),
    );
  }
}
