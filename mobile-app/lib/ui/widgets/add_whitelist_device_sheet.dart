import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../data/router/device_block_service.dart';
import '../../data/storage/device_activity_store.dart';
import 'feedback.dart';

/// Liquid Glass Bottom Sheet thêm thiết bị mới khi đang ở chế độ Whitelist:
/// - Tab 1: Ghép nối nhanh (mở cửa tạm 3 phút, tự quét máy mới mỗi 3 giây, duyệt 1 chạm, tự khoá lại).
/// - Tab 2: Nhập địa chỉ MAC thủ công (không cần mở cửa Wi-Fi).
class AddWhitelistDeviceSheet extends StatefulWidget {
  const AddWhitelistDeviceSheet({
    super.key,
    required this.service,
    required this.activityStore,
    this.initialExpiresAt,
    required this.onChanged,
  });

  final DeviceBlockService service;
  final DeviceActivityStore activityStore;
  final DateTime? initialExpiresAt;
  final VoidCallback onChanged;

  @override
  State<AddWhitelistDeviceSheet> createState() => _AddWhitelistDeviceSheetState();
}

class _AddWhitelistDeviceSheetState extends State<AddWhitelistDeviceSheet> {
  static const _pairingDuration = Duration(minutes: 3);

  int _modeTab = 0; // 0 = Ghép nối nhanh, 1 = Nhập MAC thủ công
  final _macCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();

