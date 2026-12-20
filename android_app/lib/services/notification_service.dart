import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../models/kaza_models.dart';

/// Deterministic offline notification engine with safe timezone initialization
/// fallback chain, permission checking, exact-alarm fallback, and Islamic day context.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  String _activeTimezoneId = 'UTC';

  String get activeTimezoneId => _activeTimezoneId;

  static const int _dailyId = 1001;
  static const List<(int id, String label, int hour, int minute)> _prayerSchedule = [
    (2001, 'Sabah kaza hatırlatıcısı', 6, 30),
    (2002, 'Öğle kaza hatırlatıcısı', 13, 15),
    (2003, 'İkindi kaza hatırlatıcısı', 16, 45),
    (2004, 'Akşam kaza hatırlatıcısı', 19, 30),
    (2005, 'Yatsı kaza hatırlatıcısı', 21, 15),
  ];

  /// Safely initializes timezone database with fallback chain:
  /// `preferredTimezone` -> `Europe/Istanbul` -> `UTC`.
  static String resolveSafeTimezone({String preferredTimezone = 'Europe/Istanbul'}) {
    tz_data.initializeTimeZones();
    final candidates = <String>[preferredTimezone, 'Europe/Istanbul', 'UTC'];
    for (final candidate in candidates) {
      try {
        final location = tz.getLocation(candidate);
        tz.setLocalLocation(location);
        return candidate;
      } catch (_) {
        continue;
      }
    }
    return 'UTC';
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _activeTimezoneId = resolveSafeTimezone();

    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const settings = InitializationSettings(android: androidInit);
      await _plugin.initialize(settings);
      _initialized = true;
    } catch (_) {
      _initialized = false;
    }
  }

  Future<bool> requestPermission() async {
    await initialize();
    if (!_initialized) return false;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = await android?.requestNotificationsPermission();
      return granted ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> areNotificationsEnabled() async {
    await initialize();
    if (!_initialized) return false;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final enabled = await android?.areNotificationsEnabled();
      return enabled ?? true;
    } catch (_) {
      return false;
    }
  }

  /// Backward-compatible wrapper calling [rescheduleAll].
  Future<NotificationScheduleResult> applySchedule(
    DebtSettings settings, {
    IslamicDayProfile? dayProfile,
  }) {
    return rescheduleAll(settings, dayProfile: dayProfile);
  }

  /// Deterministically cancels prior schedules and re-registers alarms using
  /// `inexactAllowWhileIdle` to survive Android 12+ exact-alarm restrictions.
  Future<NotificationScheduleResult> rescheduleAll(
    DebtSettings settings, {
    IslamicDayProfile? dayProfile,
  }) async {
    await initialize();
    if (!_initialized) {
      return const NotificationScheduleResult(
        status: NotificationScheduleStatus.failed,
        scheduledCount: 0,
        message: 'Bildirim motoru başlatılamadı.',
      );
    }

    try {
      await _cancelBaseReminders();
    } catch (_) {
      return const NotificationScheduleResult(
        status: NotificationScheduleStatus.failed,
        scheduledCount: 0,
        message: 'Önceki bildirimler temizlenemedi.',
      );
    }

    if (settings.reminderMode == ReminderMode.off) {
      return const NotificationScheduleResult(
        status: NotificationScheduleStatus.disabled,
        scheduledCount: 0,
        message: 'Hatırlatıcılar kapalı.',
      );
    }

    final enabled = await areNotificationsEnabled();
    if (!enabled) {
      return const NotificationScheduleResult(
        status: NotificationScheduleStatus.permissionDenied,
        scheduledCount: 0,
        message: 'Bildirim izni verilmedi. Android ayarlarından etkinleştirebilirsiniz.',
      );
    }

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'kaza_reminders',
        'Kaza Namazı Hatırlatıcıları',
        channelDescription: 'Günlük veya vakit bazlı çevrimdışı kaza namazı hatırlatmaları',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      ),
    );

    final maskPrivacy = settings.hideIdentityInPrivacy &&
        (settings.pinLockEnabled || settings.biometricEnabled);
    final safeTitle = maskPrivacy ? 'Günlük Hatırlatma' : 'Kaza Namazı Takip';
    final dailyBody = maskPrivacy
        ? 'Yeni bildirimin var.'
        : (dayProfile != null
            ? '${dayProfile.label}: ${dayProfile.reminderMessage}'
            : 'Bugünkü ${settings.dailyTarget}\'lü kaza hedefinizi işaretlemeyi unutmayın.');

    try {
      if (settings.reminderMode == ReminderMode.daily) {
        await _plugin.zonedSchedule(
          _dailyId,
          safeTitle,
          dailyBody,
          _nextInstanceOfTime(settings.dailyReminderHour, settings.dailyReminderMinute),
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.time,
        );
        return const NotificationScheduleResult(
          status: NotificationScheduleStatus.scheduled,
          scheduledCount: 1,
        );
      }

      int count = 0;
      for (final item in _prayerSchedule) {
        final itemBody = maskPrivacy
            ? 'Yeni bildirimin var.'
            : (dayProfile != null ? '${item.$2} · ${dayProfile.label}' : item.$2);
        await _plugin.zonedSchedule(
          item.$1,
          maskPrivacy ? 'Günlük Hatırlatma' : 'Kaza Vakti Hatırlatması',
          itemBody,
          _nextInstanceOfTime(item.$3, item.$4),
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.time,
        );
        count += 1;
      }
      return NotificationScheduleResult(
        status: NotificationScheduleStatus.scheduled,
        scheduledCount: count,
      );
    } catch (_) {
      return const NotificationScheduleResult(
        status: NotificationScheduleStatus.failed,
        scheduledCount: 0,
        message: 'Bildirim zamanlaması sırasında cihaz kısıtı oluştu.',
      );
    }
  }

  /// Returns true when [hour] (0-23) falls within the configured quiet hours window.
  /// Supports overnight ranges such as 23 -> 7.
  static bool isInQuietHours({
    required int hour,
    required int quietStartHour,
    required int quietEndHour,
  }) {
    final h = hour.clamp(0, 23);
    final start = quietStartHour.clamp(0, 23);
    final end = quietEndHour.clamp(0, 23);
    if (start == end) return false;
    if (start < end) return h >= start && h < end;
    return h >= start || h < end;
  }

  /// Shows a privacy-safe encrypted message arrival notification without exposing plaintext.
  Future<void> showMessageArrivalNotification({
    required int notificationId,
    required bool hideIdentity,
  }) async {
    await initialize();
    if (!_initialized) return;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'kaza_messages',
        hideIdentity ? 'Genel Bildirimler' : 'Güvenli Mesajlar',
        channelDescription: 'Uçtan uca şifreli yeni mesaj bildirimleri',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        visibility: NotificationVisibility.private,
      ),
    );
    await _plugin.show(
      notificationId,
      hideIdentity ? 'Günlük Notlar' : 'Kaza Namazı Takip',
      hideIdentity
          ? 'Yeni bildirimin var.'
          : 'Kaza Namazı Takip — Yeni bildirimin var.',
      details,
    );
  }

  static const int _prayerAlarmBaseId = 3101;

  Future<void> _cancelBaseReminders() async {
    await _plugin.cancel(_dailyId);
    for (final item in _prayerSchedule) {
      await _plugin.cancel(item.$1);
    }
  }

  /// Schedules a daily recurring alarm notification for a specific Mersin prayer time.
  /// Uses IDs `3101..3106` so it never collides with Kaza reminder schedules.
  Future<bool> schedulePrayerTimeAlarm({
    required int slotId,
    required String label,
    required int hour,
    required int minute,
    required bool hideIdentity,
  }) async {
    await initialize();
    if (!_initialized) return false;

    final enabled = await areNotificationsEnabled();
    if (!enabled) {
      final granted = await requestPermission();
      if (!granted) return false;
    }

    final notificationId = _prayerAlarmBaseId + slotId.clamp(0, 5);
    final hh = hour.clamp(0, 23).toString().padLeft(2, '0');
    final mm = minute.clamp(0, 59).toString().padLeft(2, '0');

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'mersin_prayer_alarms',
        hideIdentity ? 'Saatli Hatırlatmalar' : 'Mersin Namaz Vakti Alarmları',
        channelDescription: 'Günlük Mersin namaz vakitleri için seçilebilir alarmlar',
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
      ),
    );

    final title = hideIdentity ? 'Günlük Alarm' : 'Mersin · $label Vakti';
    final body = hideIdentity
        ? 'Planlanan saat geldi ($hh:$mm).'
        : '$label vakti girdi ($hh:$mm).';

    final scheduledAt = _nextInstanceOfTimeIstanbul(hour, minute);
    try {
      await _plugin.zonedSchedule(
        notificationId,
        title,
        body,
        scheduledAt,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
      );
      return true;
    } catch (_) {
      try {
        await _plugin.zonedSchedule(
          notificationId,
          title,
          body,
          scheduledAt,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.time,
        );
        return true;
      } catch (_) {
        return false;
      }
    }
  }

  /// Cancels a previously scheduled Mersin prayer time alarm for [slotId] (`0..5`).
  Future<void> cancelPrayerTimeAlarm(int slotId) async {
    await initialize();
    if (!_initialized) return;
    try {
      await _plugin.cancel(_prayerAlarmBaseId + slotId.clamp(0, 5));
    } catch (_) {
      // Ignore cancel errors on restricted ROMs.
    }
  }

  tz.TZDateTime _nextInstanceOfTime(int hour, int minute) {
    return _nextInstanceOfTimeIstanbul(hour, minute);
  }

  /// Always computes the next occurrence in `Europe/Istanbul` (UTC+3),
  /// regardless of device timezone or VPN settings.
  tz.TZDateTime _nextInstanceOfTimeIstanbul(int hour, int minute) {
    final safeHour = hour.clamp(0, 23);
    final safeMinute = minute.clamp(0, 59);
    tz.Location location;
    try {
      location = tz.getLocation('Europe/Istanbul');
    } catch (_) {
      tz_data.initializeTimeZones();
      location = tz.getLocation('Europe/Istanbul');
    }
    final now = tz.TZDateTime.now(location);
    var scheduled = tz.TZDateTime(
      location,
      now.year,
      now.month,
      now.day,
      safeHour,
      safeMinute,
    );
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }
}
