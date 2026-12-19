import '../models/kaza_models.dart';
import 'islamic_calendar_service.dart';

class CalculationService {
  const CalculationService._();

  static const List<String> _weekdayShortTr = [
    'Pzt',
    'Sal',
    'Çar',
    'Per',
    'Cum',
    'Cmt',
    'Paz',
  ];

  /// Computes complete debt statistics dynamically.
  /// Supports unlimited custom debt days (e.g. 1883, 2000, 3650, etc.),
  /// streak freeze bridging, 12-week heatmap with Islamic calendar highlights,
  /// weekly pace coaching, and next incomplete tracking day lookup.
  static DebtSummary calculateSummary({
    required DebtSettings settings,
    required Map<String, PrayerMark> marks,
    Set<String> frozenDateKeys = const {},
    DateTime? now,
  }) {
    final referenceNow = now ?? DateTime.now();
    final today = DateTime(referenceNow.year, referenceNow.month, referenceNow.day);
    final totalDebtDays = settings.totalDebtDays < 1 ? 1 : settings.totalDebtDays;
    final dailyTarget = settings.dailyTarget < 1 ? 1 : settings.dailyTarget;
    final prayersPerDay = settings.prayersPerDay;

    final fullTrackingDays = totalDebtDays ~/ dailyTarget;
    final remainderDebtDays = totalDebtDays % dailyTarget;
    final totalTrackingDays = fullTrackingDays + (remainderDebtDays > 0 ? 1 : 0);
    final totalPrayerDebt = totalDebtDays * prayersPerDay;

    final activePrayers = PrayerType.activePrayers(
      includeVitir: settings.includeVitir,
    );
    final activePrayerIds = activePrayers.map((p) => p.id).toSet();

    int completedPrayerCount = 0;
    final Map<int, int> perDayCount = {};
    final Map<String, int> perPrayerCount = {};
    final Map<DateTime, int> perCalendarDayCount = {};

    for (final mark in marks.values) {
      if (!activePrayerIds.contains(mark.prayer.id)) continue;
      if (mark.dayNumber < 1 || mark.dayNumber > totalTrackingDays) continue;

      completedPrayerCount += 1;
      perDayCount[mark.dayNumber] = (perDayCount[mark.dayNumber] ?? 0) + 1;
      perPrayerCount[mark.prayer.id] = (perPrayerCount[mark.prayer.id] ?? 0) + 1;

      final dt = DateTime.fromMillisecondsSinceEpoch(mark.markedAtEpochMs);
      final normalized = DateTime(dt.year, dt.month, dt.day);
      perCalendarDayCount[normalized] = (perCalendarDayCount[normalized] ?? 0) + 1;
    }

    int completedTrackingDays = 0;
    int nextIncompleteDay = 1;
    bool foundNextIncomplete = false;
    for (int d = 1; d <= totalTrackingDays; d += 1) {
      final requiredSlotsForDay = slotsRequiredForDay(
        dayNumber: d,
        settings: settings,
        fullTrackingDays: fullTrackingDays,
        remainderDebtDays: remainderDebtDays,
      );
      final totalSlotsForDay = requiredSlotsForDay * prayersPerDay;
      if ((perDayCount[d] ?? 0) >= totalSlotsForDay) {
        completedTrackingDays += 1;
      } else if (!foundNextIncomplete) {
        nextIncompleteDay = d;
        foundNextIncomplete = true;
      }
    }
    if (!foundNextIncomplete) {
      nextIncompleteDay = totalTrackingDays;
    }

    final remainingPrayerCount =
        (totalPrayerDebt - completedPrayerCount).clamp(0, totalPrayerDebt);
    final remainingTrackingDays =
        (totalTrackingDays - completedTrackingDays).clamp(0, totalTrackingDays);
    final completionPercent = totalPrayerDebt == 0
        ? 0.0
        : (completedPrayerCount / totalPrayerDebt * 100).clamp(0.0, 100.0);

    final frozenDates = <DateTime>{};
    for (final key in frozenDateKeys) {
      final parsed = _parseDateKey(key);
      if (parsed != null) frozenDates.add(parsed);
    }

    final streaks = _computeStreaks(
      activeDays: perCalendarDayCount.keys.toSet(),
      frozenDays: frozenDates,
      now: referenceNow,
    );

    final currentMonthPrefix =
        '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-';
    final usedFreezesCount =
        frozenDateKeys.where((k) => k.startsWith(currentMonthPrefix)).length;
    final remainingFreezesCount =
        (settings.streakFreezeAllowance - usedFreezesCount).clamp(0, settings.streakFreezeAllowance);

    final last7Days = <DailyActivityPoint>[];
    int last7DaysPrayers = 0;
    for (int offset = 6; offset >= 0; offset -= 1) {
      final dayDate = today.subtract(Duration(days: offset));
      final count = perCalendarDayCount[dayDate] ?? 0;
      last7DaysPrayers += count;
      final label = offset == 0 ? 'Bug' : _weekdayShortTr[dayDate.weekday - 1];
      last7Days.add(
        DailyActivityPoint(date: dayDate, shortLabel: label, count: count),
      );
    }

    final heatmapCells = <HeatmapCell>[];
    for (int offset = 83; offset >= 0; offset -= 1) {
      final dayDate = today.subtract(Duration(days: offset));
      final dateKey = IslamicCalendarService.formatDateKey(dayDate);
      final special = IslamicCalendarService.lookup(dayDate);
      heatmapCells.add(
        HeatmapCell(
          date: dayDate,
          dateKey: dateKey,
          count: perCalendarDayCount[dayDate] ?? 0,
          isFrozen: frozenDateKeys.contains(dateKey),
          isFriday: IslamicCalendarService.isFriday(dayDate),
          specialLabel: special?.label,
          specialKind: special?.kind,
        ),
      );
    }

    final todayPrayersCount = perCalendarDayCount[today] ?? 0;
    final expectedPrayersPerDay = dailyTarget * prayersPerDay;
    final dailyVelocity = last7DaysPrayers / 7.0;
    final weeklyVelocity = last7DaysPrayers.toDouble();

    final weeklyGoal = settings.weeklyGoalMinPrayers > 0
        ? settings.weeklyGoalMinPrayers
        : expectedPrayersPerDay * 5;
    final WeeklyPaceStatus weeklyPaceStatus;
    if (last7DaysPrayers >= (weeklyGoal * 1.15).round()) {
      weeklyPaceStatus = WeeklyPaceStatus.ahead;
    } else if (last7DaysPrayers >= weeklyGoal) {
      weeklyPaceStatus = WeeklyPaceStatus.onTrack;
    } else {
      weeklyPaceStatus = WeeklyPaceStatus.behind;
    }

    DateTime? estimatedFinishDate;
    if (remainingPrayerCount == 0) {
      estimatedFinishDate = today;
    } else {
      final activeDaysInLast7 = last7Days.where((d) => d.count > 0).length;
      final pace = activeDaysInLast7 >= 3 && dailyVelocity >= 1
          ? dailyVelocity
          : expectedPrayersPerDay.toDouble();
      final daysNeeded = (remainingPrayerCount / pace).ceil();
      estimatedFinishDate = today.add(Duration(days: daysNeeded));
    }

    final rawMilestones = <int>[
      50,
      100,
      200,
      300,
      500,
      1000,
      totalTrackingDays,
    ];
    final uniqueTargets = rawMilestones
        .where((t) => t > 0 && t <= totalTrackingDays)
        .toSet()
        .toList()
      ..sort();

    final milestones = uniqueTargets.map((target) {
      final String label;
      if (target == totalTrackingDays) {
        label = 'Tüm Borç ($totalTrackingDays Gün)';
      } else if (target == 200) {
        label = '1. Büyük Aşama (200 Gün)';
      } else if (target == 50) {
        label = 'İlk Adım (50 Gün)';
      } else {
        label = 'Ara Hedef ($target Gün)';
      }
      return MilestoneProgress(
        targetDays: target,
        label: label,
        completedDays: completedTrackingDays,
      );
    }).toList();

    final prayerBreakdown = activePrayers
        .map(
          (prayer) => PrayerBreakdown(
            prayer: prayer,
            completed: perPrayerCount[prayer.id] ?? 0,
            total: totalDebtDays,
          ),
        )
        .toList();

    return DebtSummary(
      totalDebtDays: totalDebtDays,
      dailyTarget: dailyTarget,
      fullTrackingDays: fullTrackingDays,
      remainderDebtDays: remainderDebtDays,
      totalTrackingDays: totalTrackingDays,
      prayersPerDay: prayersPerDay,
      totalPrayerDebt: totalPrayerDebt,
      completedPrayerCount: completedPrayerCount,
      remainingPrayerCount: remainingPrayerCount,
      completedTrackingDays: completedTrackingDays,
      remainingTrackingDays: remainingTrackingDays,
      completionPercent: completionPercent,
      currentStreakDays: streaks.current,
      bestStreakDays: streaks.best,
      usedFreezesCount: usedFreezesCount,
      remainingFreezesCount: remainingFreezesCount,
      dailyVelocity: dailyVelocity,
      weeklyVelocity: weeklyVelocity,
      weeklyPaceStatus: weeklyPaceStatus,
      estimatedFinishDate: estimatedFinishDate,
      milestones: milestones,
      prayerBreakdown: prayerBreakdown,
      last7Days: last7Days,
      heatmapCells: heatmapCells,
      todayPrayersCount: todayPrayersCount,
      nextIncompleteDay: nextIncompleteDay,
    );
  }

