import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/api/backend_api.dart';
import '../../data/models/device_models.dart';
import 'feedback.dart';

class PairingQrSheet extends StatefulWidget {
  const PairingQrSheet({
    super.key,
    required this.api,
    required this.initialPairing,
    required this.onChanged,
    required this.onApproveCustom,
    required this.onStopped,
  });

  final BackendApi api;
  final PairingStatus initialPairing;
  final VoidCallback onChanged;
  final void Function(PairingCandidate c) onApproveCustom;
  final VoidCallback onStopped;

  @override
  State<PairingQrSheet> createState() => _PairingQrSheetState();
}

class _PairingQrSheetState extends State<PairingQrSheet> {
  late PairingStatus _pairing = widget.initialPairing;
  WifiInfo? _wifi;
  int _selectedBand = 0;
  bool _showPwd = false;
  bool _scanning = false;
  bool _stopping = false;
  String? _busyMac;
  Timer? _clockTimer;
  Timer? _pollTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _loadWifi();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _schedulePoll(const Duration(seconds: 2));
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadWifi() async {
    try {
      final w = await widget.api.getWifi();
      if (!mounted) return;
      final active = w.bands.where((b) => b.isOn && b.ssid.isNotEmpty).toList();
      final bands = active.isNotEmpty ? active : w.bands;
      final idx5 = bands.indexWhere((b) => b.ifname == 'wl0');
      setState(() {
        _wifi = WifiInfo(bsd: w.bsd, bands: bands);
        _selectedBand = idx5 >= 0 ? idx5 : 0;
      });
    } catch (_) {}
  }

  void _schedulePoll(Duration delay) {
    _pollTimer?.cancel();
    _pollTimer = Timer(delay, () async {
      if (!mounted || !_pairing.active) return;
      await _pollOnce(force: false);
      if (mounted && _pairing.active) {
        _schedulePoll(const Duration(seconds: 5));
      }
    });
  }

  Future<void> _pollOnce({required bool force}) async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      final st = await widget.api.getPairingStatus(force: force);
      if (!mounted) return;
      setState(() => _pairing = st);
      if (!st.active) {
        widget.onStopped();
        if (mounted) Navigator.pop(context);
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _quickAllow2h(PairingCandidate c) async {
    setState(() => _busyMac = c.mac);
    try {
      final msg = await widget.api.manageDevice(
        c.mac,
        name: c.displayName,
        allowMode: 'timed',
        durationMinutes: 120,
      );
      HapticFeedback.lightImpact();
      if (!mounted) return;
      showMessage(context, msg);
      setState(() {
        _pairing = PairingStatus(
          active: _pairing.active,
          remainingSeconds: _pairing.remainingSeconds,
          expiresAt: _pairing.expiresAt,
          candidates: _pairing.candidates.where((x) => x.mac != c.mac).toList(),
        );
      });
      widget.onChanged();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => _busyMac = null);
    }
  }

  Future<void> _stopNow() async {
    setState(() => _stopping = true);
    try {
      await widget.api.stopPairing();
      HapticFeedback.mediumImpact();
      widget.onStopped();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => _stopping = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rem = computeRemainingSeconds(_pairing.expiresAt, _now) ?? _pairing.remainingSeconds;
    final allBands = _wifi?.bands ?? const <WifiBand>[];
    final sameSsid = (_wifi?.bsd ?? false) &&
        allBands.length > 1 &&
        allBands.every((b) => b.ssid == allBands.first.ssid && b.password == allBands.first.password);
    final displayBands = sameSsid ? [allBands.first] : allBands;
    final band = displayBands.isNotEmpty
        ? displayBands[_selectedBand.clamp(0, displayBands.length - 1)]
        : null;

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      expand: false,
      builder: (context, scrollController) => Container(
        decoration: const BoxDecoration(
          color: Color(0xFF141416),
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(top: BorderSide(color: AppColors.rim, width: 0.75)),
        ),
        child: ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(color: AppColors.rim, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            Row(
              children: [
                const Icon(Icons.auto_awesome_rounded, color: AppColors.warn, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Ghép nối thiết bị mới', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.warn.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.warn.withValues(alpha: 0.45), width: 0.75),
                  ),
                  child: Text(
                    'Còn ${formatCountdown(rem)}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFFFD166)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Step 1: Offline Wi-Fi QR Code
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.glass,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.rim, width: 0.75),
              ),
              child: Column(
                children: [
                  const Text(
                    'Bước 1: Đưa máy mới quét QR để vào Wi-Fi',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.blue),
                  ),
                  const SizedBox(height: 12),
                  if (band == null)
                    const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())
                  else ...[
                    if (displayBands.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var i = 0; i < displayBands.length; i++)
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: ChoiceChip(
                                  label: Text(displayBands[i].bandLabel),
                                  selected: _selectedBand == i,
                                  onSelected: (_) => setState(() => _selectedBand = i),
                                ),
                              ),
                          ],
                        ),
                      ),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: QrImageView(
                        data: buildWifiQrPayload(
                          ssid: band.ssid,
                          password: band.password,
                          encryption: band.encryption,
                          hidden: band.hidden,
                        ),
                        version: QrVersions.auto,
                        size: 196,
                        backgroundColor: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(band.ssid, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    if (band.password.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.rim, width: 0.75),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _showPwd ? band.password : '•' * band.password.length.clamp(6, 12),
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(_showPwd ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 18),
                              onPressed: () => setState(() => _showPwd = !_showPwd),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: band.password));
                                HapticFeedback.lightImpact();
                                showMessage(context, 'Đã sao chép mật khẩu Wi-Fi.');
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),

            const SizedBox(height: 16),
            // Step 2: Live Detected Candidates
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Bước 2: Thiết bị mới kết nối (${_pairing.candidates.length})',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton.icon(
                  onPressed: _scanning ? null : () => _pollOnce(force: true),
                  icon: _scanning
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Quét ngay'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (_pairing.candidates.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.rim, width: 0.75),
                ),
                child: const Text(
                  'Đang chờ thiết bị mới quét QR và kết nối Wi-Fi (tự kiểm tra mỗi 5 giây)...',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
              )
            else
              for (final c in _pairing.candidates)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.good.withValues(alpha: 0.09),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.good.withValues(alpha: 0.35), width: 0.75),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.displayName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(
                        '${c.mac}${c.ips.isNotEmpty ? ' • ${c.ips.first}' : ''}',
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFFD166),
                                side: BorderSide(color: AppColors.warn.withValues(alpha: 0.5)),
                              ),
                              onPressed: _busyMac == c.mac ? null : () => _quickAllow2h(c),
                              icon: const Icon(Icons.timer_outlined, size: 16),
                              label: const Text('Cho phép 2g'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: AppColors.good),
                              onPressed: _busyMac == c.mac
                                  ? null
                                  : () {
                                      Navigator.pop(context);
                                      widget.onApproveCustom(c);
                                    },
                              icon: const Icon(Icons.check_rounded, size: 16),
                              label: const Text('Quản lý'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.bad,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              onPressed: _stopping ? null : _stopNow,
              icon: const Icon(Icons.lock_rounded, size: 18),
              label: Text(_stopping ? 'Đang khóa...' : 'Khóa Whitelist ngay'),
            ),
          ],
        ),
      ),
    );
  }
}
