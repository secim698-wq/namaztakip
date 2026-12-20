import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaza_namazi_takip/services/mersin_prayer_times_service.dart';

class _InMemoryPrayerStore implements PrayerTimesKeyValueStore {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }
}

String _sampleAlAdhanJson({
  String fajr = '06:14 (+03)',
  String sunrise = '07:38 (+03)',
  String dhuhr = '12:51 (+03)',
  String asr = '15:28 (+03)',
  String maghrib = '17:52 (+03)',
  String isha = '19:11 (+03)',
}) {
  return jsonEncode({
    'code': 200,
    'data': {
      'timings': {
        'Fajr': fajr,
        'Sunrise': sunrise,
        'Dhuhr': dhuhr,
        'Asr': asr,
        'Maghrib': maghrib,
        'Isha': isha,
      },
      'date': {
        'gregorian': {'date': '19-12-2026'},
        'hijri': {
          'day': '9',
          'year': '1448',
          'month': {'number': 7, 'en': 'Rajab'},
        },
      },
      'meta': {
        'method': {'name': 'Diyanet İşleri Başkanlığı, Turkey'},
      },
    },
  });
}

void main() {
  group('MersinPrayerTimesService', () {
    test('parses AlAdhan response including timezone suffixes cleanly', () {
      final now = DateTime(2026, 12, 19, 10, 0);
      final parsed = MersinPrayerTimesService.parseAlAdhanJson(
        _sampleAlAdhanJson(),
        now: now,
      );

      expect(parsed.dateKey, '2026-12-19');
      expect(parsed.gregorianDisplay, '19.12.2026');
      expect(parsed.hijriDisplay, '9 Recep 1448');
      expect(parsed[MersinPrayerSlot.fajr]?.formatted, '06:14');
      expect(parsed[MersinPrayerSlot.sunrise]?.formatted, '07:38');
      expect(parsed[MersinPrayerSlot.dhuhr]?.formatted, '12:51');
      expect(parsed[MersinPrayerSlot.asr]?.formatted, '15:28');
      expect(parsed[MersinPrayerSlot.maghrib]?.formatted, '17:52');
      expect(parsed[MersinPrayerSlot.isha]?.formatted, '19:11');
    });

    test('computeNextPrayer handles before Fajr, midday, and rollover after Isha', () {
      final refDate = DateTime(2026, 12, 19, 0, 0);
      final timings = MersinPrayerTimesService.parseAlAdhanJson(
        _sampleAlAdhanJson(),
        now: refDate,
      );

      // 05:14 Mersin (UTC+3) == 02:14 UTC
      final beforeFajr = MersinPrayerTimesService.computeNextPrayer(
        timings,
        DateTime.utc(2026, 12, 19, 2, 14),
      );
      expect(beforeFajr.slot, MersinPrayerSlot.fajr);
      expect(beforeFajr.isTomorrow, isFalse);
      expect(MersinPrayerTimesService.formatCountdown(beforeFajr.remaining), '01:00:00');

      // 13:00 Mersin (UTC+3) == 10:00 UTC
      final midday = MersinPrayerTimesService.computeNextPrayer(
        timings,
        DateTime.utc(2026, 12, 19, 10, 0),
      );
      expect(midday.slot, MersinPrayerSlot.asr);
      expect(midday.isTomorrow, isFalse);
      expect(MersinPrayerTimesService.formatCountdown(midday.remaining), '02:28:00');

      // 23:14 Mersin (UTC+3) == 20:14 UTC
      final afterIsha = MersinPrayerTimesService.computeNextPrayer(
        timings,
        DateTime.utc(2026, 12, 19, 20, 14),
      );
      expect(afterIsha.slot, MersinPrayerSlot.fajr);
      expect(afterIsha.isTomorrow, isTrue);
      expect(MersinPrayerTimesService.formatCountdown(afterIsha.remaining), '07:00:00');
    });

    test('caches fetched timings for same day and falls back offline on next day', () async {
      final store = _InMemoryPrayerStore();
      int networkCalls = 0;
      bool shouldFail = false;

      final service = MersinPrayerTimesService(
        store: store,
        httpFetcher: (_) async {
          networkCalls += 1;
          if (shouldFail) throw Exception('offline');
          return _sampleAlAdhanJson(maghrib: '17:55');
        },
      );

      final day1 = DateTime(2026, 12, 19, 8, 0);
      final first = await service.loadOrFetchToday(now: day1);
      expect(first.hasData, isTrue);
      expect(first.isFromCache, isFalse);
      expect(networkCalls, 1);

      final second = await service.loadOrFetchToday(now: day1.add(const Duration(hours: 2)));
      expect(second.hasData, isTrue);
      expect(networkCalls, 1);

      shouldFail = true;
      final day2 = DateTime(2026, 12, 20, 8, 0);
      final fallback = await service.loadOrFetchToday(now: day2);
      expect(fallback.hasData, isTrue);
      expect(fallback.isFromCache, isTrue);
      expect(fallback.timings?[MersinPrayerSlot.maghrib]?.formatted, '17:55');
      expect(networkCalls, 2);
    });

    test('persists enabled per-prayer alarm toggles independently', () async {
      final store = _InMemoryPrayerStore();
      final service = MersinPrayerTimesService(store: store);

      expect(await service.loadEnabledAlarms(), isEmpty);
      await service.setAlarmEnabled(MersinPrayerSlot.fajr, true);
      await service.setAlarmEnabled(MersinPrayerSlot.maghrib, true);
      expect(
        await service.loadEnabledAlarms(),
        {MersinPrayerSlot.fajr, MersinPrayerSlot.maghrib},
      );

      await service.setAlarmEnabled(MersinPrayerSlot.fajr, false);
      expect(await service.loadEnabledAlarms(), {MersinPrayerSlot.maghrib});
    });

    test('formatCountdown clamps negative durations safely', () {
      expect(
        MersinPrayerTimesService.formatCountdown(const Duration(seconds: -42)),
        '00:00:00',
      );
    });
  });
}
