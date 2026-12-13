import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

class BiometricService {
  BiometricService({LocalAuthentication? auth}) : _auth = auth ?? LocalAuthentication();
  final LocalAuthentication _auth;

  Future<bool> isDeviceSupported() async {
    try {
      final supported = await _auth.isDeviceSupported();
      final canCheck = await _auth.canCheckBiometrics;
      return supported || canCheck;
    } catch (_) {
      return false;
    }
  }

  Future<String> getLabel() async {
    try {
      final types = await _auth.getAvailableBiometrics();
      if (types.contains(BiometricType.face)) return 'Face ID';
      if (types.contains(BiometricType.fingerprint) || types.contains(BiometricType.strong)) {
        return 'Vân tay';
      }
    } catch (_) {}
    return 'Sinh trắc học';
  }

  Future<bool> authenticate({String reason = 'Xác thực để mở khóa Mi Wi-Fi Guard'}) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
          useErrorDialogs: true,
        ),
      );
      if (ok) {
        HapticFeedback.lightImpact();
      }
      return ok;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
