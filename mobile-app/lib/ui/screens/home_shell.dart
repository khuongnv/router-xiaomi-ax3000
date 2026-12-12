import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/router/router_api.dart';
import '../../data/storage/credentials_store.dart';
import '../../data/update/update_service.dart';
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
  AppRelease? _availableUpdate;

  @override
  void initState() {
    super.initState();
    unawaited(_silentCheckUpdate());
  }

  Future<void> _silentCheckUpdate() async {
    try {
      final rel = await const UpdateService().checkForUpdate();
      if (mounted && rel != null) {
        setState(() => _availableUpdate = rel);
      }
    } catch (_) {
      // Mất mạng Internet (chỉ có LAN router) -> bỏ qua nhẹ nhàng.
    }
  }

  Future<void> _logout() async {
    await const CredentialsStore().clearPassword();
    widget.api.dispose();
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginScreen(autoLogin: false)));
  }

  @override
  Widget build(BuildContext context) {
    final api = widget.api;
    final items = [
      const GlassNavItem(Icons.speed_rounded, 'Tổng quan'),
      const GlassNavItem(Icons.devices_rounded, 'Thiết bị'),
      const GlassNavItem(Icons.wifi_rounded, 'WiFi'),
      GlassNavItem(Icons.tune_rounded, 'Hệ thống', showBadge: _availableUpdate != null),
    ];
    // Chỉ dựng tab đang mở để Dashboard không polling ngầm khi ở tab khác.
    final page = switch (_idx) {
      0 => DashboardScreen(api: api),
      1 => DevicesScreen(api: api, onOpenSystem: () => setState(() => _idx = 3)),
      2 => WifiScreen(api: api),
      _ => SystemScreen(
          api: api,
          onLogout: _logout,
          initialRelease: _availableUpdate,
          onReleaseChanged: (rel) {
            if (mounted) setState(() => _availableUpdate = rel);
          },
        ),
    };
    return Scaffold(
      extendBody: true,
      appBar: AppBar(
        title: Text(items[_idx].label),
        actions: [IconButton(tooltip: 'Đăng xuất', icon: const Icon(Icons.logout_rounded), onPressed: _logout)],
      ),
      body: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: KeyedSubtree(key: ValueKey(_idx), child: page)),
      bottomNavigationBar: FloatingGlassNavBar(items: items, index: _idx, onChanged: (i) => setState(() => _idx = i)),
    );
  }
}