  /// Smart Kaza Calculator with age/puberty/regular/travel/custom deductions
  /// plus "günde +1/+2/+3 vakit eklersem ne kadar erken biter?" simulations.
  static CalculatorResult calculateCustomDebt(
    CalculatorInput input, {
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final rawYears = (input.currentAge - input.pubertyAge).clamp(0, 100).toDouble();
    final effectiveYears = (rawYears - input.startDelayYears).clamp(0.0, 100.0);
    final grossDays = (effectiveYears * 365).round();
    final regularDays = (input.regularYears * 365).round();
    final deductedDays = (regularDays + input.travelDays + input.customDeductionDays)
        .clamp(0, grossDays);
    final netDebtDays = (grossDays - deductedDays).clamp(0, 99999);
    final prayersPerDay = input.includeVitir ? 6 : 5;
    final totalPrayers = netDebtDays * prayersPerDay;
    final slots = input.dailyTargetSlots < 1 ? 1 : input.dailyTargetSlots;
    final trackingDays = (netDebtDays / slots).ceil();

    final basePrayersPerDay = slots * prayersPerDay;
    final baseDaysNeeded = basePrayersPerDay <= 0
        ? 0
        : (totalPrayers / basePrayersPerDay).ceil();
    final baseFinishDate = today.add(Duration(days: baseDaysNeeded));

    final simulations = <int>[1, 2, 3, 5].map((extra) {
      final pace = basePrayersPerDay + extra;
      final daysNeeded = pace <= 0 ? 0 : (totalPrayers / pace).ceil();
      final daysSaved = (baseDaysNeeded - daysNeeded).clamp(0, baseDaysNeeded);
      return ExtraDailySimulation(
        extraPrayersPerDay: extra,
        daysNeeded: daysNeeded,
        daysSaved: daysSaved,
        estimatedDate: today.add(Duration(days: daysNeeded)),
      );
    }).toList();

    return CalculatorResult(
      grossDays: grossDays,
      deductedDays: deductedDays,
      netDebtDays: netDebtDays,
      totalPrayers: totalPrayers,
      trackingDays: trackingDays,
      baseFinishDate: baseFinishDate,
      simulations: simulations,
    );
  }

  /// What-if simulator directly against remaining debt prayers.
  static List<ExtraDailySimulation> simulateRemainingDebt({
    required int remainingPrayers,
    required int dailyTargetPrayers,
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final basePace = dailyTargetPrayers < 1 ? 1 : dailyTargetPrayers;
    final baseDays = remainingPrayers <= 0 ? 0 : (remainingPrayers / basePace).ceil();

    return <int>[1, 2, 3, 5].map((extra) {
      final pace = basePace + extra;
      final daysNeeded = remainingPrayers <= 0 ? 0 : (remainingPrayers / pace).ceil();
      return ExtraDailySimulation(
        extraPrayersPerDay: extra,
        daysNeeded: daysNeeded,
        daysSaved: (baseDays - daysNeeded).clamp(0, baseDays),
        estimatedDate: today.add(Duration(days: daysNeeded)),
      );
    }).toList();
  }

  /// On the final remainder day (e.g. day 667 when 2000 % 3 == 2), only 2 boxes are required.
  static int slotsRequiredForDay({
    required int dayNumber,
    required DebtSettings settings,
    int? fullTrackingDays,
    int? remainderDebtDays,
  }) {
    final full = fullTrackingDays ?? (settings.totalDebtDays ~/ settings.dailyTarget);
    final rem = remainderDebtDays ?? (settings.totalDebtDays % settings.dailyTarget);
    if (rem > 0 && dayNumber == full + 1) {
      return rem;
    }
    return settings.dailyTarget;
  }

  static DateTime? _parseDateKey(String key) {
    final parts = key.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }

  static DateTime _toUtcDay(DateTime dt) => DateTime.utc(dt.year, dt.month, dt.day);

  static ({int current, int best}) _computeStreaks({
    required Set<DateTime> activeDays,
    required Set<DateTime> frozenDays,
    required DateTime now,
  }) {
    if (activeDays.isEmpty) return (current: 0, best: 0);

    final utcActive = activeDays.map(_toUtcDay).toSet();
    final utcFrozen = frozenDays.map(_toUtcDay).toSet();
    final bridged = <DateTime>{...utcActive, ...utcFrozen};
    final sortedActive = utcActive.toList()..sort();

    int best = 1;
    int run = 1;
    for (int i = 1; i < sortedActive.length; i += 1) {
      final prev = sortedActive[i - 1];
      final curr = sortedActive[i];
      final diff = curr.difference(prev).inDays;
      if (diff == 1) {
        run += 1;
      } else if (diff > 1) {
        bool allFrozen = true;
        for (int step = 1; step < diff; step += 1) {
          if (!utcFrozen.contains(prev.add(Duration(days: step)))) {
            allFrozen = false;
            break;
          }
        }
        run = allFrozen ? run + 1 : 1;
      }
      if (run > best) best = run;
    }

    final today = _toUtcDay(now);
    final yesterday = today.subtract(const Duration(days: 1));
    int current = 0;
    DateTime? cursor;

    if (utcActive.contains(today)) {
      cursor = today;
    } else if (bridged.contains(yesterday)) {
      cursor = yesterday;
    }

    while (cursor != null && bridged.contains(cursor)) {
      if (utcActive.contains(cursor)) {
        current += 1;
      }
      final prev = cursor.subtract(const Duration(days: 1));
      cursor = bridged.contains(prev) ? prev : null;
    }

    return (current: current, best: best);
  }
}
