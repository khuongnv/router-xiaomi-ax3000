import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/api/backend_api.dart';
import '../../data/models/device_models.dart';
import '../../data/security/biometric_service.dart';
import '../../data/storage/session_store.dart';
import '../../data/update/update_service.dart';
import '../widgets/feedback.dart';
import '../widgets/floating_glass_nav_bar.dart';
import '../widgets/glass_card.dart';
import '../widgets/update_sheet.dart';

class WifiScreen extends StatefulWidget {
  const WifiScreen({
    super.key,
    required this.api,
    required this.store,
    required this.biometric,
    required this.onLogout,
    required this.updater,
    required this.appVersion,
    required this.availableUpdate,
    required this.checkingUpdate,
    required this.onCheckUpdate,
  });

  final BackendApi api;
  final SessionStore store;
  final BiometricService biometric;
  final VoidCallback onLogout;
  final UpdateService updater;
  final String appVersion;
  final AppRelease? availableUpdate;
  final bool checkingUpdate;
  final Future<void> Function() onCheckUpdate;

  @override
  State<WifiScreen> createState() => _WifiScreenState();
}

class _WifiScreenState extends State<WifiScreen> {
  WifiInfo? _wifi;
  bool _loading = true;
  bool _refreshing = false;
  String? _error;

  int _qrBandIndex = 0;
  bool _showHeroPwd = false;
  String? _expandedIfname;

  bool _biometricSupported = false;
  bool _biometricEnabled = true;
  String _biometricLabel = 'Face ID / Vân tay';

  @override
  void initState() {
    super.initState();
    _initBiometricState();
    _load();
  }

  Future<void> _initBiometricState() async {
    final supported = await widget.biometric.isDeviceSupported();
    final enabled = await widget.store.isBiometricLockEnabled();
    final label = await widget.biometric.getLabel();
    if (!mounted) return;
    setState(() {
      _biometricSupported = supported;
      _biometricEnabled = enabled;
      _biometricLabel = label;
    });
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

  Future<void> _toggleBiometric(bool next) async {
    if (!_biometricSupported) {
      showMessage(context, 'Thiết bị này chưa cài đặt Face ID / Vân tay / Mã PIN.');
      return;
    }
    HapticFeedback.selectionClick();
    if (next) {
      final ok = await widget.biometric.authenticate(reason: 'Xác nhận bật khóa $_biometricLabel');
      if (!ok || !mounted) return;
    }
    await widget.store.setBiometricLockEnabled(next);
    if (!mounted) return;
    setState(() => _biometricEnabled = next);
    showMessage(context, next ? 'Đã bật khóa $_biometricLabel.' : 'Đã tắt khóa $_biometricLabel.');
  }

  Future<void> _openChangePasswordSheet() async {
    HapticFeedback.selectionClick();
    final curCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    var obscureCur = true;
    var obscureNew = true;
    var saving = false;
    String? err;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
            decoration: const BoxDecoration(
              color: Color(0xFF141416),
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              border: Border(top: BorderSide(color: AppColors.rim, width: 0.75)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(color: AppColors.rim, borderRadius: BorderRadius.circular(99)),
                  ),
                ),
                const Text('Đổi mật khẩu quản trị', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                  'Tài khoản: ${widget.api.session?.username ?? 'admin'}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: curCtrl,
                  obscureText: obscureCur,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Mật khẩu hiện tại',
                    prefixIcon: const Icon(Icons.lock_outline_rounded, size: 19),
                    suffixIcon: IconButton(
                      icon: Icon(obscureCur ? Icons.visibility_rounded : Icons.visibility_off_rounded, size: 19),
                      onPressed: () => setSheetState(() => obscureCur = !obscureCur),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newCtrl,
                  obscureText: obscureNew,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Mật khẩu mới (tối thiểu 6 số)',
                    prefixIcon: const Icon(Icons.key_rounded, size: 19),
                    suffixIcon: IconButton(
                      icon: Icon(obscureNew ? Icons.visibility_rounded : Icons.visibility_off_rounded, size: 19),
                      onPressed: () => setSheetState(() => obscureNew = !obscureNew),
                    ),
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 10),
                  Text(err!, style: const TextStyle(fontSize: 12.5, color: AppColors.bad)),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13)),
                  onPressed: saving
                      ? null
                      : () async {
                          if (newCtrl.text.length < 6) {
                            setSheetState(() => err = 'Mật khẩu mới cần ít nhất 6 ký tự.');
                            return;
                          }
                          setSheetState(() {
                            saving = true;
                            err = null;
                          });
                          try {
                            final msg = await widget.api.changePassword(curCtrl.text, newCtrl.text);
                            HapticFeedback.lightImpact();
                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                            }
                            if (mounted) {
                              showMessage(context, msg);
                            }
                          } catch (e) {
                            setSheetState(() {
                              saving = false;
                              err = e.toString();
                            });
                          }
                        },
                  child: Text(saving ? 'Đang cập nhật...' : 'Lưu mật khẩu mới'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    curCtrl.dispose();
    newCtrl.dispose();
  }

