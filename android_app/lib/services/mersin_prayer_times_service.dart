import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum MersinDistrict {
  akdeniz('Akdeniz', 36.8121, 34.6415),
  toroslar('Toroslar', 36.8492, 34.6020),
  yenisehir('Yenişehir', 36.7916, 34.5739),
  mezitli('Mezitli', 36.7541, 34.5356),
  tarsus('Tarsus', 36.9165, 34.8952),
  erdemli('Erdemli', 36.6050, 34.3084),
  silifke('Silifke', 36.3778, 33.9344),
  anamur('Anamur', 36.0751, 32.8369),
  bozyazi('Bozyazı', 36.0984, 32.9718),
  gulnar('Gülnar', 36.3408, 33.3974),
  mut('Mut', 36.6439, 33.4384),
  aydincik('Aydıncık', 36.1436, 33.3204),
  camliyayla('Çamlıyayla', 37.1686, 34.6033);

  const MersinDistrict(this.displayName, this.latitude, this.longitude);

  final String displayName;
  final double latitude;
  final double longitude;

  Uri buildAlAdhanUri() => Uri.parse(
        'https://api.aladhan.com/v1/timings?latitude=$latitude&longitude=$longitude&method=13',
      );
}

enum MersinPrayerSlot {
  fajr(0, 'İmsak', 'Fajr'),
  sunrise(1, 'Güneş', 'Sunrise'),
  dhuhr(2, 'Öğle', 'Dhuhr'),
  asr(3, 'İkindi', 'Asr'),
  maghrib(4, 'Akşam', 'Maghrib'),
  isha(5, 'Yatsı', 'Isha');

  const MersinPrayerSlot(this.slotId, this.label, this.apiKey);

  final int slotId;
  final String label;
  final String apiKey;

  static MersinPrayerSlot? fromSlotId(int id) {
    for (final slot in MersinPrayerSlot.values) {
      if (slot.slotId == id) return slot;
    }
    return null;
  }
}

class MersinPrayerTime {
  const MersinPrayerTime({
    required this.slot,
    required this.hour,
    required this.minute,
  });

  final MersinPrayerSlot slot;
  final int hour;
  final int minute;

  String get formatted =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  DateTime onDate(DateTime date) =>
      DateTime(date.year, date.month, date.day, hour, minute);

  Map<String, dynamic> toJson() => {
        'slotId': slot.slotId,
        'hour': hour,
        'minute': minute,
      };
}

class MersinDayTimings {
  const MersinDayTimings({
    required this.dateKey,
    required this.gregorianDisplay,
    required this.hijriDisplay,
    required this.methodName,
    required this.fetchedAtMs,
    required this.times,
  });

  final String dateKey;
  final String gregorianDisplay;
  final String hijriDisplay;
  final String methodName;
  final int fetchedAtMs;
  final Map<MersinPrayerSlot, MersinPrayerTime> times;

  MersinPrayerTime? operator [](MersinPrayerSlot slot) => times[slot];

  Map<String, dynamic> toJson() => {
        'dateKey': dateKey,
        'gregorianDisplay': gregorianDisplay,
        'hijriDisplay': hijriDisplay,
        'methodName': methodName,
        'fetchedAtMs': fetchedAtMs,
        'times': {
          for (final entry in times.entries)
            entry.key.apiKey: entry.value.toJson(),
        },
      };

  static MersinDayTimings? fromJson(Map<String, dynamic> json) {
    final dateKey = json['dateKey'];
    final rawTimes = json['times'];
    if (dateKey is! String || rawTimes is! Map<String, dynamic>) return null;

    final parsedTimes = <MersinPrayerSlot, MersinPrayerTime>{};
    for (final slot in MersinPrayerSlot.values) {
      final entry = rawTimes[slot.apiKey];
      if (entry is! Map<String, dynamic>) return null;
      final hour = (entry['hour'] as num?)?.toInt();
      final minute = (entry['minute'] as num?)?.toInt();
      if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
        return null;
      }
      parsedTimes[slot] = MersinPrayerTime(slot: slot, hour: hour, minute: minute);
    }

    return MersinDayTimings(
      dateKey: dateKey,
      gregorianDisplay: (json['gregorianDisplay'] as String?) ?? dateKey,
      hijriDisplay: (json['hijriDisplay'] as String?) ?? '',
      methodName: (json['methodName'] as String?) ?? 'Diyanet İşleri Başkanlığı',
      fetchedAtMs: (json['fetchedAtMs'] as num?)?.toInt() ?? 0,
      times: parsedTimes,
    );
  }
}

class NextPrayerCountdown {
  const NextPrayerCountdown({
    required this.slot,
    required this.label,
    required this.targetTime,
    required this.remaining,
    required this.formattedTime,
    required this.isTomorrow,
  });

  final MersinPrayerSlot slot;
  final String label;
  final DateTime targetTime;
  final Duration remaining;
  final String formattedTime;
  final bool isTomorrow;
}

