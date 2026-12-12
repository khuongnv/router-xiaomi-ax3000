import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../data/router/router_api.dart';
import '../../data/storage/credentials_store.dart';
import '../widgets/feedback.dart';
import 'home_shell.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.autoLogin = true});
  final bool autoLogin;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _store = const CredentialsStore();
  final _host = TextEditingController(text: RouterApi.defaultHost);
  final _pwd = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final c = await _store.load();
    if (!mounted) return;
    _host.text = c.host;
    _pwd.text = c.password;
    if (widget.autoLogin && c.password.isNotEmpty) _login();
  }

  @override
  void dispose() {
    _host.dispose();
    _pwd.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    final api = RouterApi(_host.text, _pwd.text);
    try {
      await api.login();
      await _store.save(api.host, _pwd.text);
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => HomeShell(api: api)));
    } catch (e) {
      api.dispose();
      if (mounted) setState(() => _err = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: AutofillGroup(
              child: Column(children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [BoxShadow(color: AppColors.accent.withValues(alpha: 0.35), blurRadius: 40)],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Image.asset('assets/images/app_icon.png', fit: BoxFit.cover),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('Mi Router', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.6)),
                const Text('Xiaomi AX3000', style: TextStyle(color: AppColors.textSecondary)),
                const SizedBox(height: 32),
                TextField(
                  controller: _host,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: 'Địa chỉ router', prefixIcon: Icon(Icons.lan_outlined)),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pwd,
                  obscureText: _obscure,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: 'Mật khẩu quản trị',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  onSubmitted: (_) => _login(),
                ),
                if (_err != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_err!, style: const TextStyle(color: AppColors.bad)),
                  ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: _busy ? null : _login,
                    child: _busy
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                        : const Text('Đăng nhập'),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Điện thoại cần kết nối WiFi/LAN của router',
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
              ]),
            ),
          ),
        ),
      );
}
