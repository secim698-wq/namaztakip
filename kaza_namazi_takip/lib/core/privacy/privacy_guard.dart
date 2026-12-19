import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Bridges Flutter to Android MainActivity's FLAG_SECURE MethodChannel.
class SecureWindowService {
  SecureWindowService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.kaza.takip/secure_window');

  final MethodChannel _channel;

  Future<bool> setSecure(bool enabled) async {
    try {
      final result = await _channel.invokeMethod<bool>('setSecure', {'enabled': enabled});
      return result ?? enabled;
    } catch (_) {
      return false;
    }
  }
}

/// Central privacy controller coordinating:
/// - App lifecycle lock timeout (inactive/hidden/paused/resumed)
/// - Decoy Screen isolation (hides messages, prayer stats, notes, previews)
/// - FLAG_SECURE window protection
class PrivacyGuard extends ChangeNotifier with WidgetsBindingObserver {
  PrivacyGuard({
    required SecureWindowService secureWindowService,
    Duration lockTimeout = const Duration(seconds: 30),
  })  : _secureWindow = secureWindowService,
        _lockTimeout = lockTimeout;

  final SecureWindowService _secureWindow;
  Duration _lockTimeout;
  DateTime? _backgroundedAtUtc;
  bool _isLocked = false;
  bool _isDecoyActive = false;
  bool _pinEnabled = false;

  bool get isLocked => _isLocked;
  bool get isDecoyActive => _isDecoyActive;
  bool get pinEnabled => _pinEnabled;
  bool get shouldHideSensitiveData => _isLocked || _isDecoyActive;

  Future<void> configure({required bool pinEnabled, required Duration lockTimeout}) async {
    _pinEnabled = pinEnabled;
    _lockTimeout = lockTimeout;
    await _secureWindow.setSecure(true);
    notifyListeners();
  }

  void attachObserver() => WidgetsBinding.instance.addObserver(this);
  void detachObserver() => WidgetsBinding.instance.removeObserver(this);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _backgroundedAtUtc ??= DateTime.now().toUtc();
        _secureWindow.setSecure(true);
      case AppLifecycleState.resumed:
        final bg = _backgroundedAtUtc;
        _backgroundedAtUtc = null;
        if (_pinEnabled && bg != null && DateTime.now().toUtc().difference(bg) >= _lockTimeout) {
          _isLocked = true;
          notifyListeners();
        }
      case AppLifecycleState.detached:
        break;
    }
  }

  void unlockRealMode() {
    _isLocked = false;
    _isDecoyActive = false;
    notifyListeners();
  }

  void activateDecoyMode() {
    _isLocked = false;
    _isDecoyActive = true;
    notifyListeners();
  }

  void lockNow() {
    if (_pinEnabled) {
      _isLocked = true;
      notifyListeners();
    }
  }
}
