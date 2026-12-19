import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

class SecurityService {
  SecurityService._();
  static final SecurityService instance = SecurityService._();

  static const String _pinHashKey = 'kaza_pin_sha256_hash';
  static const String _pinSaltKey = 'kaza_pin_salt';
  static const String _failedAttemptsKey = 'kaza_pin_failed_attempts';
  static const String _lockedUntilKey = 'kaza_pin_locked_until_ms';
  static const int maxAttemptsBeforeLockout = 5;

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  final LocalAuthentication _localAuth = LocalAuthentication();
  final Random _csprng = Random.secure();

  String _generateSalt() {
    final bytes = List<int>.generate(16, (_) => _csprng.nextInt(256));
    return base64UrlEncode(bytes);
  }

  String _hashPin(String pin, String salt) {
    final bytes = utf8.encode('$salt:$pin');
    return sha256.convert(bytes).toString();
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<bool> hasPin() async {
    final stored = await _secureStorage.read(key: _pinHashKey);
    return stored != null && stored.isNotEmpty;
  }

  Future<int> remainingLockoutSeconds() async {
    final raw = await _secureStorage.read(key: _lockedUntilKey);
    final lockedUntilMs = int.tryParse(raw ?? '') ?? 0;
    final diffMs = lockedUntilMs - DateTime.now().millisecondsSinceEpoch;
    return diffMs > 0 ? (diffMs / 1000).ceil() : 0;
  }

  Future<void> setPin(String pin) async {
    final salt = _generateSalt();
    await _secureStorage.write(key: _pinSaltKey, value: salt);
    await _secureStorage.write(key: _pinHashKey, value: _hashPin(pin, salt));
    await _secureStorage.delete(key: _failedAttemptsKey);
    await _secureStorage.delete(key: _lockedUntilKey);
  }

  Future<void> clearPin() async {
    await _secureStorage.delete(key: _pinSaltKey);
    await _secureStorage.delete(key: _pinHashKey);
    await _secureStorage.delete(key: _failedAttemptsKey);
    await _secureStorage.delete(key: _lockedUntilKey);
  }

  Future<bool> verifyPin(String pin) async {
    if (await remainingLockoutSeconds() > 0) return false;
    final salt = await _secureStorage.read(key: _pinSaltKey);
    final storedHash = await _secureStorage.read(key: _pinHashKey);
    if (salt == null || storedHash == null) return false;

    final matches = _constantTimeEquals(_hashPin(pin, salt), storedHash);
    if (matches) {
      await _secureStorage.delete(key: _failedAttemptsKey);
      await _secureStorage.delete(key: _lockedUntilKey);
      return true;
    }

    final rawAttempts = await _secureStorage.read(key: _failedAttemptsKey);
    final nextAttempts = (int.tryParse(rawAttempts ?? '') ?? 0) + 1;
    await _secureStorage.write(key: _failedAttemptsKey, value: '$nextAttempts');

    if (nextAttempts >= maxAttemptsBeforeLockout) {
      final exponent = (nextAttempts - maxAttemptsBeforeLockout).clamp(0, 6);
      final lockDurationMs = 30000 * (1 << exponent);
      final untilMs = DateTime.now().millisecondsSinceEpoch + lockDurationMs;
      await _secureStorage.write(key: _lockedUntilKey, value: '$untilMs');
    }
    return false;
  }

  Future<bool> canCheckBiometrics() async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      final available = await _localAuth.canCheckBiometrics;
      return supported && available;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateWithBiometrics() async {
    try {
      return await _localAuth.authenticate(
        localizedReason: 'Kaza Namazı Takip verilerinize erişmek için kimliğinizi doğrulayın',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
        ),
      );
    } catch (_) {
      return false;
    }
  }
}
