import 'package:flutter/material.dart';

import '../../data/api/backend_api.dart';
import '../../data/security/biometric_service.dart';
import '../../data/storage/session_store.dart';
import '../widgets/floating_glass_nav_bar.dart';
import 'devices_screen.dart';
import 'wifi_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.api,
    required this.store,
    required this.biometric,
    required this.onLogout,
  });

  final BackendApi api;
  final SessionStore store;
  final BiometricService biometric;
  final VoidCallback onLogout;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _tabs = [
    NavTabItem(label: 'Thiết bị', icon: Icons.devices_outlined, activeIcon: Icons.devices_rounded),
    NavTabItem(label: 'Wi-Fi', icon: Icons.wifi_outlined, activeIcon: Icons.wifi_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: _index,
        children: [
          DevicesScreen(
            api: widget.api,
            store: widget.store,
            biometric: widget.biometric,
            onLogout: widget.onLogout,
          ),
          WifiScreen(api: widget.api),
        ],
      ),
      bottomNavigationBar: FloatingGlassNavBar(
        items: _tabs,
        currentIndex: _index,
        onTap: (i) => setState(() => _index = i),
      ),
    );
  }
}
