import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../../core/logging/structured_logger.dart';
import '../../services/mersin_prayer_times_service.dart';
import '../../services/notification_service.dart';
import 'solar_calculation_service.dart';

class MersinRefreshSnapshot {
  const MersinRefreshSnapshot({
    this.timings,
    required this.isFromCache,
    required this.hasDeviationWarning,
    required this.maxDeviationMinutes,
    required this.hasClockSkewWarning,
    required this.clockSkewSeconds,
    this.errorMessage,
  });

  final MersinDayTimings? timings;
  final bool isFromCache;
  final bool hasDeviationWarning;
  final int maxDeviationMinutes;
  final bool hasClockSkewWarning;
  final int clockSkewSeconds;
  final String? errorMessage;

  bool get hasData => timings != null;
}

typedef MersinDetailedHttpFetcher = Future<({String body, DateTime? serverDateUtc})> Function(
  Uri uri,
);

/// Hardened daily refresh engine locked to `Europe/Istanbul` (UTC+3):
/// - Schedules exact `00:01` Mersin timer trigger for daily rollover
/// - Deduplicates requests per day with `_lastRefreshedDayKey` + in-flight lock
/// - Cross-validates Diyanet API timings against Mersin solar-angle calculation
/// - Preserves 30-day rolling offline cache when deviation > 2 min or offline
/// - Detects device clock skew against HTTPS `Date` header (NTP sanity check)
class MersinDailyPrayerRefreshService {
  MersinDailyPrayerRefreshService({
    PrayerTimesKeyValueStore? store,
    MersinDetailedHttpFetcher? httpFetcher,
    DateTime Function()? nowProvider,
    int deviationToleranceMinutes = 2,
  })  : _store = store ?? const SecurePrayerTimesStore(),
        _httpFetcher = httpFetcher ?? _defaultHttpsGetWithDate,
        _nowProvider = nowProvider ?? DateTime.now,
        _deviationToleranceMinutes = deviationToleranceMinutes;

  static final MersinDailyPrayerRefreshService instance =
      MersinDailyPrayerRefreshService();

  static const String _cacheMapKey = 'mersin_prayer_cache_map_v2';
  static const String _legacyCacheKey = MersinPrayerTimesService.cacheKey;
  static const String _alarmsKey = MersinPrayerTimesService.alarmsKey;
  static const int maxCachedDays = 30;
  static const int clockSkewThresholdSeconds = 120;

  final PrayerTimesKeyValueStore _store;
  final MersinDetailedHttpFetcher _httpFetcher;
  final DateTime Function() _nowProvider;
  final int _deviationToleranceMinutes;

  String? _lastRefreshedDayKey;
  Future<MersinRefreshSnapshot>? _inFlight;
  Timer? _midnightTimer;
  MersinRefreshSnapshot? _latestSnapshot;
  MersinDistrict _district = MersinDistrict.akdeniz;

  MersinRefreshSnapshot? get latestSnapshot => _latestSnapshot;
  String? get lastRefreshedDayKey => _lastRefreshedDayKey;
  MersinDistrict get district => _district;

  Future<MersinRefreshSnapshot> setDistrict(
    MersinDistrict nextDistrict, {
    bool rescheduleAlarms = true,
  }) {
    _district = nextDistrict;
    _lastRefreshedDayKey = null;
    return checkAndRefreshIfNeeded(
      force: true,
      rescheduleAlarms: rescheduleAlarms,
    );
  }

  static Future<({String body, DateTime? serverDateUtc})> _defaultHttpsGetWithDate(
    Uri uri,
  ) async {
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
      DateTime? serverDateUtc;
      final dateHeader = response.headers.value(HttpHeaders.dateHeader);
      if (dateHeader != null && dateHeader.isNotEmpty) {
        try {
          serverDateUtc = HttpDate.parse(dateHeader).toUtc();
        } catch (_) {
          serverDateUtc = null;
        }
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      return (body: body, serverDateUtc: serverDateUtc);
    } finally {
      client.close(force: true);
    }
  }

  /// Starts the Mersin `00:01` daily rollover timer (reschedules itself every day).
  void startDailyScheduler({
    void Function(MersinRefreshSnapshot snapshot)? onRefreshed,
    bool hideIdentity = false,
  }) {
    _midnightTimer?.cancel();
    final now = _nowProvider();
    final wait = SolarCalculationService.durationUntilNextRefresh(now);
    _midnightTimer = Timer(wait, () async {
      StructuredLogger.info(
        'prayer.refresh',
        'Mersin 00:01 daily refresh triggered.',
      );
      final snap = await checkAndRefreshIfNeeded(
        force: true,
        rescheduleAlarms: true,
        hideIdentity: hideIdentity,
      );
      onRefreshed?.call(snap);
      startDailyScheduler(
        onRefreshed: onRefreshed,
        hideIdentity: hideIdentity,
      );
    });
  }

