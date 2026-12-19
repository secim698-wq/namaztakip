import '../../models/kaza_models.dart';

/// Storage abstraction decoupling business use cases from SQLite (`DatabaseHelper`).
abstract class KazaRepository {
  Future<DebtSettings> loadSettings();
  Future<void> saveSettings(DebtSettings settings);
  Future<Map<String, PrayerMark>> loadAllMarks();
  Future<Map<int, int>> loadMarksCountByDay();
  Future<Map<String, PrayerMark>> loadMarksForDayRange(int startDay, int endDay);
  Future<Map<int, DayNote>> loadAllNotes();
  Future<List<DayNote>> searchNotes({String? query, String? tag});
  Future<void> saveNote(int dayNumber, String noteText, {List<String> tags = const []});
  Future<Set<String>> loadStreakFreezes();
  Future<bool> toggleStreakFreeze(String dateKey);
  Future<List<HistoryEntry>> loadHistory({int limit = 100});
  Future<List<SavedSimulation>> loadSavedSimulations();
  Future<void> saveSimulation(SavedSimulation simulation);
  Future<void> deleteSimulation(int id);
  Future<void> toggleMark({
    required int dayNumber,
    required PrayerType prayer,
    required int slotIndex,
    required int colorHex,
  });
  Future<void> completeDaySet({
    required int dayNumber,
    required List<PrayerType> prayers,
    required int slotCount,
    required int colorHex,
  });
  Future<BulkDeductionResult> bulkCompleteDays({
    required List<int> dayNumbers,
    required DebtSettings settings,
    required List<PrayerType> prayers,
    required int colorHex,
  });
  Future<BulkDeductionResult> bulkCompletePrayerAcrossDays({
    required PrayerType prayer,
    required int count,
    required DebtSettings settings,
    required int colorHex,
  });
  Future<void> clearDayMarks(int dayNumber);
  Future<bool> undoLastAction({Duration? maxAge});
  Future<String> exportBackupJson();
  Future<String> exportCsvString();
  Future<void> recordBackupCompleted();
  Future<void> restoreBackupJson(String jsonString);
  Future<MergeResult> mergeBackupJson(String jsonString);
  Future<bool> verifyIntegrity();
}
