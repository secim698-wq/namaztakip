import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../services/mersin_prayer_times_service.dart';
import 'mersin_daily_prayer_refresh_service.dart';
import 'solar_calculation_service.dart';

/// Live real-time clock controller locked strictly to Mersin (`Europe/Istanbul`, UTC+3).
/// - Never compares raw device-local `DateTime.now()` against prayer times.
/// - Ticks every 1 second via `Timer.periodic`.
/// - Detects exact `00:00:00` rollover and `yyyy-MM-dd` day-key change to trigger immediate refresh.
/// - Supports all 13 Mersin districts and 30-day rolling offline schedule generation.
class MersinLiveClockController extends ChangeNotifier {
  MersinLiveClockController({
    MersinDailyPrayerRefreshService? refreshService,
    DateTime Function()? utcNowProvider,
  })  : _refreshService = refreshService ?? MersinDailyPrayerRefreshService.instance,
        _utcNowProvider = utcNowProvider ?? (() => DateTime.now().toUtc()) {
    _nowUtc = _utcNowProvider().toUtc();
    _currentDateKey = SolarCalculationService.mersinDateKey(_nowUtc);
  }

  final MersinDailyPrayerRefreshService _refreshService;
  final DateTime Function() _utcNowProvider;

  Timer? _ticker;
  late DateTime _nowUtc;
  late String _currentDateKey;
  MersinDayTimings? _timings;
  bool _isFromCache = false;
  bool _hasDeviationWarning = false;
  bool _hasClockSkewWarning = false;
  int _clockSkewSeconds = 0;
  bool _loading = true;
  bool _refreshing = false;
  bool _disposed = false;
  String? _errorMessage;

  DateTime get nowUtc => _nowUtc;
  DateTime get mersinWallClock => SolarCalculationService.toMersinWallClock(_nowUtc);
  String get currentDateKey => _currentDateKey;
  MersinDistrict get district => _refreshService.district;
  MersinDayTimings? get timings => _timings;
  bool get isFromCache => _isFromCache;
  bool get hasDeviationWarning => _hasDeviationWarning;
  bool get hasClockSkewWarning => _hasClockSkewWarning;
  int get clockSkewSeconds => _clockSkewSeconds;
  bool get loading => _loading;
  bool get refreshing => _refreshing;
  String? get errorMessage => _errorMessage;

  String get formattedClock {
    final w = mersinWallClock;
    return '${w.hour.toString().padLeft(2, '0')}:'
        '${w.minute.toString().padLeft(2, '0')}:'
        '${w.second.toString().padLeft(2, '0')}';
  }

  NextPrayerCountdown? get nextPrayer {
    final t = _timings;
    if (t == null) return null;
    return MersinPrayerTimesService.computeNextPrayer(t, _nowUtc);
  }

  KerahatStatus? get kerahatStatus {
    final t = _timings;
    if (t == null) return null;
    return SolarCalculationService.evaluateKerahat(timings: t, anyNow: _nowUtc);
  }

  Future<void> start({bool hideIdentity = false}) async {
    await refresh(force: false, hideIdentity: hideIdentity);
    _refreshService.startDailyScheduler(
      hideIdentity: hideIdentity,
      onRefreshed: _applySnapshot,
    );
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      stepTick(hideIdentity: hideIdentity);
    });
  }

  /// Exposed for deterministic unit testing of `00:00:00` and `00:01` day rollover.
  bool stepTick({DateTime? overrideUtc, bool hideIdentity = false}) {
    if (_disposed) return false;
    final nextUtc = (overrideUtc ?? _utcNowProvider()).toUtc();
    final nextDayKey = SolarCalculationService.mersinDateKey(nextUtc);
    final rolledOverDay = nextDayKey != _currentDateKey ||
        (_timings != null && _timings!.dateKey != nextDayKey);
    _nowUtc = nextUtc;
    _currentDateKey = nextDayKey;

    final next = nextPrayer;
    final hitZero = next != null && next.remaining.inSeconds <= 0;
    notifyListeners();

    if ((rolledOverDay || hitZero) && !_refreshing) {
      unawaited(
        refresh(
          force: rolledOverDay,
          rescheduleAlarms: rolledOverDay,
          hideIdentity: hideIdentity,
        ),
      );
      return true;
    }
    return false;
  }

  Future<void> refresh({
    bool force = true,
    bool rescheduleAlarms = false,
    bool hideIdentity = false,
  }) async {
    if (_refreshing || _disposed) return;
    _refreshing = true;
    notifyListeners();
    try {
      final snap = await _refreshService.checkAndRefreshIfNeeded(
        force: force,
        rescheduleAlarms: rescheduleAlarms,
        hideIdentity: hideIdentity,
        overrideNow: _utcNowProvider().toUtc(),
      );
      _applySnapshot(snap);
    } finally {
      _refreshing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> selectDistrict(
    MersinDistrict nextDistrict, {
    bool hideIdentity = false,
  }) async {
    if (_disposed) return;
    _refreshing = true;
    notifyListeners();
    try {
      final snap = await _refreshService.setDistrict(
        nextDistrict,
        rescheduleAlarms: true,
      );
      _applySnapshot(snap);
    } finally {
      _refreshing = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Generates a 30-day rolling Mersin schedule for the active district (offline-ready).
  List<({String dateKey, Map<MersinPrayerSlot, MersinPrayerTime> times})>
      build30DayDistrictSchedule({DateTime? startUtc}) {
    final base = (startUtc ?? _nowUtc).toUtc();
    final d = district;
    final out = <({String dateKey, Map<MersinPrayerSlot, MersinPrayerTime> times})>[];
    for (int i = 0; i < 30; i++) {
      final target = base.add(Duration(days: i));
      out.add((
        dateKey: SolarCalculationService.mersinDateKey(target),
        times: SolarCalculationService.calculateMersinTimes(
          anyDateInMersin: target,
          latitude: d.latitude,
          longitude: d.longitude,
        ),
      ));
    }
    return out;
  }

  void _applySnapshot(MersinRefreshSnapshot snap) {
    if (_disposed) return;
    if (snap.timings != null) _timings = snap.timings;
    _isFromCache = snap.isFromCache;
    _hasDeviationWarning = snap.hasDeviationWarning;
    _hasClockSkewWarning = snap.hasClockSkewWarning;
    _clockSkewSeconds = snap.clockSkewSeconds;
    _errorMessage = snap.errorMessage;
    _loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    super.dispose();
  }
}
