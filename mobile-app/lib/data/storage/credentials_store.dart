import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../router/router_api.dart';

typedef Credentials = ({String host, String password});

/// Lưu địa chỉ router (SharedPreferences) và mật khẩu (Keychain / Keystore).
class CredentialsStore {
  const CredentialsStore();

  static const _kHost = 'host';
  static const _kPwd = 'pwd';
  static const _secure = FlutterSecureStorage();

  Future<Credentials> load() async {
    final prefs = await SharedPreferences.getInstance();
    final host = prefs.getString(_kHost) ?? RouterApi.defaultHost;
    var pwd = await _secure.read(key: _kPwd);

    // Migrate: bản cũ lưu mật khẩu dạng plain text trong SharedPreferences.
    final legacy = prefs.getString(_kPwd);
    if (legacy != null) {
      if (pwd == null || pwd.isEmpty) {
        pwd = legacy;
        await _secure.write(key: _kPwd, value: legacy);
      }
      await prefs.remove(_kPwd);
    }
    return (host: host, password: pwd ?? '');
  }

  Future<void> save(String host, String password) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kHost, host);
    await _secure.write(key: _kPwd, value: password);
  }

  Future<void> clearPassword() => _secure.delete(key: _kPwd);
}
