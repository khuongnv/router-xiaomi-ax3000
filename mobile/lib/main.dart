import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'data/api/backend_api.dart';
import 'data/models/device_models.dart';
import 'data/security/biometric_service.dart';
import 'data/storage/session_store.dart';
import 'ui/screens/biometric_lock_screen.dart';
import 'ui/screens/home_shell.dart';
import 'ui/screens/login_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MiWifiGuardApp());
}

class MiWifiGuardApp extends StatefulWidget {
  const MiWifiGuardApp({super.key});

  @override
  State<MiWifiGuardApp> createState() => _MiWifiGuardAppState();
}

class _MiWifiGuardAppState extends State<MiWifiGuardApp> with WidgetsBindingObserver {
  static const _store = SessionStore();
  static const _relockAfterSeconds = 15;

  final _biometric = BiometricService();
  BackendApi? _api;
  bool _checking = true;
  bool _locked = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restoreSession();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _api?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_api == null) return;
    if (state == AppLifecycleState.paused) {
      if (!_locked) {
        _pausedAt = DateTime.now();
      }
    } else if (state == AppLifecycleState.resumed) {
      final pausedAt = _pausedAt;
      _pausedAt = null;
      if (!_locked && pausedAt != null) {
        final elapsed = DateTime.now().difference(pausedAt).inSeconds;
        if (elapsed >= _relockAfterSeconds) {
          _maybeRelockOnResume();
        }
      }
    }
  }

  Future<void> _maybeRelockOnResume() async {
    final enabled = await _store.isBiometricLockEnabled();
    if (!enabled || !mounted || _api == null) return;
    final supported = await _biometric.isDeviceSupported();
    if (!supported || !mounted || _api == null) return;
    setState(() => _locked = true);
  }

  Future<void> _restoreSession() async {
    final saved = await _store.loadSession();
    var shouldLock = false;
    if (saved != null) {
      final enabled = await _store.isBiometricLockEnabled();
      if (enabled) {
        shouldLock = await _biometric.isDeviceSupported();
      }
    }
    if (!mounted) return;
    if (saved != null) {
      _api = BackendApi(
        serverUrl: saved.serverUrl,
        store: _store,
        initialSession: saved,
        onUnauthorized: _handleUnauthorized,
      );
    }
    setState(() {
      _locked = shouldLock;
      _checking = false;
    });
  }

  void _handleUnauthorized() {
    _api?.dispose();
    if (mounted) {
      setState(() {
        _api = null;
        _locked = false;
      });
    }
  }

  void _handleLoggedIn(BackendApi api, AuthSession session) {
    api.dispose();
    _api?.dispose();
    setState(() {
      _locked = false;
      _pausedAt = null;
      _api = BackendApi(
        serverUrl: session.serverUrl,
        store: _store,
        initialSession: session,
        onUnauthorized: _handleUnauthorized,
      );
    });
  }

  Future<void> _handleLogout() async {
    final cur = _api;
    setState(() {
      _api = null;
      _locked = false;
      _pausedAt = null;
    });
    if (cur != null) {
      await cur.logout();
      cur.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget home;
    if (_checking) {
      home = const Scaffold(body: Center(child: CircularProgressIndicator()));
    } else if (_api == null) {
      home = LoginScreen(store: _store, onLoggedIn: _handleLoggedIn);
    } else if (_locked) {
      home = BiometricLockScreen(
        biometric: _biometric,
        username: _api!.session?.username ?? 'admin',
        onUnlocked: () => setState(() {
          _locked = false;
          _pausedAt = null;
        }),
        onLogout: _handleLogout,
      );
    } else {
      home = HomeShell(
        api: _api!,
        store: _store,
        biometric: _biometric,
        onLogout: _handleLogout,
      );
    }

    return MaterialApp(
      title: 'Mi Wi-Fi Guard',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: home,
    );
  }
}