class MersinPrayerFetchResult {
  const MersinPrayerFetchResult({
    this.timings,
    required this.isFromCache,
    this.errorMessage,
  });

  final MersinDayTimings? timings;
  final bool isFromCache;
  final String? errorMessage;

  bool get hasData => timings != null;
}

abstract class PrayerTimesKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class SecurePrayerTimesStore implements PrayerTimesKeyValueStore {
  const SecurePrayerTimesStore();

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
}

typedef PrayerTimesHttpFetcher = Future<String> Function(Uri uri);

/// Fetches live daily Mersin prayer times over HTTPS from AlAdhan (Diyanet method 13),
/// caches locally for offline fallback, computes live countdowns, and stores alarm toggles.
class MersinPrayerTimesService {
  MersinPrayerTimesService({
    PrayerTimesKeyValueStore? store,
    PrayerTimesHttpFetcher? httpFetcher,
  })  : _store = store ?? const SecurePrayerTimesStore(),
        _httpFetcher = httpFetcher ?? _defaultHttpsGet;

  static final MersinPrayerTimesService instance = MersinPrayerTimesService();

  static const String cacheKey = 'mersin_prayer_timings_cache_v1';
  static const String alarmsKey = 'mersin_prayer_alarms_enabled_v1';
  static const String apiEndpoint =
      'https://api.aladhan.com/v1/timingsByCity?city=Mersin&country=Turkey&method=13';
  static Uri endpointForDistrict(MersinDistrict district) =>
      district == MersinDistrict.akdeniz
          ? Uri.parse(apiEndpoint)
          : district.buildAlAdhanUri();

  static const Map<int, String> _turkishHijriMonths = {
    1: 'Muharrem',
    2: 'Safer',
    3: 'Rebiülevvel',
    4: 'Rebiülahir',
    5: 'Cemaziyelevvel',
    6: 'Cemaziyelahir',
    7: 'Recep',
    8: 'Şaban',
    9: 'Ramazan',
    10: 'Şevval',
    11: 'Zilkade',
    12: 'Zilhicce',
  };

  static final RegExp _timePattern = RegExp(r'^(\d{1,2}):(\d{2})');

  final PrayerTimesKeyValueStore _store;
  final PrayerTimesHttpFetcher _httpFetcher;