  Future<void> _handleUpdateTap() async {
    HapticFeedback.selectionClick();
    if (widget.availableUpdate != null) {
      await showAppUpdateSheet(
        context,
        updater: widget.updater,
        currentVersion: widget.appVersion.isEmpty ? '2.0.0' : widget.appVersion,
        release: widget.availableUpdate!,
      );
    } else {
      await widget.onCheckUpdate();
    }
  }

  Future<void> _handleLogoutTap() async {
    HapticFeedback.selectionClick();
    final ok = await confirmAction(
      context,
      title: 'Đăng xuất tài khoản?',
      message: 'Bạn sẽ cần nhập lại mật khẩu cho phiên đăng nhập tiếp theo.',
      confirmLabel: 'Đăng xuất',
      destructive: true,
    );
    if (ok && mounted) widget.onLogout();
  }

  void _openFullscreenQr(WifiBand band) {
    HapticFeedback.lightImpact();
    final payload = buildWifiQrPayload(
      ssid: band.ssid,
      password: band.password,
      encryption: band.encryption,
      hidden: band.hidden,
    );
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
                (_wifi?.bsd == true) ? 'Wi-Fi 2.4G / 5G' : band.bandLabel,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.accent),
              ),
              const SizedBox(height: 4),
              Text(
                band.ssid,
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
                  data: payload,
                  version: QrVersions.auto,
                  size: 236,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Mở Camera điện thoại quét mã để vào Wi-Fi nhanh',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (band.password.isNotEmpty) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: band.password));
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

  Widget _sectionLabel(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
        child: Text(
          text.toUpperCase(),
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.7,
            color: AppColors.textSecondary,
          ),
        ),
      );

  Widget _buildHeroQrCard(List<WifiBand> bands) {
    final activeBands = bands.where((b) => b.isOn && b.ssid.isNotEmpty).toList();
    if (activeBands.isEmpty) return const SizedBox.shrink();

    final isShared = (_wifi?.bsd ?? false) &&
        activeBands.length > 1 &&
        activeBands.every((b) => b.ssid == activeBands.first.ssid && b.password == activeBands.first.password);
    final qrBands = isShared ? [activeBands.first] : activeBands;
    final selected = qrBands[_qrBandIndex.clamp(0, qrBands.length - 1)];
    final payload = buildWifiQrPayload(
      ssid: selected.ssid,
      password: selected.password,
      encryption: selected.encryption,
      hidden: selected.hidden,
    );

    return GlassCard(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (qrBands.length > 1) ...[
            Row(
              children: [
                for (var i = 0; i < qrBands.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _qrBandIndex = i);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        decoration: BoxDecoration(
                          color: _qrBandIndex == i ? AppColors.pill : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _qrBandIndex == i ? Colors.white.withValues(alpha: 0.16) : AppColors.rim,
                            width: 0.75,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          qrBands[i].bandLabel,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: _qrBandIndex == i ? FontWeight.w700 : FontWeight.w500,
                            color: _qrBandIndex == i ? AppColors.textPrimary : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              GestureDetector(
                onTap: () => _openFullscreenQr(selected),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: QrImageView(
                    data: payload,
                    version: QrVersions.auto,
                    size: 108,
                    backgroundColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isShared ? 'CHIA SẺ WI-FI (2.4G & 5G)' : selected.bandLabel.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: AppColors.accent,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      selected.ssid,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                    if (selected.password.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      GestureDetector(
                        onTap: () => setState(() => _showHeroPwd = !_showHeroPwd),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                _showHeroPwd ? selected.password : '•' * selected.password.length.clamp(6, 12),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              _showHeroPwd ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                              size: 15,
                              color: AppColors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _miniGlassBtn(
                            icon: Icons.fullscreen_rounded,
                            label: 'Phóng to',
                            onTap: () => _openFullscreenQr(selected),
                          ),
                        ),
                        if (selected.password.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: _miniGlassBtn(
                              icon: Icons.copy_rounded,
                              label: 'Copy MK',
                              onTap: () {
                                Clipboard.setData(ClipboardData(text: selected.password));
                                HapticFeedback.lightImpact();
                                showMessage(context, 'Đã sao chép mật khẩu Wi-Fi.');
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniGlassBtn({required IconData icon, required String label, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 34,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.rim, width: 0.75),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: AppColors.textPrimary),
            const SizedBox(width: 5),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _settingsRow({
    required IconData icon,
    required Color iconBg,
    required String title,
    String? subtitle,
    Color? titleColor,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconBg.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: iconBg.withValues(alpha: 0.35), width: 0.75),
            ),
            child: Icon(icon, size: 18, color: iconBg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: titleColor ?? AppColors.textPrimary,
                  ),
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing,
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: row,
    );
  }

  Widget _hairline() => const Divider(height: 1, thickness: 0.6, indent: 60, color: Color(0x1EFFFFFF));

  @override
  Widget build(BuildContext context) {
    final bands = _wifi?.bands ?? const <WifiBand>[];
    final isFace = _biometricLabel.toLowerCase().contains('face');
    final serverHost = Uri.tryParse(widget.api.serverUrl)?.host ?? widget.api.serverUrl;
    final rel = widget.availableUpdate;
    final verDisplay = widget.appVersion.isEmpty ? '2.0.0' : widget.appVersion;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.accent,
          onRefresh: () => _load(silent: true),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            children: [
              // Clean Apple Header
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Wi-Fi',
                      style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.6),
                    ),
                  ),
                  if (_wifi?.bsd == true)
                    Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.blue.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.blue.withValues(alpha: 0.4), width: 0.75),
                      ),
                      child: const Text(
                        'Gộp 2.4G/5G',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.blue),
                      ),
                    ),
                  GestureDetector(
                    onTap: _refreshing ? null : () => _load(),
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: AppColors.glass,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.rim, width: 0.75),
                      ),
                      alignment: Alignment.center,
                      child: _refreshing
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.refresh_rounded, size: 19, color: AppColors.textPrimary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Section 1: Hero Wi-Fi QR Share
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null && _wifi == null)
                GlassCard(
                  borderColor: AppColors.bad.withValues(alpha: 0.45),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(_error!, style: const TextStyle(color: AppColors.bad, fontSize: 13)),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: () => _load(), child: const Text('Thử lại')),
                    ],
                  ),
                )
              else ...[
                _buildHeroQrCard(bands),

                // Section 2: Band Settings (Grouped Apple Settings card, tap to expand editor)
                if (bands.isNotEmpty) ...[
                  _sectionLabel('Cấu hình băng tần'),
                  GlassCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    margin: const EdgeInsets.only(bottom: 4),
                    child: Column(
                      children: [
                        for (var i = 0; i < bands.length; i++) ...[
                          if (i > 0) _hairline(),
                          _BandSettingsItem(
                            key: ValueKey('${bands[i].ifname}_${bands[i].ssid}_${bands[i].password}_${bands[i].isOn}_${bands[i].channel}_${bands[i].txpwr}_${bands[i].hidden}'),
                            api: widget.api,
                            band: bands[i],
                            expanded: _expandedIfname == bands[i].ifname,
                            onToggleExpand: () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _expandedIfname = _expandedIfname == bands[i].ifname ? null : bands[i].ifname;
                              });
                            },
                            onSaved: () => _load(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],

              // Section 3: Security, Password, OTA Update & Account (Grouped Apple Liquid Glass Card)
              _sectionLabel('Bảo mật & Ứng dụng'),
              GlassCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                margin: const EdgeInsets.only(bottom: 10),
                child: Column(
                  children: [
                    _settingsRow(
                      icon: isFace ? Icons.face_rounded : Icons.fingerprint_rounded,
                      iconBg: AppColors.good,
                      title: 'Khóa $_biometricLabel',
                      subtitle: _biometricSupported
                          ? 'Tự khóa khi mở app & rời nền ≥ 15 giây'
                          : 'Thiết bị chưa bật khóa sinh trắc học',
                      trailing: CupertinoSwitch(
                        value: _biometricSupported && _biometricEnabled,
                        activeTrackColor: AppColors.good,
                        onChanged: _biometricSupported ? _toggleBiometric : null,
                      ),
                    ),
                    _hairline(),
                    _settingsRow(
                      icon: Icons.password_rounded,
                      iconBg: AppColors.blue,
                      title: 'Đổi mật khẩu quản trị',
                      subtitle: 'Tài khoản: ${widget.api.session?.username ?? 'admin'}',
                      trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary, size: 20),
                      onTap: _openChangePasswordSheet,
                    ),
                    _hairline(),
                    _settingsRow(
                      icon: Icons.system_update_rounded,
                      iconBg: AppColors.accent,
                      title: rel != null ? 'Có bản mới v${rel.version}' : 'Cập nhật ứng dụng',
                      titleColor: rel != null ? AppColors.accent : AppColors.textPrimary,
                      subtitle: widget.checkingUpdate
                          ? 'Đang kiểm tra GitHub Releases...'
                          : 'Hiện tại v$verDisplay • GitHub Releases',
                      trailing: widget.checkingUpdate
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : (rel != null
                              ? Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: AppColors.accent,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: const Text(
                                    'Cập nhật',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                                  ),
                                )
                              : const Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary, size: 20)),
                      onTap: widget.checkingUpdate ? null : _handleUpdateTap,
                    ),
                    _hairline(),
                    _settingsRow(
                      icon: Icons.logout_rounded,
                      iconBg: AppColors.bad,
                      title: 'Đăng xuất',
                      titleColor: AppColors.bad,
                      subtitle: serverHost,
                      trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary, size: 20),
                      onTap: _handleLogoutTap,
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Mi Wi-Fi Guard v$verDisplay • Zero Ads',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF636366)),
                ),
              ),
              kDockSpacer,
            ],
          ),
        ),
      ),
    );
  }
}