  void stopDailyScheduler() {
    _midnightTimer?.cancel();
    _midnightTimer = null;
  }

  /// Checks whether the Mersin (`Europe/Istanbul`) calendar day rolled over or
  /// cache is missing. Guards against duplicate concurrent API requests with
  /// `_lastRefreshedDayKey` and `_inFlight`.
  Future<MersinRefreshSnapshot> checkAndRefreshIfNeeded({
    bool force = false,
    bool rescheduleAlarms = false,
    bool hideIdentity = false,
    DateTime? overrideNow,
  }) {
    final nowUtc = (overrideNow ?? _nowProvider()).toUtc();
    final todayKey = SolarCalculationService.mersinDateKey(nowUtc);

    if (!force &&
        _lastRefreshedDayKey == todayKey &&
        _latestSnapshot != null &&
        _latestSnapshot!.hasData) {
      return Future<MersinRefreshSnapshot>.value(_latestSnapshot!);
    }

    if (_inFlight != null) {
      return _inFlight!;
    }

    final future = _performRefresh(
      nowUtc: nowUtc,
      todayKey: todayKey,
      force: force,
      rescheduleAlarms: rescheduleAlarms,
      hideIdentity: hideIdentity,
    );
    _inFlight = future;
    future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
    return future;
  }

  Future<MersinRefreshSnapshot> _performRefresh({
    required DateTime nowUtc,
    required String todayKey,
    required bool force,
    required bool rescheduleAlarms,
    required bool hideIdentity,
  }) async {
    final cacheMap = await _loadCacheMap();
    final todayCached = cacheMap[todayKey];
    final lastVerified = _pickLatestVerified(cacheMap);

    if (!force && todayCached != null) {
      final report = SolarCalculationService.validateAgainstSolar(
        apiTimings: todayCached,
        referenceDateUtc: nowUtc,
        toleranceMinutes: _deviationToleranceMinutes,
      );
      _lastRefreshedDayKey = todayKey;
      final snap = MersinRefreshSnapshot(
        timings: todayCached,
        isFromCache: false,
        hasDeviationWarning: report.hasWarning,
        maxDeviationMinutes: report.maxDeviationMinutes,
        hasClockSkewWarning: false,
        clockSkewSeconds: 0,
      );
      _latestSnapshot = snap;
      if (rescheduleAlarms) {
        await _resyncAlarms(todayCached, hideIdentity: hideIdentity);
      }
      return snap;
    }

    try {
      final response = await _httpFetcher(
        MersinPrayerTimesService.endpointForDistrict(_district),
      );
      final parsed = MersinPrayerTimesService.parseAlAdhanJson(
        response.body,
        now: SolarCalculationService.toMersinWallClock(nowUtc),
      );
      final lockedTimings = MersinDayTimings(
        dateKey: todayKey,
        gregorianDisplay: parsed.gregorianDisplay,
        hijriDisplay: parsed.hijriDisplay,
        methodName: parsed.methodName,
        fetchedAtMs: nowUtc.millisecondsSinceEpoch,
        times: parsed.times,
      );

      final skewSec = response.serverDateUtc != null
          ? response.serverDateUtc!.difference(nowUtc).inSeconds.abs()
          : 0;
      final hasClockSkew = skewSec > clockSkewThresholdSeconds;
      if (hasClockSkew) {
        StructuredLogger.warn(
          'prayer.clock_skew',
          'Device clock differs from HTTPS Date header by ${skewSec}s.',
        );
      }

      final report = SolarCalculationService.validateAgainstSolar(
        apiTimings: lockedTimings,
        referenceDateUtc: nowUtc,
        toleranceMinutes: _deviationToleranceMinutes,
      );

      if (report.hasWarning && lastVerified != null) {
        StructuredLogger.warn(
          'prayer.deviation',
          'API deviated by ${report.maxDeviationMinutes} min from Mersin solar calculation; keeping verified cache.',
        );
        final snap = MersinRefreshSnapshot(
          timings: lastVerified,
          isFromCache: true,
          hasDeviationWarning: true,
          maxDeviationMinutes: report.maxDeviationMinutes,
          hasClockSkewWarning: hasClockSkew,
          clockSkewSeconds: skewSec,
          errorMessage:
              'Sapma uyarısı (${report.maxDeviationMinutes} dk): son doğrulanmış vakit korunuyor.',
        );
        _latestSnapshot = snap;
        return snap;
      }

      cacheMap[todayKey] = lockedTimings;
      _pruneCache(cacheMap);
      await _saveCacheMap(cacheMap);
      await _store.write(_legacyCacheKey, jsonEncode(lockedTimings.toJson()));
      _lastRefreshedDayKey = todayKey;

      if (rescheduleAlarms) {
        await _resyncAlarms(lockedTimings, hideIdentity: hideIdentity);
      }

      final snap = MersinRefreshSnapshot(
        timings: lockedTimings,
        isFromCache: false,
        hasDeviationWarning: report.hasWarning,
        maxDeviationMinutes: report.maxDeviationMinutes,
        hasClockSkewWarning: hasClockSkew,
        clockSkewSeconds: skewSec,
        errorMessage: report.hasWarning
            ? 'Doğrulanıyor: astronomik fark ${report.maxDeviationMinutes} dk.'
            : null,
      );
      _latestSnapshot = snap;
      return snap;
    } catch (_) {
      final fallback = todayCached ?? lastVerified;
      StructuredLogger.warn(
        'prayer.offline_fallback',
        fallback != null
            ? 'Network unavailable; serving cached Mersin timings.'
            : 'Network unavailable and no cached Mersin timings found.',
      );
      final snap = MersinRefreshSnapshot(
        timings: fallback,
        isFromCache: true,
        hasDeviationWarning: false,
        maxDeviationMinutes: 0,
        hasClockSkewWarning: false,
        clockSkewSeconds: 0,
        errorMessage: fallback != null
            ? 'Çevrimdışı mod: son doğrulanmış Mersin vakitleri gösteriliyor.'
            : 'Mersin vakitleri alınamadı. İnternet bağlantınızı kontrol edin.',
      );
      _latestSnapshot = snap;
      return snap;
    }
  }