  static Future<String> _defaultHttpsGet(Uri uri) async {
    if (uri.scheme != 'https') {
      throw const HttpException('Yalnızca HTTPS bağlantıları desteklenir.');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 10));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Sunucu yanıtı: HTTP ${response.statusCode}');
      }
      return await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
    } finally {
      client.close(force: true);
    }
  }

  static String formatDateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static (int hour, int minute)? parseHourMinute(String raw) {
    final match = _timePattern.firstMatch(raw.trim());
    if (match == null) return null;
    final hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return null;
    }
    return (hour, minute);
  }

  /// Parses the AlAdhan `timingsByCity` response into a validated [MersinDayTimings].
  static MersinDayTimings parseAlAdhanJson(
    String rawJson, {
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Geçersiz vakit yanıtı.');
    }
    final data = decoded['data'];
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Vakit verisi bulunamadı.');
    }
    final rawTimings = data['timings'];
    if (rawTimings is! Map<String, dynamic>) {
      throw const FormatException('Namaz saatleri alanı eksik.');
    }

    final parsedTimes = <MersinPrayerSlot, MersinPrayerTime>{};
    for (final slot in MersinPrayerSlot.values) {
      final rawValue = rawTimings[slot.apiKey];
      if (rawValue is! String) {
        throw FormatException('${slot.label} vakti eksik.');
      }
      final hm = parseHourMinute(rawValue);
      if (hm == null) {
        throw FormatException('${slot.label} saati geçersiz.');
      }
      parsedTimes[slot] = MersinPrayerTime(
        slot: slot,
        hour: hm.$1,
        minute: hm.$2,
      );
    }

    String gregorianDisplay =
        '${refNow.day.toString().padLeft(2, '0')}.${refNow.month.toString().padLeft(2, '0')}.${refNow.year}';
    String hijriDisplay = '';
    String methodName = 'Diyanet İşleri Başkanlığı';

    final dateMap = data['date'];
    if (dateMap is Map<String, dynamic>) {
      final greg = dateMap['gregorian'];
      if (greg is Map<String, dynamic>) {
        final rawDate = greg['date'];
        if (rawDate is String && rawDate.contains('-')) {
          gregorianDisplay = rawDate.replaceAll('-', '.');
        }
      }
      final hijri = dateMap['hijri'];
      if (hijri is Map<String, dynamic>) {
        final hDay = (hijri['day'] ?? '').toString().trim();
        final hYear = (hijri['year'] ?? '').toString().trim();
        final hMonth = hijri['month'];
        String monthLabel = '';
        if (hMonth is Map<String, dynamic>) {
          final monthNum = (hMonth['number'] as num?)?.toInt();
          monthLabel = _turkishHijriMonths[monthNum] ??
              ((hMonth['en'] as String?) ?? '').trim();
        }
        if (hDay.isNotEmpty && hYear.isNotEmpty) {
          hijriDisplay = [hDay, monthLabel, hYear]
              .where((part) => part.isNotEmpty)
              .join(' ');
        }
      }
    }

    final meta = data['meta'];
    if (meta is Map<String, dynamic>) {
      final method = meta['method'];
      if (method is Map<String, dynamic>) {
        final name = method['name'];
        if (name is String && name.trim().isNotEmpty) {
          methodName = name.trim();
        }
      }
    }

    return MersinDayTimings(
      dateKey: formatDateKey(refNow),
      gregorianDisplay: gregorianDisplay,
      hijriDisplay: hijriDisplay,
      methodName: methodName,
      fetchedAtMs: refNow.millisecondsSinceEpoch,
      times: parsedTimes,
    );
  }

  /// Computes the next upcoming prayer relative to [now] strictly in Mersin
  /// (`Europe/Istanbul`, UTC+3) wall time, regardless of device timezone/VPN.
  /// After Isha, rolls over to tomorrow's Fajr time.
  static NextPrayerCountdown computeNextPrayer(
    MersinDayTimings timings,
    DateTime now,
  ) {
    final utcNow = now.toUtc();
    final mersinNow = utcNow.add(const Duration(hours: 3));

    for (final slot in MersinPrayerSlot.values) {
      final t = timings[slot];
      if (t == null) continue;
      final candidateUtc = DateTime.utc(
        mersinNow.year,
        mersinNow.month,
        mersinNow.day,
        t.hour - 3,
        t.minute,
      );
      if (candidateUtc.isAfter(utcNow)) {
        return NextPrayerCountdown(
          slot: slot,
          label: slot.label,
          targetTime: candidateUtc.add(const Duration(hours: 3)),
          remaining: candidateUtc.difference(utcNow),
          formattedTime: t.formatted,
          isTomorrow: false,
        );
      }
    }

    final fajr = timings[MersinPrayerSlot.fajr]!;
    final nextTargetUtc = DateTime.utc(
      mersinNow.year,
      mersinNow.month,
      mersinNow.day + 1,
      fajr.hour - 3,
      fajr.minute,
    );
    return NextPrayerCountdown(
      slot: MersinPrayerSlot.fajr,
      label: MersinPrayerSlot.fajr.label,
      targetTime: nextTargetUtc.add(const Duration(hours: 3)),
      remaining: nextTargetUtc.difference(utcNow),
      formattedTime: fajr.formatted,
      isTomorrow: true,
    );
  }

  static String formatCountdown(Duration duration) {
    final totalSeconds = duration.isNegative ? 0 : duration.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  Future<MersinDayTimings?> loadCached() async {
    try {
      final raw = await _store.read(cacheKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return MersinDayTimings.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<MersinPrayerFetchResult> loadOrFetchToday({
    bool forceRefresh = false,
    DateTime? now,
  }) async {
    final refNow = now ?? DateTime.now();
    final todayKey = formatDateKey(refNow);
    final cached = await loadCached();

    if (!forceRefresh && cached != null && cached.dateKey == todayKey) {
      return MersinPrayerFetchResult(
        timings: cached,
        isFromCache: false,
      );
    }

    try {
      final raw = await _httpFetcher(Uri.parse(apiEndpoint));
      final parsed = parseAlAdhanJson(raw, now: refNow);
      await _store.write(cacheKey, jsonEncode(parsed.toJson()));
      return MersinPrayerFetchResult(
        timings: parsed,
        isFromCache: false,
      );
    } catch (_) {
      if (cached != null) {
        return MersinPrayerFetchResult(
          timings: cached,
          isFromCache: true,
          errorMessage: 'İnternet bağlantısı yok; son kayıtlı vakitler gösteriliyor.',
        );
      }
      return const MersinPrayerFetchResult(
        timings: null,
        isFromCache: true,
        errorMessage: 'Mersin vakitleri alınamadı. İnternet bağlantınızı kontrol edin.',
      );
    }
  }

  Future<Set<MersinPrayerSlot>> loadEnabledAlarms() async {
    try {
      final raw = await _store.read(alarmsKey);
      if (raw == null || raw.isEmpty) return <MersinPrayerSlot>{};
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <MersinPrayerSlot>{};
      final result = <MersinPrayerSlot>{};
      for (final item in decoded) {
        if (item is num) {
          final slot = MersinPrayerSlot.fromSlotId(item.toInt());
          if (slot != null) result.add(slot);
        }
      }
      return result;
    } catch (_) {
      return <MersinPrayerSlot>{};
    }
  }

  Future<Set<MersinPrayerSlot>> setAlarmEnabled(
    MersinPrayerSlot slot,
    bool enabled,
  ) async {
    final current = await loadEnabledAlarms();
    if (enabled) {
      current.add(slot);
    } else {
      current.remove(slot);
    }
    await _store.write(
      alarmsKey,
      jsonEncode(current.map((s) => s.slotId).toList()..sort()),
    );
    return current;
  }
}
