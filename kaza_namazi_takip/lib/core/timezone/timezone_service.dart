import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Testable clock abstraction so prayer streaks, expiries, and scheduling
/// never depend directly on DateTime.now().
abstract interface class Clock {
  DateTime nowUtc();
}

final class SystemClock implements Clock {
  const SystemClock();
  @override
  DateTime nowUtc() => DateTime.now().toUtc();
}

/// Centralized timezone initialization & date math.
/// Fixes common Android/Turkey `Europe/Istanbul` resolution failures by
/// validating against tz.timeZoneDatabase and falling back safely to UTC+3 or UTC.
class TimezoneService {
  TimezoneService({Clock? clock}) : _clock = clock ?? const SystemClock();

  final Clock _clock;
  bool _initialized = false;
  String _activeZoneName = 'UTC';

  String get activeZoneName => _activeZoneName;
  bool get isInitialized => _initialized;

  Future<void> initialize({String fallbackZone = 'Europe/Istanbul'}) async {
    if (!_initialized) {
      tz_data.initializeTimeZones();
      _initialized = true;
    }

    String candidate = fallbackZone;
    try {
      final String deviceTz = await FlutterTimezone.getLocalTimezone();
      if (deviceTz.trim().isNotEmpty) {
        candidate = deviceTz.trim();
      }
    } catch (_) {
      candidate = fallbackZone;
    }

    if (tz.timeZoneDatabase.locations.containsKey(candidate)) {
      _activeZoneName = candidate;
    } else if (tz.timeZoneDatabase.locations.containsKey('Europe/Istanbul')) {
      _activeZoneName = 'Europe/Istanbul';
    } else {
      _activeZoneName = 'UTC';
    }

    tz.setLocalLocation(tz.getLocation(_activeZoneName));
  }

  DateTime nowUtc() => _clock.nowUtc();

  tz.TZDateTime nowLocal() {
    if (!_initialized) {
      tz_data.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('UTC'));
      _initialized = true;
    }
    return tz.TZDateTime.from(_clock.nowUtc(), tz.local);
  }

  /// Deterministic local calendar key (YYYY-MM-DD) for streaks & heatmaps.
  /// Always compute using integer calendar fields, never raw string slicing.
  String toCalendarKey(DateTime dateTime) {
    final local = dateTime.isUtc ? tz.TZDateTime.from(dateTime, tz.local) : dateTime;
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Integer day epoch index avoiding DST 23h/25h drift during streak diffs.
  int toCalendarDayNumber(int year, int month, int day) {
    final utcMidnight = DateTime.utc(year, month, day);
    return utcMidnight.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  }

  /// Next occurrence of [hour]:[minute] in local timezone (strictly after now).
  tz.TZDateTime nextLocalOccurrence({required int hour, required int minute}) {
    final now = nowLocal();
    var scheduled = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (!scheduled.isAfter(now)) {
      scheduled = tz.TZDateTime(tz.local, now.year, now.month, now.day + 1, hour, minute);
    }
    return scheduled;
  }
}
