import 'package:flutter/material.dart';

import '../../data/api/backend_api.dart';
import '../../data/security/biometric_service.dart';
import '../../data/storage/session_store.dart';
import '../../data/update/update_service.dart';
import '../widgets/feedback.dart';
import '../widgets/floating_glass_nav_bar.dart';
import '../widgets/update_sheet.dart';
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
  final _updater = const UpdateService();
  int _index = 0;
  String _appVersion = '';
  AppRelease? _availableUpdate;
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _initUpdateCheck();
  }

  Future<void> _initUpdateCheck() async {
    try {
      final v = await _updater.currentVersion();
      if (mounted) setState(() => _appVersion = v);
    } catch (_) {}
    await _checkAppUpdate(silent: true);
  }

  Future<void> _checkAppUpdate({required bool silent}) async {
    if (_checkingUpdate) return;
    if (mounted) setState(() => _checkingUpdate = true);
    try {
      final rel = await _updater.checkForUpdate();
      if (!mounted) return;
      setState(() => _availableUpdate = rel);
      if (!silent) {
        if (rel != null) {
          await showAppUpdateSheet(
            context,
            updater: _updater,
            currentVersion: _appVersion.isEmpty ? '2.0.0' : _appVersion,
            release: rel,
          );
        } else {
          showMessage(
            context,
            'Bạn đang dùng phiên bản mới nhất (${_appVersion.isEmpty ? 'v2.0.0' : 'v$_appVersion'}).',
          );
        }
      }
    } catch (e) {
      if (!silent && mounted) {
        showMessage(context, 'Không kiểm tra được cập nhật: $e');
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      const NavTabItem(
        label: 'Thiết bị',
        icon: Icons.devices_outlined,
        activeIcon: Icons.devices_rounded,
      ),
      NavTabItem(
        label: 'Wi-Fi',
        icon: Icons.wifi_outlined,
        activeIcon: Icons.wifi_rounded,
        showBadge: _availableUpdate != null,
      ),
    ];

    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: _index,
        children: [
          DevicesScreen(api: widget.api),
          WifiScreen(
            api: widget.api,
            store: widget.store,
            biometric: widget.biometric,
            onLogout: widget.onLogout,
            updater: _updater,
            appVersion: _appVersion,
            availableUpdate: _availableUpdate,
            checkingUpdate: _checkingUpdate,
            onCheckUpdate: () => _checkAppUpdate(silent: false),
          ),
        ],
      ),
      bottomNavigationBar: FloatingGlassNavBar(
        items: tabs,
        currentIndex: _index,
        onTap: (i) => setState(() => _index = i),
      ),
    );
  }
}
