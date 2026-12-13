import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/device_models.dart';

class SessionStore {
  const SessionStore();

  static const defaultServerUrl = 'https://khuongnv-m1pro.tail658f00.ts.net';
  static const _kServerUrl = 'mwg_server_url_v2';
  static const _kUsername = 'mwg_username';
  static const _kBiometricEnabled = 'mwg_biometric_enabled';
  static const _kAccessToken = 'mwg_access_token';
  static const _kRefreshToken = 'mwg_refresh_token';

  static const _secure = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  Future<String> loadLastServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kServerUrl) ?? defaultServerUrl;
  }

  Future<String> loadLastUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kUsername) ?? 'admin';
  }

  Future<bool> isBiometricLockEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kBiometricEnabled) ?? true;
  }

  Future<void> setBiometricLockEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kBiometricEnabled, enabled);
  }

  Future<AuthSession?> loadSession() async {
    final prefs = await SharedPreferences.getInstance();
    final serverUrl = prefs.getString(_kServerUrl) ?? defaultServerUrl;
    final username = prefs.getString(_kUsername);
    final accessToken = await _secure.read(key: _kAccessToken);
    final refreshToken = await _secure.read(key: _kRefreshToken);
    if (username == null || accessToken == null || refreshToken == null || refreshToken.isEmpty) {
      return null;
    }
    return AuthSession(
      serverUrl: serverUrl,
      username: username,
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
  }

  Future<void> saveSession(AuthSession session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kServerUrl, session.serverUrl);
    await prefs.setString(_kUsername, session.username);
    await _secure.write(key: _kAccessToken, value: session.accessToken);
    await _secure.write(key: _kRefreshToken, value: session.refreshToken);
  }

  Future<void> clearTokens() async {
    await _secure.delete(key: _kAccessToken);
    await _secure.delete(key: _kRefreshToken);
  }
}
