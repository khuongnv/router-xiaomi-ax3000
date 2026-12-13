import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../data/security/biometric_service.dart';
import '../widgets/glass_card.dart';

class BiometricLockScreen extends StatefulWidget {
  const BiometricLockScreen({
    super.key,
    required this.biometric,
    required this.username,
    required this.onUnlocked,
    required this.onLogout,
  });

  final BiometricService biometric;
  final String username;
  final VoidCallback onUnlocked;
  final VoidCallback onLogout;

  @override
  State<BiometricLockScreen> createState() => _BiometricLockScreenState();
}

class _BiometricLockScreenState extends State<BiometricLockScreen> {
  String _label = 'Face ID / Vân tay';
  bool _authenticating = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    _initAndPrompt();
  }

  Future<void> _initAndPrompt() async {
    final lbl = await widget.biometric.getLabel();
    if (!mounted) return;
    setState(() => _label = lbl);
    await _triggerAuth();
  }

  Future<void> _triggerAuth() async {
    if (_authenticating) return;
    setState(() {
      _authenticating = true;
      _statusMsg = null;
    });
    final ok = await widget.biometric.authenticate(reason: 'Mở khóa Mi Wi-Fi Guard bằng $_label');
    if (!mounted) return;
    setState(() => _authenticating = false);
    if (ok) {
      widget.onUnlocked();
    } else {
      setState(() => _statusMsg = 'Xác thực chưa thành công. Chạm nút bên dưới để thử lại.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFace = _label.toLowerCase().contains('face');
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.accent.withValues(alpha: 0.35),
                          blurRadius: 28,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Image.asset(
                        'assets/images/app_icon.png',
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Mi Wi-Fi Guard',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.4),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Đã khóa cho tài khoản ${widget.username}',
                    style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 24),
                  GlassCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed: _authenticating ? null : _triggerAuth,
                          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                          icon: Icon(isFace ? Icons.face_rounded : Icons.fingerprint_rounded),
                          label: Text(_authenticating ? 'Đang xác thực...' : 'Mở khóa bằng $_label'),
                        ),
                        if (_statusMsg != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _statusMsg!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12.5, color: AppColors.warn),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: widget.onLogout,
                    child: const Text(
                      'Đăng xuất để dùng mật khẩu',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
