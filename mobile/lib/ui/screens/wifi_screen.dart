import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/api/backend_api.dart';
import '../../data/models/device_models.dart';
import '../widgets/feedback.dart';
import '../widgets/glass_card.dart';

class WifiScreen extends StatefulWidget {
  const WifiScreen({super.key, required this.api});

  final BackendApi api;

  @override
  State<WifiScreen> createState() => _WifiScreenState();
}

class _WifiScreenState extends State<WifiScreen> {
  WifiInfo? _wifi;
  bool _loading = true;
  bool _refreshing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = _wifi == null;
        _refreshing = _wifi != null;
        _error = null;
      });
    }
    try {
      final info = await widget.api.getWifi();
      if (!mounted) return;
      setState(() {
        _wifi = info;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _refreshing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bands = _wifi?.bands ?? const <WifiBand>[];
    final sharedQr = (_wifi?.bsd ?? false) &&
        bands.length > 1 &&
        bands.every((b) => b.ssid == bands.first.ssid && b.password == bands.first.password);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.accent,
          onRefresh: () => _load(silent: true),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Wi-Fi',
                          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.6),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Chia sẻ mã QR & cấu hình băng tần Router',
                          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  if (_wifi?.bsd == true)
                    Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.blue.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.blue.withValues(alpha: 0.45), width: 0.75),
                      ),
                      child: const Text(
                        'Gộp 2.4G/5G',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.blue),
                      ),
                    ),
                  IconButton.filledTonal(
                    onPressed: _refreshing ? null : () => _load(),
                    icon: _refreshing
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 64),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null && _wifi == null)
                GlassCard(
                  borderColor: AppColors.bad.withValues(alpha: 0.5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(_error!, style: const TextStyle(color: AppColors.bad)),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: () => _load(), child: const Text('Thử lại')),
                    ],
                  ),
                )
              else if (bands.isEmpty)
                const GlassCard(
                  child: Text('Không đọc được thông tin Wi-Fi từ router.', style: TextStyle(color: AppColors.textSecondary)),
                )
              else ...[
                for (var i = 0; i < bands.length; i++)
                  _WifiBandCard(
                    key: ValueKey('${bands[i].ifname}_${bands[i].ssid}_${bands[i].password}_${bands[i].isOn}_${bands[i].channel}_${bands[i].txpwr}_${bands[i].hidden}'),
                    api: widget.api,
                    band: bands[i],
                    hideDuplicateQr: sharedQr && i > 0,
                    onSaved: () => _load(),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _WifiBandCard extends StatefulWidget {
  const _WifiBandCard({
    super.key,
    required this.api,
    required this.band,
    required this.hideDuplicateQr,
    required this.onSaved,
  });

  final BackendApi api;
  final WifiBand band;
  final bool hideDuplicateQr;
  final VoidCallback onSaved;

  @override
  State<_WifiBandCard> createState() => _WifiBandCardState();
}

class _WifiBandCardState extends State<_WifiBandCard> {
  late bool _isOn = widget.band.isOn;
  late final TextEditingController _ssidCtrl = TextEditingController(text: widget.band.ssid);
  late final TextEditingController _pwdCtrl = TextEditingController(text: widget.band.password);
  late String _channel = widget.band.channel.isEmpty ? '0' : widget.band.channel;
  late String _txpwr = const ['min', 'mid', 'max'].contains(widget.band.txpwr) ? widget.band.txpwr : 'max';
  late bool _hidden = widget.band.hidden;

  bool _showPwd = false;
  bool _saving = false;

  @override
  void dispose() {
    _ssidCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  List<String> get _channelOptions => widget.band.ifname == 'wl0'
      ? const ['0', '36', '40', '44', '48', '149', '153', '157', '161', '165']
      : const ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12', '13'];

  String get _qrPayload => buildWifiQrPayload(
        ssid: _ssidCtrl.text.trim().isEmpty ? widget.band.ssid : _ssidCtrl.text.trim(),
        password: _pwdCtrl.text,
        encryption: widget.band.encryption,
        hidden: _hidden,
      );

  void _openFullscreenQr() {
    HapticFeedback.lightImpact();
    final ssid = _ssidCtrl.text.trim().isEmpty ? widget.band.ssid : _ssidCtrl.text.trim();
    final pwd = _pwdCtrl.text;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF141416),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: const BorderSide(color: AppColors.rim, width: 0.75),
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.band.bandLabel,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.accent),
              ),
              const SizedBox(height: 4),
              Text(
                ssid,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: QrImageView(
                  data: _qrPayload,
                  version: QrVersions.auto,
                  size: 240,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Mở Camera điện thoại quét mã để kết nối nhanh',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  if (pwd.isNotEmpty) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: pwd));
                          HapticFeedback.lightImpact();
                          showMessage(context, 'Đã sao chép mật khẩu Wi-Fi.');
                        },
                        icon: const Icon(Icons.copy_rounded, size: 17),
                        label: const Text('Copy MK'),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Đóng'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    final ssid = _ssidCtrl.text.trim();
    if (_isOn && ssid.isEmpty) {
      showMessage(context, 'Tên Wi-Fi (SSID) không được để trống.');
      return;
    }
    if (_isOn && _pwdCtrl.text.isNotEmpty && _pwdCtrl.text.length < 8) {
      showMessage(context, 'Mật khẩu Wi-Fi cần tối thiểu 8 ký tự.');
      return;
    }

    final ok = await confirmAction(
      context,
      title: 'Lưu cấu hình ${widget.band.bandLabel}?',
      message: 'Router sẽ khởi động lại sóng Wi-Fi trong khoảng 10–20 giây. Các thiết bị đang kết nối có thể gián đoạn ngắn.',
      confirmLabel: 'Áp dụng',
    );
    if (!ok || !mounted) return;

    setState(() => _saving = true);
    try {
      await widget.api.updateWifi(
        wifiIndex: widget.band.wifiIndex,
        on: _isOn,
        ssid: ssid,
        pwd: _pwdCtrl.text,
        encryption: _pwdCtrl.text.isEmpty ? 'none' : (widget.band.encryption.isEmpty ? 'psk2' : widget.band.encryption),
        channel: _channel,
        bandwidth: widget.band.bandwidth,
        txpwr: _txpwr,
        hidden: _hidden,
      );
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      showMessage(context, 'Đã lưu ${widget.band.bandLabel}. Sóng Wi-Fi sẽ áp dụng sau ít giây.');
      widget.onSaved();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final channelItems = _channelOptions.contains(_channel) ? _channelOptions : [_channel, ..._channelOptions];

    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: (_isOn ? AppColors.accent : AppColors.textSecondary).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  _isOn ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                  color: _isOn ? AppColors.accent : AppColors.textSecondary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.band.bandLabel, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Text(
                      _isOn ? (widget.band.ssid.isEmpty ? 'Đang bật' : widget.band.ssid) : 'Đang tắt phát sóng',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _isOn,
                activeThumbColor: AppColors.accent,
                onChanged: (v) {
                  HapticFeedback.selectionClick();
                  setState(() => _isOn = v);
                },
              ),
            ],
          ),

          if (_isOn && widget.band.ssid.isNotEmpty) ...[
            const SizedBox(height: 14),
            if (widget.hideDuplicateQr)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.rim, width: 0.75),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.qr_code_2_rounded, size: 18, color: AppColors.blue),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Đang gộp băng tần — dùng chung mã QR Wi-Fi ở thẻ phía trên.',
                        style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              )
            else
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.rim, width: 0.75),
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: _openFullscreenQr,
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: QrImageView(
                          data: _qrPayload,
                          version: QrVersions.auto,
                          size: 108,
                          backgroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Chia sẻ Wi-Fi nhanh',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Chạm mã QR để phóng to cho khách quét.',
                            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: _openFullscreenQr,
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                            icon: const Icon(Icons.fullscreen_rounded, size: 17),
                            label: const Text('Phóng to QR', style: TextStyle(fontSize: 12.5)),
                          ),
                          if (_pwdCtrl.text.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            OutlinedButton.icon(
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: _pwdCtrl.text));
                                HapticFeedback.lightImpact();
                                showMessage(context, 'Đã sao chép mật khẩu ${widget.band.bandLabel}.');
                              },
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              ),
                              icon: const Icon(Icons.copy_rounded, size: 16),
                              label: const Text('Copy mật khẩu', style: TextStyle(fontSize: 12.5)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],

          const SizedBox(height: 14),
          TextField(
            controller: _ssidCtrl,
            enabled: _isOn,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Tên Wi-Fi (SSID)',
              prefixIcon: Icon(Icons.router_outlined, size: 19),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _pwdCtrl,
            enabled: _isOn,
            obscureText: !_showPwd,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Mật khẩu Wi-Fi',
              prefixIcon: const Icon(Icons.key_rounded, size: 19),
              suffixIcon: IconButton(
                icon: Icon(_showPwd ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 19),
                onPressed: () => setState(() => _showPwd = !_showPwd),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: 8, bottom: 4),
              title: const Text(
                'Cài đặt nâng cao',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
              ),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _channel,
                        decoration: const InputDecoration(labelText: 'Kênh phát'),
                        items: [
                          for (final ch in channelItems)
                            DropdownMenuItem(value: ch, child: Text(ch == '0' ? 'Tự động' : 'Kênh $ch')),
                        ],
                        onChanged: _isOn ? (v) => setState(() => _channel = v ?? '0') : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _txpwr,
                        decoration: const InputDecoration(labelText: 'Công suất'),
                        items: const [
                          DropdownMenuItem(value: 'max', child: Text('Xuyên tường')),
                          DropdownMenuItem(value: 'mid', child: Text('Tiêu chuẩn')),
                          DropdownMenuItem(value: 'min', child: Text('Tiết kiệm')),
                        ],
                        onChanged: _isOn ? (v) => setState(() => _txpwr = v ?? 'max') : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ẩn tên mạng Wi-Fi (Hidden SSID)', style: TextStyle(fontSize: 13.5)),
                  value: _hidden,
                  activeThumbColor: AppColors.accent,
                  onChanged: _isOn ? (v) => setState(() => _hidden = v) : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
            icon: _saving
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.save_rounded, size: 18),
            label: Text(_saving ? 'Đang áp dụng...' : 'Lưu cấu hình'),
          ),
        ],
      ),
    );
  }
}
