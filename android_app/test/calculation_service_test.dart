import 'package:flutter_test/flutter_test.dart';
import 'package:kaza_namazi_takip/models/kaza_models.dart';
import 'package:kaza_namazi_takip/services/backup_crypto_service.dart';
import 'package:kaza_namazi_takip/services/calculation_service.dart';
import 'package:kaza_namazi_takip/services/islamic_calendar_service.dart';

void main() {
  test('2000 debt days with dailyTarget 3 produces 666 full days + 2 remainder', () {
    const settings = DebtSettings(totalDebtDays: 2000, dailyTarget: 3);
    final summary = CalculationService.calculateSummary(
      settings: settings,
      marks: const {},
      now: DateTime(2026, 5, 1),
    );

    expect(summary.fullTrackingDays, 666);
    expect(summary.remainderDebtDays, 2);
    expect(summary.totalTrackingDays, 667);
    expect(summary.totalPrayerDebt, 10000);
    expect(
      CalculationService.slotsRequiredForDay(dayNumber: 667, settings: settings),
      2,
    );
  });

  test('Classic 1883 template produces 627 full days + 2 remainder (628 rows)', () {
    const settings = DebtSettings(totalDebtDays: 1883, dailyTarget: 3);
    final summary = CalculationService.calculateSummary(
      settings: settings,
      marks: const {},
      now: DateTime(2026, 5, 1),
    );

    expect(summary.fullTrackingDays, 627);
    expect(summary.remainderDebtDays, 2);
    expect(summary.totalTrackingDays, 628);
    expect(summary.totalPrayerDebt, 9415);
  });

  test('Streak freeze bridges a missed day cleanly', () {
    final now = DateTime(2026, 5, 10, 12);
    final marks = <String, PrayerMark>{
      '1:sabah:0': PrayerMark(
        dayNumber: 1,
        prayer: PrayerType.sabah,
        slotIndex: 0,
        colorHex: 0xFF881337,
        markedAtEpochMs: DateTime(2026, 5, 8, 9).millisecondsSinceEpoch,
      ),
      '2:sabah:0': PrayerMark(
        dayNumber: 2,
        prayer: PrayerType.sabah,
        slotIndex: 0,
        colorHex: 0xFF881337,
        markedAtEpochMs: DateTime(2026, 5, 10, 9).millisecondsSinceEpoch,
      ),
    };

    final withoutFreeze = CalculationService.calculateSummary(
      settings: const DebtSettings(totalDebtDays: 2000, dailyTarget: 3),
      marks: marks,
      now: now,
    );
    expect(withoutFreeze.currentStreakDays, 1);

    final withFreeze = CalculationService.calculateSummary(
      settings: const DebtSettings(totalDebtDays: 2000, dailyTarget: 3),
      marks: marks,
      frozenDateKeys: const {'2026-05-09'},
      now: now,
    );
    expect(withFreeze.currentStreakDays, 2);
    expect(withFreeze.usedFreezesCount, 1);
  });

  test('Smart Kaza Calculator deducts regular years and travel days', () {
    final result = CalculationService.calculateCustomDebt(
      const CalculatorInput(
        currentAge: 26,
        pubertyAge: 14,
        regularYears: 2,
        travelDays: 30,
        dailyTargetSlots: 3,
      ),
      now: DateTime(2026, 5, 1),
    );

    expect(result.grossDays, 12 * 365);
    expect(result.deductedDays, 2 * 365 + 30);
    expect(result.netDebtDays, 10 * 365 - 30);
    expect(result.simulations.length, 4);
    expect(result.simulations.first.daysSaved, greaterThan(0));
  });

  test('Islamic calendar service identifies Ramadan, Kandil, and Friday', () {
    expect(IslamicCalendarService.lookup(DateTime(2026, 2, 20))?.kind, 'ramazan');
    expect(IslamicCalendarService.lookup(DateTime(2026, 3, 16))?.label, 'Kadir Gecesi');
    expect(IslamicCalendarService.lookup(DateTime(2026, 5, 1))?.kind, 'cuma');
  });

  test('Encrypted backup round-trip succeeds and rejects wrong passphrase', () {
    const sample = '{"schema_version":3,"owner":"Nazdar","marks":[]}';
    final encrypted = BackupCryptoService.encryptJson(
      plainJson: sample,
      passphrase: 'nazdar-gizli-sifre',
    );
    expect(BackupCryptoService.isEncryptedEnvelope(encrypted), isTrue);
    expect(
      BackupCryptoService.decryptIfEncrypted(
        rawJson: encrypted,
        passphrase: 'nazdar-gizli-sifre',
      ),
      sample,
    );
    expect(
      () => BackupCryptoService.decryptIfEncrypted(
        rawJson: encrypted,
        passphrase: 'yanlis-sifre',
      ),
      throwsFormatException,
    );
  });
}
