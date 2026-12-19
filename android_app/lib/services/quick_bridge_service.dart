import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/kaza_models.dart';

class QuickBridgeService {
  QuickBridgeService._();
  static final QuickBridgeService instance = QuickBridgeService._();

  static const MethodChannel _channel = MethodChannel('com.kaza.takip/quick_actions');

  Future<void> syncWidgetState({
    required DebtSettings settings,
    required DebtSummary summary,
    bool privacyLocked = false,
  }) async {
    if (kIsWeb) return;
    try {
      final maskWidget = privacyLocked ||
          (settings.hideIdentityInPrivacy &&
              (settings.pinLockEnabled || settings.biometricEnabled));
      final displayTitle = maskWidget ? 'Günlük Notlar' : settings.customAppTitle;
      final accentHex = settings.customAccentHex ?? settings.activePenColorHex;
      await _channel.invokeMethod('updateWidget', {
        'title': displayTitle,
        'completedDays': summary.completedTrackingDays,
        'totalDays': summary.totalTrackingDays,
        'remainingDays': summary.remainingTrackingDays,
        'todayPrayers': summary.todayPrayersCount,
        'dailyGoalPrayers': summary.dailyTarget * summary.prayersPerDay,
        'nextDay': summary.nextIncompleteDay,
        'streakDays': summary.currentStreakDays,
        'percent': summary.completionPercent.round(),
        'accentHex': accentHex,
        'privacyLocked': maskWidget,
        'secureWindowEnabled': settings.secureScreenEnabled,
      });
    } on MissingPluginException {
      return;
    } catch (_) {
      return;
    }
  }

  /// Dynamically toggles Android `WindowManager.LayoutParams.FLAG_SECURE`
  /// to prevent recent-apps thumbnail leaks and unauthorized screenshots.
  Future<void> setSecureWindow(bool enabled) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('setSecureWindow', {'enabled': enabled});
    } on MissingPluginException {
      return;
    } catch (_) {
      return;
    }
  }

  /// Reads and clears any day numbers queued via the Home Screen Widget
  /// "Seti Tamamla" button while the Flutter engine was closed.
  Future<List<int>> consumePendingQuickCompleteDays() async {
    if (kIsWeb) return const [];
    try {
      final result = await _channel.invokeMethod<List<dynamic>>('consumePendingCompletions');
      if (result == null) return const [];
      return result.map((e) => (e as num).toInt()).where((d) => d > 0).toList();
    } on MissingPluginException {
      return const [];
    } catch (_) {
      return const [];
    }
  }
}