  bool _busy = false;
  bool _pairingActive = false;
  DateTime? _expiresAt;
  int _remainingSeconds = 0;
  Set<String> _baselineWhitelist = {};
  List<DeviceItem> _candidates = const [];
  final Set<String> _approvedMacs = {};
  final Set<String> _approvingMacs = {};
  Timer? _tickTimer;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    final existing = widget.initialExpiresAt;
    if (existing != null && existing.isAfter(DateTime.now())) {
      _resumePairingSession(existing);
    }
  }

  @override
  void dispose() {
    _cancelTimers();
    _macCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _cancelTimers() {
    _tickTimer?.cancel();
    _pollTimer?.cancel();
    _tickTimer = null;
    _pollTimer = null;
  }

  Future<void> _resumePairingSession(DateTime expiresAt) async {
    setState(() {
      _pairingActive = true;
      _expiresAt = expiresAt;
      _remainingSeconds = expiresAt.difference(DateTime.now()).inSeconds.clamp(0, _pairingDuration.inSeconds);
    });
    try {
      _baselineWhitelist = await widget.service.loadCurrentWhitelistMacs();
    } catch (_) {}
    if (!mounted) return;
    _startTimers();
    unawaited(_pollCandidates());
  }

  void _startTimers() {
    _cancelTimers();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final exp = _expiresAt;
      if (exp == null || !mounted) return;
      final rem = exp.difference(DateTime.now()).inSeconds;
      if (rem <= 0) {
        unawaited(_stopPairing(autoLocked: true));
      } else {
        setState(() => _remainingSeconds = rem);
      }
    });
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_pollCandidates());
    });
  }

  Future<void> _startPairing() async {
    if (_busy || _pairingActive) return;
    setState(() => _busy = true);
    try {
      final baseline = await widget.service.loadCurrentWhitelistMacs();
      final res = await widget.service.openPairingWindow();
      if (!mounted) return;
      if (res['code'] != 0) {
        showResult(context, res);
        return;
      }
      final expiresAt = DateTime.now().add(_pairingDuration);
      await widget.activityStore.savePairingExpiresAt(expiresAt);
      if (!mounted) return;
      setState(() {
        _baselineWhitelist = baseline;
        _candidates = const [];
        _approvedMacs.clear();
        _pairingActive = true;
        _expiresAt = expiresAt;
        _remainingSeconds = _pairingDuration.inSeconds;
      });
      _startTimers();
      unawaited(_pollCandidates());
      widget.onChanged();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pollCandidates() async {
    if (!_pairingActive) return;
    try {
      final found = await widget.service.fetchOnlineDevicesForPairing(_baselineWhitelist);
      if (mounted && _pairingActive) {
        setState(() => _candidates = found);
      }
    } catch (_) {
      // Bỏ qua lỗi mạng thoáng qua khi đang quét chu kỳ 3s.
    }
  }

  Future<void> _approveCandidate(DeviceItem device) async {
    if (_approvingMacs.contains(device.mac)) return;
    setState(() => _approvingMacs.add(device.mac));
    try {
      final res = await widget.service.addToWhitelist(device);
      if (!mounted) return;
      if (res['code'] == 0) {
        setState(() => _approvedMacs.add(device.mac));
        showMessage(context, '✓ Đã duyệt "${device.displayName}" vào Whitelist');
        widget.onChanged();
      } else {
        showResult(context, res);
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _approvingMacs.remove(device.mac));
    }
  }

  Future<void> _stopPairing({required bool autoLocked}) async {
    _cancelTimers();
    setState(() => _busy = true);
    try {
      final res = await widget.service.closePairingWindow();
      await widget.activityStore.savePairingExpiresAt(null);
      if (!mounted) return;
      setState(() {
        _pairingActive = false;
        _expiresAt = null;
        _remainingSeconds = 0;
      });
      widget.onChanged();
      if (res['code'] == 0) {
        showMessage(
          context,
          autoLocked ? '✓ Hết 3 phút — đã tự động khoá lại Whitelist' : '✓ Đã khoá lại Whitelist an toàn',
        );
      } else {
        showResult(context, res);
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pasteMac() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final txt = data?.text?.trim() ?? '';
    if (txt.isEmpty) {
      if (mounted) showMessage(context, 'Bộ nhớ tạm đang trống');
      return;
    }
    final formatted = DeviceBlockService.parseAndFormatMac(txt);
    setState(() => _macCtrl.text = formatted ?? txt);
  }

  Future<void> _submitManualMac() async {
    final formatted = DeviceBlockService.parseAndFormatMac(_macCtrl.text);
    if (formatted == null) {
      showMessage(context, '✗ Địa chỉ MAC chưa hợp lệ (cần đúng 12 ký tự hex)');
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await widget.service.addManualMacToWhitelist(formatted, name: _nameCtrl.text);
      if (!mounted) return;
      if (res['code'] == 0) {
        showMessage(context, '✓ Đã thêm $formatted vào Whitelist');
        widget.onChanged();
        Navigator.pop(context);
      } else {
        showResult(context, res);
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleCloseRequest() async {
    if (!_pairingActive) {
      Navigator.pop(context);
      return;
    }
    final lockNow = await confirmAction(
      context,
      'Cửa sổ ghép nối vẫn đang mở (còn ${_formatCountdown(_remainingSeconds)}).\n\n'
      'Bạn có muốn khoá lại Whitelist ngay trước khi đóng không?',
      ok: 'Khoá lại & Đóng',
    );
    if (!mounted) return;
    if (lockNow) {
      await _stopPairing(autoLocked: false);
    }
    if (mounted) Navigator.pop(context);
  }

  String _formatCountdown(int seconds) {
    final s = seconds.clamp(0, 3600);
    final mm = (s ~/ 60).toString().padLeft(2, '0');
    final ss = (s % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  InputDecoration _inputDeco(String label, {String? hint, Widget? suffixIcon}) => InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
        hintStyle: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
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
          borderSide: const BorderSide(color: AppColors.good, width: 0.9),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final parsedMac = DeviceBlockService.parseAndFormatMac(_macCtrl.text);
    final hasMacInput = _macCtrl.text.trim().isNotEmpty;
    final isRandomManual = parsedMac != null && DeviceBlockService.isLocallyAdministeredMac(parsedMac);

    return PopScope(
      canPop: !_pairingActive,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _pairingActive) {
          unawaited(_handleCloseRequest());
        }
      },
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + bottomInset),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)),
                  ),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  const Expanded(
                    child: Text('Thêm thiết bị vào Whitelist', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: _handleCloseRequest,
                    icon: const Icon(Icons.close_rounded, size: 20, color: AppColors.textSecondary),
                  ),
                ]),
                const SizedBox(height: 10),

                // 2 tab Segmented Pill Liquid Glass
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0E0E10),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.rim, width: 0.75),
                  ),
                  child: Row(children: [
                    Expanded(
                      child: _SheetTabPill(
                        icon: Icons.radar_rounded,
                        label: 'Ghép nối nhanh',
                        selected: _modeTab == 0,
                        onTap: () => setState(() => _modeTab = 0),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _SheetTabPill(
                        icon: Icons.keyboard_rounded,
                        label: 'Nhập MAC',
                        selected: _modeTab == 1,
                        onTap: () => setState(() => _modeTab = 1),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 14),

                if (_modeTab == 0) ...[
                  if (!_pairingActive) ...[
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.30),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.rim, width: 0.65),
                      ),
                      child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        _StepRow(numText: '1', text: 'Bấm mở cửa tạm 3 phút (giữ nguyên danh sách Whitelist hiện có).'),
                        SizedBox(height: 7),
                        _StepRow(numText: '2', text: 'Kết nối thiết bị mới vào Wi-Fi — máy sẽ hiện lên ngay bên dưới.'),
                        SizedBox(height: 7),
                        _StepRow(numText: '3', text: 'Bấm Duyệt rồi Khoá lại (hoặc tự động khoá khi hết 3 phút).'),
                      ]),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.warn.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.warn.withValues(alpha: 0.30), width: 0.75),
                      ),
                      child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(Icons.info_outline_rounded, size: 15, color: AppColors.warn),
                        SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'Mẹo: Trên iPhone/Android mới, hãy chọn "Địa chỉ Wi-Fi cố định" hoặc tắt "Địa chỉ riêng tư" cho mạng này để tránh đổi MAC về sau.',
                            style: TextStyle(fontSize: 11.5, color: Color(0xFFFFD699), height: 1.35),
                          ),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _startPairing,
                        icon: _busy
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.lock_open_rounded, size: 18),
                        label: const Text('Mở cửa ghép nối (3 phút)'),
                      ),
                    ),
                  ] else ...[
                    // Trạng thái đang mở cửa ghép nối + đếm ngược
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: AppColors.warn.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.warn.withValues(alpha: 0.35), width: 0.75),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.warn)),
                          const SizedBox(width: 9),
                          const Expanded(
                            child: Text(
                              'Đang mở cửa ghép nối Wi-Fi',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Color(0xFFFFD699)),
                            ),
                          ),
                          Text(
                            _formatCountdown(_remainingSeconds),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.warn,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ]),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: _remainingSeconds / _pairingDuration.inSeconds,
                            minHeight: 4,
                            color: AppColors.warn,
                            backgroundColor: Colors.white12,
                          ),
                        ),
                        const SizedBox(height: 7),
                        const Text(
                          'Hãy kết nối thiết bị mới vào Wi-Fi ngay bây giờ. Hệ thống tự quét mỗi 3 giây.',
                          style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 12),

                    if (_candidates.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.rim, width: 0.6),
                        ),
                        child: const Column(children: [
                          Icon(Icons.wifi_find_rounded, size: 28, color: AppColors.textSecondary),
                          SizedBox(height: 6),
                          Text('Chưa phát hiện thiết bị mới kết nối...', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                        ]),
                      )
                    else
                      for (final d in _candidates) ...[
                        _CandidateRow(
                          device: d,
                          approved: _approvedMacs.contains(d.mac),
                          approving: _approvingMacs.contains(d.mac),
                          onApprove: () => _approveCandidate(d),
                        ),
                        const SizedBox(height: 8),
                      ],

                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: AppColors.good, foregroundColor: Colors.black),
                        onPressed: _busy ? null : () => _stopPairing(autoLocked: false),
                        icon: _busy
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.lock_rounded, size: 18),
                        label: const Text('Hoàn tất & Khoá lại Whitelist', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ] else ...[
                  // Tab 2: Nhập MAC thủ công
                  TextField(
                    controller: _macCtrl,
                    textCapitalization: TextCapitalization.characters,
                    style: const TextStyle(fontSize: 13.5, fontFeatures: [FontFeature.tabularFigures()]),
                    onChanged: (_) => setState(() {}),
                    decoration: _inputDeco(
                      'Địa chỉ MAC',
                      hint: 'VD: AA:BB:CC:11:22:33',
                      suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (hasMacInput)
                          IconButton(
                            tooltip: 'Xoá',
                            icon: const Icon(Icons.cancel_rounded, size: 17, color: AppColors.textSecondary),
                            onPressed: () {
                              _macCtrl.clear();
                              setState(() {});
                            },
                          ),
                        IconButton(
                          tooltip: 'Dán từ Clipboard',
                          icon: const Icon(Icons.content_paste_rounded, size: 18, color: AppColors.blue),
                          onPressed: _pasteMac,
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (!hasMacInput)
                    const Text(
                      'Hỗ trợ mọi định dạng (dấu :, dấu - hoặc 12 ký tự liền nhau) — không cần mở cửa Wi-Fi.',
                      style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                    )
                  else if (parsedMac == null)
                    const Text(
                      '✗ Địa chỉ MAC chưa đủ 12 ký tự hex (0-9, A-F).',
                      style: TextStyle(fontSize: 11.5, color: AppColors.bad),
                    )
                  else
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        '✓ MAC hợp lệ: $parsedMac',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.good,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (isRandomManual)
                        const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Text(
                            '⚠️ Đây là MAC ngẫu nhiên (Private Wi-Fi Address). Nên tắt chế độ xoay MAC trên máy đó.',
                            style: TextStyle(fontSize: 11.5, color: AppColors.warn),
                          ),
                        ),
                    ]),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _nameCtrl,
                    style: const TextStyle(fontSize: 13.5),
                    decoration: _inputDeco('Tên gợi nhớ (tuỳ chọn)', hint: 'VD: iPhone khách, TV phòng ngủ'),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: FilledButton.icon(
                      onPressed: (_busy || parsedMac == null) ? null : _submitManualMac,
                      icon: _busy
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.verified_user_rounded, size: 18),
                      label: const Text('Thêm vào Whitelist'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetTabPill extends StatelessWidget {
  const _SheetTabPill({required this.icon, required this.label, required this.selected, required this.onTap});
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutBack,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.good.withValues(alpha: 0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected ? AppColors.good.withValues(alpha: 0.45) : Colors.transparent,
              width: 0.75,
            ),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 15, color: selected ? AppColors.good : AppColors.textSecondary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.good : AppColors.textSecondary,
              ),
            ),
          ]),
        ),
      );
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.numText, required this.text});
  final String numText;
  final String text;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 19,
          height: 19,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.good.withValues(alpha: 0.18)),
          child: Text(numText, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.good)),
        ),
        const SizedBox(width: 9),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, height: 1.35))),
      ]);
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({
    required this.device,
    required this.approved,
    required this.approving,
    required this.onApprove,
  });

  final DeviceItem device;
  final bool approved;
  final bool approving;
  final VoidCallback onApprove;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: approved ? AppColors.good.withValues(alpha: 0.40) : AppColors.rim,
            width: 0.75,
          ),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(
                    device.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
                if (device.isRandomizedMac) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: AppColors.warn.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Text('MAC ngẫu nhiên', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: AppColors.warn)),
                  ),
                ],
              ]),
              const SizedBox(height: 2),
              Text(
                device.ips.isNotEmpty ? '${device.ips.first} · ${device.mac}' : device.mac,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ]),
          ),
          const SizedBox(width: 8),
          if (approved)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.good.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text('✓ Đã duyệt', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.good)),
            )
          else
            FilledButton.tonal(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: approving ? null : onApprove,
              child: approving
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('+ Duyệt', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ]),
      );
}