  /// Generates an offline 30-day astronomical fallback table for Mersin if needed.
  Map<String, Map<MersinPrayerSlot, MersinPrayerTime>> buildOffline30DaySolarPlan({
    DateTime? startUtc,
    int days = 30,
  }) {
    final base = (startUtc ?? _nowProvider()).toUtc();
    final map = <String, Map<MersinPrayerSlot, MersinPrayerTime>>{};
    for (int i = 0; i < days; i++) {
      final target = base.add(Duration(days: i));
      final key = SolarCalculationService.mersinDateKey(target);
      map[key] = SolarCalculationService.calculateMersinTimes(
        anyDateInMersin: target,
      );
    }
    return map;
  }

  Future<Set<MersinPrayerSlot>> loadEnabledAlarms() async {
    try {
      final raw = await _store.read(_alarmsKey);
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
      _alarmsKey,
      jsonEncode(current.map((s) => s.slotId).toList()..sort()),
    );
    return current;
  }

  Future<void> _resyncAlarms(
    MersinDayTimings timings, {
    required bool hideIdentity,
  }) async {
    final alarms = await loadEnabledAlarms();
    for (final slot in alarms) {
      final t = timings[slot];
      if (t == null) continue;
      await NotificationService.instance.schedulePrayerTimeAlarm(
        slotId: slot.slotId,
        label: slot.label,
        hour: t.hour,
        minute: t.minute,
        hideIdentity: hideIdentity,
      );
    }
  }

  Future<Map<String, MersinDayTimings>> _loadCacheMap() async {
    final out = <String, MersinDayTimings>{};
    try {
      final raw = await _store.read(_cacheMapKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          for (final entry in decoded.entries) {
            if (entry.value is Map<String, dynamic>) {
              final item =
                  MersinDayTimings.fromJson(entry.value as Map<String, dynamic>);
              if (item != null) out[entry.key] = item;
            }
          }
        }
      }
      if (out.isEmpty) {
        final legacyRaw = await _store.read(_legacyCacheKey);
        if (legacyRaw != null && legacyRaw.isNotEmpty) {
          final decoded = jsonDecode(legacyRaw);
          if (decoded is Map<String, dynamic>) {
            final legacy = MersinDayTimings.fromJson(decoded);
            if (legacy != null) out[legacy.dateKey] = legacy;
          }
        }
      }
    } catch (_) {
      return out;
    }
    return out;
  }

  Future<void> _saveCacheMap(Map<String, MersinDayTimings> map) async {
    final encoded = jsonEncode(
      map.map((key, value) => MapEntry(key, value.toJson())),
    );
    await _store.write(_cacheMapKey, encoded);
  }

  void _pruneCache(Map<String, MersinDayTimings> map) {
    if (map.length <= maxCachedDays) return;
    final keys = map.keys.toList()..sort();
    while (keys.length > maxCachedDays) {
      map.remove(keys.removeAt(0));
    }
  }

  MersinDayTimings? _pickLatestVerified(Map<String, MersinDayTimings> map) {
    if (map.isEmpty) return null;
    final keys = map.keys.toList()..sort();
    return map[keys.last];
  }
}
