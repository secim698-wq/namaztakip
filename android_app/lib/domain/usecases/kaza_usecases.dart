import '../../data/repositories/kaza_repository.dart';
import '../../models/kaza_models.dart';
import '../../services/backup_crypto_service.dart';
import '../../services/calculation_service.dart';
import '../../services/islamic_calendar_service.dart';

/// Pure domain use case computing a full debt plan with date-range,
/// travel/mazeret deductions, and extra-daily-prayer finish projections.
class CalculateDebtPlanUseCase {
  const CalculateDebtPlanUseCase();

  CalculatorResult call({
    required CalculatorInput input,
    DateTime? now,
  }) {
    return CalculationService.calculateCustomDebt(input, now: now);
  }

  CalculatorResult fromDateRange({
    required DateTime startDate,
    required DateTime endDate,
    int travelDays = 0,
    int excusedDays = 0,
    int dailyTargetSlots = 3,
    bool includeVitir = false,
    DateTime? now,
  }) {
    final normalizedStart = DateTime.utc(startDate.year, startDate.month, startDate.day);
    final normalizedEnd = DateTime.utc(endDate.year, endDate.month, endDate.day);
    final spanDays = normalizedEnd.isBefore(normalizedStart)
        ? 0
        : normalizedEnd.difference(normalizedStart).inDays + 1;
    final grossYears = spanDays / 365.0;
    return CalculationService.calculateCustomDebt(
      CalculatorInput(
        currentAge: (14 + grossYears).round(),
        pubertyAge: 14,
        regularYears: 0,
        travelDays: travelDays.clamp(0, spanDays),
        customDeductionDays: excusedDays.clamp(0, spanDays),
        dailyTargetSlots: dailyTargetSlots.clamp(1, 20),
        includeVitir: includeVitir,
      ),
      now: now,
    );
  }
}

/// Transactional bulk deduction use case with over-deduction guards.
class BulkDeductUseCase {
  const BulkDeductUseCase(this._repository);

  final KazaRepository _repository;

  Future<BulkDeductionResult> completeDayRange({
    required int startDay,
    required int dayCount,
    required DebtSettings settings,
  }) {
    final safeStart = startDay < 1 ? 1 : startDay;
    final full = settings.totalDebtDays ~/ settings.dailyTarget;
    final rem = settings.totalDebtDays % settings.dailyTarget;
    final maxDay = full + (rem > 0 ? 1 : 0);
    final days = <int>[];
    for (int i = 0; i < dayCount; i += 1) {
      final candidate = safeStart + i;
      if (candidate > maxDay) break;
      days.add(candidate);
    }
    final prayers = PrayerType.activePrayers(includeVitir: settings.includeVitir);
    return _repository.bulkCompleteDays(
      dayNumbers: days,
      settings: settings,
      prayers: prayers,
      colorHex: settings.activePenColorHex,
    );
  }

  Future<BulkDeductionResult> completeSinglePrayerBatch({
    required PrayerType prayer,
    required int count,
    required DebtSettings settings,
  }) {
    return _repository.bulkCompletePrayerAcrossDays(
      prayer: prayer,
      count: count,
      settings: settings,
      colorHex: settings.activePenColorHex,
    );
  }
}

/// Offline encrypted backup verification & non-destructive diff-merge use case.
class MergeBackupUseCase {
  const MergeBackupUseCase(this._repository);

  final KazaRepository _repository;

  Future<MergeResult> call({
    required String rawJson,
    String? passphrase,
  }) async {
    final plain = BackupCryptoService.decryptIfEncrypted(
      rawJson: rawJson,
      passphrase: passphrase,
    );
    return _repository.mergeBackupJson(plain);
  }
}

/// Monthly allowance-enforced streak freeze toggle use case.
class ManageStreakFreezeUseCase {
  const ManageStreakFreezeUseCase(this._repository);

  final KazaRepository _repository;

  Future<bool> toggle({
    required String dateKey,
    required int remainingAllowance,
    required Set<String> currentFreezes,
  }) async {
    final alreadyFrozen = currentFreezes.contains(dateKey);
    if (!alreadyFrozen && remainingAllowance <= 0) {
      return false;
    }
    return _repository.toggleStreakFreeze(dateKey);
  }
}

/// Resolves contextual Islamic calendar encouragement and reminder profile.
class ResolveIslamicProfileUseCase {
  const ResolveIslamicProfileUseCase();

  IslamicDayProfile? call({DateTime? date}) {
    return IslamicCalendarService.resolveProfile(date ?? DateTime.now());
  }
}
