import 'dart:math' as math;
import '../../services/mersin_prayer_times_service.dart';

class MersinGeoConstants {
  const MersinGeoConstants._();

  /// Mersin city center coordinates (Turkey).
  static const double latitude = 36.8121;
  static const double longitude = 34.6415;

  /// Turkey abolished DST in 2016 and remains permanently on UTC+3.
  static const int istanbulUtcOffsetHours = 3;
  static const String istanbulTimezoneId = 'Europe/Istanbul';

  /// Kaaba coordinates for Qibla bearing calculations.
  static const double kaabaLatitude = 21.4225;
  static const double kaabaLongitude = 39.8262;
}

class SolarDeviationReport {
  const SolarDeviationReport({
    required this.maxDeviationMinutes,
    required this.deviationsBySlot,
    required this.hasWarning,
  });

  final int maxDeviationMinutes;
  final Map<MersinPrayerSlot, int> deviationsBySlot;
  final bool hasWarning;
}

class KerahatStatus {
  const KerahatStatus({
    required this.isActive,
    required this.label,
    required this.description,
  });

  final bool isActive;
  final String label;
  final String description;
}

/// Pure-Dart timezone helper locking all calculations to `Europe/Istanbul` (UTC+3),
/// astronomical solar-angle prayer time validator for Mersin, Qibla bearing, and
/// Kerahat window evaluator. Zero network dependency.
class SolarCalculationService {
  const SolarCalculationService._();

  /// Converts any [DateTime] (local/VPN/foreign timezone) to a UTC+3 wall-clock DateTime.
  static DateTime toMersinWallClock(DateTime anyDateTime) {
    final utc = anyDateTime.toUtc();
    return utc.add(
      const Duration(hours: MersinGeoConstants.istanbulUtcOffsetHours),
    );
  }

  /// Constructs the UTC epoch corresponding to a Mersin wall-clock date/time.
  static DateTime mersinWallClockToUtc({
    required int year,
    required int month,
    required int day,
    int hour = 0,
    int minute = 0,
    int second = 0,
  }) {
    return DateTime.utc(
      year,
      month,
      day,
      hour - MersinGeoConstants.istanbulUtcOffsetHours,
      minute,
      second,
    );
  }

