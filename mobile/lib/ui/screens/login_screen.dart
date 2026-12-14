import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../data/api/backend_api.dart';
import '../../data/models/device_models.dart';
import '../../data/storage/session_store.dart';
import '../widgets/glass_card.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.store, required this.onLoggedIn});

  final SessionStore store;
  final void Function(BackendApi api, AuthSession session) onLoggedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static const _defaultUsername = 'admin';

  String _serverUrl = SessionStore.defaultServerUrl;
  final _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _hydrateServer();
  }

  Future<void> _hydrateServer() async {
    try {
      final url = await widget.store.loadLastServerUrl();
      if (!mounted) return;
      setState(() => _serverUrl = url);
    } catch (_) {}
  }

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_passCtrl.text.isEmpty) {
      setState(() => _error = 'Vui lòng nhập mật khẩu quản trị.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = BackendApi(serverUrl: _serverUrl, store: widget.store);
    try {
      final session = await api.login(username: _defaultUsername, password: _passCtrl.text);
      HapticFeedback.lightImpact();
      if (mounted) {
        widget.onLoggedIn(api, session);
      }
    } catch (e) {
      api.dispose();
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Giữ lâu vào logo nếu cần đổi địa chỉ Server (ẩn hoàn toàn khỏi giao diện thường).
  Future<void> _editServerOverride() async {
    HapticFeedback.mediumImpact();
    final ctrl = TextEditingController(text: _serverUrl);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Địa chỉ máy chủ', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: 'Server URL (HTTPS)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Áp dụng')),
        ],
      ),
    );
    final next = BackendApi.normalizeServerUrl(ctrl.text);
    ctrl.dispose();
    if (saved == true && mounted) {
      setState(() => _serverUrl = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: GestureDetector(
                      onLongPress: _editServerOverride,
                      child: Container(
                        width: 112,
                        height: 112,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 0.75),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.accent.withValues(alpha: 0.28),
                              blurRadius: 34,
                              spreadRadius: 2,
                              offset: const Offset(0, 12),
                            ),
                            BoxShadow(
                              color: AppColors.blue.withValues(alpha: 0.2),
                              blurRadius: 28,
                              offset: const Offset(0, -6),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(27),
                          child: Image.asset(
                            'assets/images/app_icon.png',
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'Mi Wi-Fi Guard',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -0.6),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Quản lý Wi-Fi AX3000 từ xa • Face ID & HTTPS',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 28),
                  GlassCard(
                    padding: const EdgeInsets.all(18),
                    margin: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _passCtrl,
                          obscureText: _obscure,
                          autofocus: true,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: 'Mật khẩu quản trị',
                            prefixIcon: const Icon(Icons.lock_outline_rounded, size: 19),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                                size: 19,
                              ),
                              onPressed: () => setState(() => _obscure = !_obscure),
                            ),
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: AppColors.bad, fontSize: 12.5),
                          ),
                        ],
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 48,
                          child: FilledButton(
                            onPressed: _loading ? null : _submit,
                            child: _loading
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Text('Đăng nhập'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Text(
                    'Tự động kết nối HTTPS • Không cần VPN • Zero Ads',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Color(0xFF636366)),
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