class _BandSettingsItem extends StatefulWidget {
  const _BandSettingsItem({
    super.key,
    required this.api,
    required this.band,
    required this.expanded,
    required this.onToggleExpand,
    required this.onSaved,
  });

  final BackendApi api;
  final WifiBand band;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final VoidCallback onSaved;

  @override
  State<_BandSettingsItem> createState() => _BandSettingsItemState();
}

class _BandSettingsItemState extends State<_BandSettingsItem> {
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
      message: 'Router sẽ khởi động lại sóng Wi-Fi trong khoảng 10–20 giây.',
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
    final is5g = widget.band.ifname == 'wl0';
    final tint = _isOn ? (is5g ? AppColors.blue : AppColors.accent) : AppColors.textSecondary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: widget.onToggleExpand,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: tint.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: tint.withValues(alpha: 0.35), width: 0.75),
                  ),
                  child: Icon(_isOn ? Icons.wifi_rounded : Icons.wifi_off_rounded, size: 18, color: tint),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.band.bandLabel, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(
                        _isOn ? (widget.band.ssid.isEmpty ? 'Đang phát sóng' : widget.band.ssid) : 'Đang tắt phát sóng',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                AnimatedRotation(
                  turns: widget.expanded ? 0.5 : 0.0,
                  duration: const Duration(milliseconds: 220),
                  child: const Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.textSecondary, size: 22),
                ),
              ],
            ),
          ),
        ),
        AnimatedCrossFade(
          duration: const Duration(milliseconds: 240),
          crossFadeState: widget.expanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
          firstChild: const SizedBox.shrink(),
          secondChild: Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141416),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.rim, width: 0.75),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Phát sóng băng tần này', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
                      ),
                      CupertinoSwitch(
                        value: _isOn,
                        activeTrackColor: AppColors.accent,
                        onChanged: (v) {
                          HapticFeedback.selectionClick();
                          setState(() => _isOn = v);
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _ssidCtrl,
                  enabled: _isOn,
                  decoration: const InputDecoration(
                    labelText: 'Tên Wi-Fi (SSID)',
                    prefixIcon: Icon(Icons.router_outlined, size: 18),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _pwdCtrl,
                  enabled: _isOn,
                  obscureText: !_showPwd,
                  decoration: InputDecoration(
                    labelText: 'Mật khẩu Wi-Fi',
                    prefixIcon: const Icon(Icons.key_rounded, size: 18),
                    suffixIcon: IconButton(
                      icon: Icon(_showPwd ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 18),
                      onPressed: () => setState(() => _showPwd = !_showPwd),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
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
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141416),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.rim, width: 0.75),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Ẩn tên mạng Wi-Fi (Hidden)', style: TextStyle(fontSize: 13.5)),
                      ),
                      CupertinoSwitch(
                        value: _hidden,
                        activeTrackColor: AppColors.accent,
                        onChanged: _isOn ? (v) => setState(() => _hidden = v) : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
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
          ),
        ),
      ],
    );
  }
}
