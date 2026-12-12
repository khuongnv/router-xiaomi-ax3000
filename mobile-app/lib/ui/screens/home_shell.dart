import 'package:flutter/material.dart';

import '../../data/router/router_api.dart';
import '../../data/storage/credentials_store.dart';
import '../widgets/floating_glass_nav_bar.dart';
import 'dashboard_screen.dart';
import 'devices_screen.dart';
import 'login_screen.dart';
import 'system_screen.dart';
import 'wifi_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.api});
  final RouterApi api;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _idx = 0;

  static const _items = [
    GlassNavItem(Icons.speed_rounded, 'Tổng quan'),
    GlassNavItem(Icons.devices_rounded, 'Thiết bị'),
    GlassNavItem(Icons.wifi_rounded, 'WiFi'),
    GlassNavItem(Icons.tune_rounded, 'Hệ thống'),
  ];

  Future<void> _logout() async {
    await const CredentialsStore().clearPassword();
    widget.api.dispose();
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginScreen(autoLogin: false)));
  }

  @override
  Widget build(BuildContext context) {
    final api = widget.api;
    // Chỉ dựng tab đang mở để Dashboard không polling ngầm khi ở tab khác.
    final page = switch (_idx) {
      0 => DashboardScreen(api: api),
      1 => DevicesScreen(api: api),
      2 => WifiScreen(api: api),
      _ => SystemScreen(api: api, onLogout: _logout),
    };
    return Scaffold(
      extendBody: true,
      appBar: AppBar(
        title: Text(_items[_idx].label),
        actions: [IconButton(tooltip: 'Đăng xuất', icon: const Icon(Icons.logout_rounded), onPressed: _logout)],
      ),
      body: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: KeyedSubtree(key: ValueKey(_idx), child: page)),
      bottomNavigationBar: FloatingGlassNavBar(items: _items, index: _idx, onChanged: (i) => setState(() => _idx = i)),
    );
  }
}