  /// Returns `yyyy-MM-dd` strictly in Mersin (`Europe/Istanbul`, UTC+3) calendar date.
  static String mersinDateKey(DateTime anyDateTime) {
    final wall = toMersinWallClock(anyDateTime);
    final y = wall.year.toString().padLeft(4, '0');
    final m = wall.month.toString().padLeft(2, '0');
    final d = wall.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Duration from [anyNow] until the next `00:01:00` in Mersin (`Europe/Istanbul`).
  static Duration durationUntilNextRefresh(
    DateTime anyNow, {
    int targetHour = 0,
    int targetMinute = 1,
  }) {
    final utcNow = anyNow.toUtc();
    final wall = toMersinWallClock(utcNow);
    var targetUtc = mersinWallClockToUtc(
      year: wall.year,
      month: wall.month,
      day: wall.day,
      hour: targetHour,
      minute: targetMinute,
      second: 0,
    );
    if (!targetUtc.isAfter(utcNow)) {
      targetUtc = mersinWallClockToUtc(
        year: wall.year,
        month: wall.month,
        day: wall.day + 1,
        hour: targetHour,
        minute: targetMinute,
        second: 0,
      );
    }
    return targetUtc.difference(utcNow);
  }

  /// Computes approximate astronomical prayer times for Mersin using solar declination
  /// and equation of time (Diyanet angles: Fajr -18°, Sunrise/Maghrib -0.833°, Isha -17°).
  static Map<MersinPrayerSlot, MersinPrayerTime> calculateMersinTimes({
    required DateTime anyDateInMersin,
    double latitude = MersinGeoConstants.latitude,
    double longitude = MersinGeoConstants.longitude,
  }) {
    final wall = toMersinWallClock(anyDateInMersin);
    final startOfYear = DateTime.utc(wall.year, 1, 1);
    final dayOfYear = DateTime.utc(wall.year, wall.month, wall.day)
            .difference(startOfYear)
            .inDays +
        1;

    final gamma = (2.0 * math.pi / 365.0) * (dayOfYear - 1);
    final eqTimeMinutes = 229.18 *
        (0.000075 +
            0.001868 * math.cos(gamma) -
            0.032077 * math.sin(gamma) -
            0.014615 * math.cos(2 * gamma) -
            0.040849 * math.sin(2 * gamma));

    final declRad = 0.006918 -
        0.399912 * math.cos(gamma) +
        0.070257 * math.sin(gamma) -
        0.006758 * math.cos(2 * gamma) +
        0.000907 * math.sin(2 * gamma) -
        0.002697 * math.cos(3 * gamma) +
        0.00148 * math.sin(3 * gamma);

    final latRad = _degToRad(latitude);
    final solarNoonHours =
        12.0 + MersinGeoConstants.istanbulUtcOffsetHours - (longitude / 15.0) - (eqTimeMinutes / 60.0);

    double hourAngleHours(double altitudeDeg) {
      final altRad = _degToRad(altitudeDeg);
      final cosHa = (math.sin(altRad) - math.sin(latRad) * math.sin(declRad)) /
          (math.cos(latRad) * math.cos(declRad));
      final clamped = cosHa.clamp(-1.0, 1.0);
      return _radToDeg(math.acos(clamped)) / 15.0;
    }

    double asrAltitudeDeg() {
      // Standard Shafi'i shadow length factor = 1 + tan(|lat - decl|).
      final diff = (latRad - declRad).abs();
      return _radToDeg(math.atan(1.0 / (1.0 + math.tan(diff))));
    }

    // Apply standard Diyanet precautionary temkin offsets (aligned with Mersin, Akdeniz).
    final fajr = solarNoonHours - hourAngleHours(-18.0);
    final sunrise = solarNoonHours - hourAngleHours(-0.833) - (7.0 / 60.0);
    final dhuhr = solarNoonHours + (7.0 / 60.0);
    final asr = solarNoonHours + hourAngleHours(asrAltitudeDeg()) + (5.0 / 60.0);
    final maghrib = solarNoonHours + hourAngleHours(-0.833) + (7.0 / 60.0);
    final isha = solarNoonHours + hourAngleHours(-17.0);

    MersinPrayerTime toTime(MersinPrayerSlot slot, double hours) {
      final normalizedMinutes = (hours * 60.0).round() % 1440;
      final safeMinutes =
          normalizedMinutes < 0 ? normalizedMinutes + 1440 : normalizedMinutes;
      return MersinPrayerTime(
        slot: slot,
        hour: safeMinutes ~/ 60,
        minute: safeMinutes % 60,
      );
    }

    return {
      MersinPrayerSlot.fajr: toTime(MersinPrayerSlot.fajr, fajr),
      MersinPrayerSlot.sunrise: toTime(MersinPrayerSlot.sunrise, sunrise),
      MersinPrayerSlot.dhuhr: toTime(MersinPrayerSlot.dhuhr, dhuhr),
      MersinPrayerSlot.asr: toTime(MersinPrayerSlot.asr, asr),
      MersinPrayerSlot.maghrib: toTime(MersinPrayerSlot.maghrib, maghrib),
      MersinPrayerSlot.isha: toTime(MersinPrayerSlot.isha, isha),
    };
  }

  /// Compares primary Diyanet API timings with astronomical solar-angle calculation.
  /// Flags warning when max deviation exceeds [toleranceMinutes] (default 2 minutes).
  static SolarDeviationReport validateAgainstSolar({
    required MersinDayTimings apiTimings,
    required DateTime referenceDateUtc,
    int toleranceMinutes = 2,
  }) {
    final solar = calculateMersinTimes(anyDateInMersin: referenceDateUtc);
    final deviations = <MersinPrayerSlot, int>{};
    int maxDiff = 0;

    for (final slot in MersinPrayerSlot.values) {
      final api = apiTimings[slot];
      final calc = solar[slot];
      if (api == null || calc == null) continue;
      final apiMin = api.hour * 60 + api.minute;
      final calcMin = calc.hour * 60 + calc.minute;
      var diff = (apiMin - calcMin).abs();
      if (diff > 720) diff = 1440 - diff;
      deviations[slot] = diff;
      if (diff > maxDiff) maxDiff = diff;
    }

    return SolarDeviationReport(
      maxDeviationMinutes: maxDiff,
      deviationsBySlot: deviations,
      hasWarning: maxDiff > toleranceMinutes,
    );
  }

  /// Great-circle Qibla bearing in degrees clockwise from True North (0..360).
  static double calculateQiblaBearing({
    double latitude = MersinGeoConstants.latitude,
    double longitude = MersinGeoConstants.longitude,
  }) {
    final lat1 = _degToRad(latitude);
    final lat2 = _degToRad(MersinGeoConstants.kaabaLatitude);
    final dLon = _degToRad(MersinGeoConstants.kaabaLongitude - longitude);

    final y = math.sin(dLon);
    final x = math.cos(lat1) * math.tan(lat2) - math.sin(lat1) * math.cos(dLon);
    final bearing = _radToDeg(math.atan2(y, x));
    return (bearing + 360.0) % 360.0;
  }

  /// Evaluates classical Kerahat (disliked prayer) windows strictly in Mersin wall time.
  static KerahatStatus evaluateKerahat({
    required MersinDayTimings timings,
    required DateTime anyNow,
  }) {
    final wall = toMersinWallClock(anyNow);
    final nowMin = wall.hour * 60 + wall.minute;
    int minsOf(MersinPrayerSlot slot) {
      final t = timings[slot];
      return t == null ? -1 : t.hour * 60 + t.minute;
    }

    final sunrise = minsOf(MersinPrayerSlot.sunrise);
    final dhuhr = minsOf(MersinPrayerSlot.dhuhr);
    final maghrib = minsOf(MersinPrayerSlot.maghrib);

    if (sunrise >= 0 && nowMin >= sunrise && nowMin < sunrise + 45) {
      return const KerahatStatus(
        isActive: true,
        label: 'İşrak Kerahati',
        description: 'Güneş doğduktan sonraki ~45 dk boyunca namaz kılınması mekruhtur.',
      );
    }
    if (dhuhr >= 0 && nowMin >= dhuhr - 45 && nowMin < dhuhr) {
      return const KerahatStatus(
        isActive: true,
        label: 'İstiva Kerahati',
        description: 'Güneş tepe noktasındayken (~45 dk öğle öncesi) kerahat vaktidir.',
      );
    }
    if (maghrib >= 0 && nowMin >= maghrib - 45 && nowMin < maghrib) {
      return const KerahatStatus(
        isActive: true,
        label: 'Gurub Kerahati',
        description: 'Güneş batarken (~45 dk akşam öncesi) sadece günün ikindi farzı kılınabilir.',
      );
    }
    return const KerahatStatus(
      isActive: false,
      label: 'Uygun Vakit',
      description: 'Kerahat vakti dışındasınız.',
    );
  }

  static double _degToRad(double deg) => deg * (math.pi / 180.0);
  static double _radToDeg(double rad) => rad * (180.0 / math.pi);
}
