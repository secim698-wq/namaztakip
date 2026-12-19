import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../data/database_helper.dart';
import '../data/repositories/kaza_repository.dart';
import '../domain/usecases/kaza_usecases.dart';
import '../models/kaza_models.dart';
import '../services/auth_admin_service.dart';
import '../services/backup_crypto_service.dart';
import '../services/calculation_service.dart';
import '../services/notification_service.dart';
import '../services/quick_bridge_service.dart';
import '../services/security_service.dart';

class KazaController extends ChangeNotifier {
  KazaController({KazaRepository? repository})
      : _repo = repository ?? DatabaseHelper.instance {
    _bulkDeduct = BulkDeductUseCase(_repo);
    _mergeBackup = MergeBackupUseCase(_repo);
    _streakFreeze = ManageStreakFreezeUseCase(_repo);
  }

  final KazaRepository _repo;
  late final BulkDeductUseCase _bulkDeduct;
  late final MergeBackupUseCase _mergeBackup;
  late final ManageStreakFreezeUseCase _streakFreeze;
  final CalculateDebtPlanUseCase calculateDebtPlan = const CalculateDebtPlanUseCase();
  final ResolveIslamicProfileUseCase _islamicProfile = const ResolveIslamicProfileUseCase();

  final SecurityService _security = SecurityService.instance;
  final NotificationService _notifications = NotificationService.instance;
  final QuickBridgeService _quickBridge = QuickBridgeService.instance;
  final AuthAdminService authAdmin = AuthAdminService.instance;
  final List<EnvelopeMetadataRecord> envelopeMetadata = [];

  bool isLoading = true;
  bool isLocked = false;
  bool isDecoyActive = false;
  bool hasPinConfigured = false;
  bool canUseBiometrics = false;
  bool shouldShowWelcomeCard = false;
  bool dbIntegrityOk = true;

  DebtSettings settings = const DebtSettings();
  Map<String, PrayerMark> marks = {};
  Map<int, int> dayCounts = {};
  Map<int, DayNote> notes = {};
  Set<String> streakFreezes = {};
  List<HistoryEntry> history = [];
  List<SavedSimulation> savedSimulations = [];
  DebtSummary? summary;
  IslamicDayProfile? todayIslamicProfile;
  NotificationScheduleResult? lastNotificationResult;

  Future<void> initialize() async {
    isLoading = true;
    notifyListeners();

    await _notifications.initialize();
    dbIntegrityOk = await _repo.verifyIntegrity();
    settings = await _repo.loadSettings();
    marks = await _repo.loadAllMarks();
    dayCounts = await _repo.loadMarksCountByDay();
    notes = await _repo.loadAllNotes();
    streakFreezes = await _repo.loadStreakFreezes();
    history = await _repo.loadHistory();
    savedSimulations = await _repo.loadSavedSimulations();
    hasPinConfigured = await _security.hasPin();
    canUseBiometrics = await _security.canCheckBiometrics();
    await authAdmin.loadPermissions();
    todayIslamicProfile = _islamicProfile();

    isLocked = settings.pinLockEnabled || settings.biometricEnabled;
    isDecoyActive = isLocked && settings.decoyModeEnabled;
    shouldShowWelcomeCard = !isLocked && settings.showGiftBanner && marks.isEmpty;

    await _syncSecureWindow();

    final pendingDays = await _quickBridge.consumePendingQuickCompleteDays();
    if (pendingDays.isNotEmpty) {
      final prayers = PrayerType.activePrayers(includeVitir: settings.includeVitir);
      for (final day in pendingDays) {
        final requiredSlots = CalculationService.slotsRequiredForDay(
          dayNumber: day,
          settings: settings,
        );
        await _repo.completeDaySet(
          dayNumber: day,
          prayers: prayers,
          slotCount: requiredSlots,
          colorHex: settings.activePenColorHex,
        );
      }
      marks = await _repo.loadAllMarks();
      dayCounts = await _repo.loadMarksCountByDay();
      history = await _repo.loadHistory();
    }

    _recomputeSummary();
    await _quickBridge.syncWidgetState(
      settings: settings,
      summary: summary!,
      privacyLocked: isLocked || isDecoyActive,
    );
    isLoading = false;
    notifyListeners();
  }

  Future<void> _syncSecureWindow() async {
    final shouldSecure = isLocked || isDecoyActive || settings.secureScreenEnabled;
    await _quickBridge.setSecureWindow(shouldSecure);
  }

  void _recomputeSummary() {
    summary = CalculationService.calculateSummary(
      settings: settings,
      marks: marks,
      frozenDateKeys: streakFreezes,
    );
    todayIslamicProfile = _islamicProfile();
  }

  Future<void> _reloadData() async {
    marks = await _repo.loadAllMarks();
    dayCounts = await _repo.loadMarksCountByDay();
    notes = await _repo.loadAllNotes();
    streakFreezes = await _repo.loadStreakFreezes();
    history = await _repo.loadHistory();
    savedSimulations = await _repo.loadSavedSimulations();
    _recomputeSummary();
    await _quickBridge.syncWidgetState(
      settings: settings,
      summary: summary!,
      privacyLocked: isLocked || isDecoyActive,
    );
    notifyListeners();
  }

  void notifyAuthChanged() {
    notifyListeners();
  }

  void recordEnvelopeMetadata(EnvelopeMetadataRecord record) {
    envelopeMetadata.removeWhere((r) => r.msgId == record.msgId);
    envelopeMetadata.insert(0, record);
    notifyListeners();
  }

  void removeEnvelopeMetadata(String msgId) {
    if (authAdmin.currentSession?.isAdmin != true) {
      throw const AuthAccessException(
        'Zarf kaydı silmek için yönetici yetkisi gereklidir.',
      );
    }
    envelopeMetadata.removeWhere((r) => r.msgId == msgId);
    notifyListeners();
  }

  void dismissWelcomeCard() {
    shouldShowWelcomeCard = false;
    notifyListeners();
  }

  void openWelcomeCard() {
    shouldShowWelcomeCard = true;
    notifyListeners();
  }

  void exitDecoyToLockScreen() {
    isDecoyActive = false;
    _syncSecureWindow();
    if (summary != null) {
      _quickBridge.syncWidgetState(
        settings: settings,
        summary: summary!,
        privacyLocked: isLocked,
      );
    }
    notifyListeners();
  }

  void enterDecoyScreen() {
    isDecoyActive = true;
    _syncSecureWindow();
    if (summary != null) {
      _quickBridge.syncWidgetState(
        settings: settings,
        summary: summary!,
        privacyLocked: true,
      );
    }
    notifyListeners();
  }

  void lockAppNow() {
    if (settings.pinLockEnabled || settings.biometricEnabled) {
      isLocked = true;
      isDecoyActive = settings.decoyModeEnabled;
      _syncSecureWindow();
      if (summary != null) {
        _quickBridge.syncWidgetState(
          settings: settings,
          summary: summary!,
          privacyLocked: true,
        );
      }
      notifyListeners();
    }
  }

  Future<void> _triggerFeedback() async {
    if (settings.hapticEnabled) {
      await HapticFeedback.lightImpact();
    }
    if (settings.soundEnabled) {
      await SystemSound.play(SystemSoundType.click);
    }
  }

  Future<void> toggleMark({
    required int dayNumber,
    required PrayerType prayer,
    required int slotIndex,
  }) async {
    await _triggerFeedback();
    await _repo.toggleMark(
      dayNumber: dayNumber,
      prayer: prayer,
      slotIndex: slotIndex,
      colorHex: settings.activePenColorHex,
    );
    await _reloadData();
  }

  Future<void> completeDaySet(int dayNumber) async {
    await _triggerFeedback();
    final prayers = PrayerType.activePrayers(includeVitir: settings.includeVitir);
    final requiredSlots = CalculationService.slotsRequiredForDay(
      dayNumber: dayNumber,
      settings: settings,
    );
    await _repo.completeDaySet(
      dayNumber: dayNumber,
      prayers: prayers,
      slotCount: requiredSlots,
      colorHex: settings.activePenColorHex,
    );
    await _reloadData();
  }

  Future<BulkDeductionResult> bulkCompleteDayRange({
    required int startDay,
    required int dayCount,
  }) async {
    await _triggerFeedback();
    final result = await _bulkDeduct.completeDayRange(
      startDay: startDay,
      dayCount: dayCount,
      settings: settings,
    );
    await _reloadData();
    return result;
  }

  Future<BulkDeductionResult> bulkCompleteSinglePrayer({
    required PrayerType prayer,
    required int count,
  }) async {
    await _triggerFeedback();
    final result = await _bulkDeduct.completeSinglePrayerBatch(
      prayer: prayer,
      count: count,
      settings: settings,
    );
    await _reloadData();
    return result;
  }

  Future<void> clearDay(int dayNumber) async {
    await _triggerFeedback();
    await _repo.clearDayMarks(dayNumber);
    await _reloadData();
  }

  Future<bool> undoLastAction({Duration? maxAge = const Duration(minutes: 10)}) async {
    await _triggerFeedback();
    final didUndo = await _repo.undoLastAction(maxAge: maxAge);
    if (didUndo) {
      await _reloadData();
    }
    return didUndo;
  }

  Future<void> saveNote(
    int dayNumber,
    String note, {
    List<String> tags = const [],
  }) async {
    await _repo.saveNote(dayNumber, note, tags: tags);
    notes = await _repo.loadAllNotes();
    notifyListeners();
  }

  Future<List<DayNote>> searchNotes({String? query, String? tag}) {
    return _repo.searchNotes(query: query, tag: tag);
  }

  Future<void> saveSimulation({
    required String label,
    required int totalDebtDays,
    required int dailyTarget,
    required int extraPrayersPerDay,
    required DateTime estimatedFinishDate,
  }) async {
    await _repo.saveSimulation(
      SavedSimulation(
        label: label.trim().isEmpty ? 'Kaza Planı' : label.trim(),
        totalDebtDays: totalDebtDays,
        dailyTarget: dailyTarget,
        extraPrayersPerDay: extraPrayersPerDay,
        estimatedFinishIso: estimatedFinishDate.toIso8601String(),
        createdAtEpochMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    savedSimulations = await _repo.loadSavedSimulations();
    notifyListeners();
  }

  Future<void> deleteSimulation(int id) async {
    await _repo.deleteSimulation(id);
    savedSimulations = await _repo.loadSavedSimulations();
    notifyListeners();
  }

  Future<bool> toggleStreakFreeze(String dateKey) async {
    final added = await _streakFreeze.toggle(
      dateKey: dateKey,
      remainingAllowance: summary?.remainingFreezesCount ?? 0,
      currentFreezes: streakFreezes,
    );
    streakFreezes = await _repo.loadStreakFreezes();
    _recomputeSummary();
    await _quickBridge.syncWidgetState(settings: settings, summary: summary!);
    notifyListeners();
    return added;
  }

  Future<void> applyTemplate(KazaTemplate template) async {
    if (settings.debtLocked && template != KazaTemplate.customLocked) {
      return;
    }
    await updateSettings(
      settings.copyWith(
        totalDebtDays: template.debtDays,
        dailyTarget: template.dailyTarget,
        phaseGoalDays: template.phaseGoalDays,
        debtLocked: template.locksDebt,
      ),
    );
  }

  Future<void> updateSettings(DebtSettings next) async {
    settings = next;
    await _repo.saveSettings(next);
    _recomputeSummary();
    lastNotificationResult = await _notifications.rescheduleAll(
      next,
      dayProfile: todayIslamicProfile,
    );
    await _syncSecureWindow();
    await _quickBridge.syncWidgetState(settings: next, summary: summary!);
    notifyListeners();
  }

  Future<void> setActivePenColor(int colorHex) async {
    await updateSettings(settings.copyWith(activePenColorHex: colorHex));
  }

  Future<void> setTheme(AppThemeChoice theme) async {
    await updateSettings(settings.copyWith(theme: theme));
  }

  Future<void> setPin(String pin) async {
    await _security.setPin(pin);
    hasPinConfigured = true;
    await updateSettings(settings.copyWith(pinLockEnabled: true));
  }

  Future<void> clearPin() async {
    await _security.clearPin();
    hasPinConfigured = false;
    await updateSettings(settings.copyWith(pinLockEnabled: false));
  }

  Future<int> remainingPinLockoutSeconds() {
    return _security.remainingLockoutSeconds();
  }

  Future<bool> unlockWithPin(String pin) async {
    final ok = await _security.verifyPin(pin);
    if (ok) {
      isLocked = false;
      isDecoyActive = false;
      await _syncSecureWindow();
      if (summary != null) {
        await _quickBridge.syncWidgetState(
          settings: settings,
          summary: summary!,
          privacyLocked: false,
        );
      }
      notifyListeners();
    }
    return ok;
  }

  Future<bool> unlockWithBiometrics() async {
    final ok = await _security.authenticateWithBiometrics();
    if (ok) {
      isLocked = false;
      isDecoyActive = false;
      await _syncSecureWindow();
      if (summary != null) {
        await _quickBridge.syncWidgetState(
          settings: settings,
          summary: summary!,
          privacyLocked: false,
        );
      }
      notifyListeners();
    }
    return ok;
  }

  VerificationSummary getVerificationSummary() {
    return BackupCryptoService.buildVerificationSummary(
      settings: settings,
      marks: marks,
      notes: notes,
    );
  }

  bool get isBackupOverdue => BackupCryptoService.isBackupOverdue(settings);

  Future<String> exportBackupJson({String? passphrase}) async {
    final plain = await _repo.exportBackupJson();
    await _repo.recordBackupCompleted();
    settings = await _repo.loadSettings();
    notifyListeners();
    if (passphrase != null && passphrase.trim().isNotEmpty) {
      return BackupCryptoService.encryptJson(
        plainJson: plain,
        passphrase: passphrase,
      );
    }
    return plain;
  }

  Future<String> exportCsvString({String? passphrase}) async {
    final csv = await _repo.exportCsvString();
    if (passphrase != null && passphrase.trim().isNotEmpty) {
      return BackupCryptoService.encryptCsv(
        csvContent: csv,
        passphrase: passphrase,
      );
    }
    return csv;
  }

  Future<void> restoreBackupJson(String jsonString, {String? passphrase}) async {
    final plain = BackupCryptoService.decryptIfEncrypted(
      rawJson: jsonString,
      passphrase: passphrase,
    );
    await _repo.restoreBackupJson(plain);
    settings = await _repo.loadSettings();
    await _reloadData();
    lastNotificationResult = await _notifications.rescheduleAll(
      settings,
      dayProfile: todayIslamicProfile,
    );
  }

  Future<MergeResult> mergeBackupJson(String jsonString, {String? passphrase}) async {
    final result = await _mergeBackup(
      rawJson: jsonString,
      passphrase: passphrase,
    );
    settings = await _repo.loadSettings();
    await _reloadData();
    return result;
  }

  int countMarkedForDay(int dayNumber) => dayCounts[dayNumber] ?? 0;

  bool isDayComplete(int dayNumber) {
    final requiredSlots = CalculationService.slotsRequiredForDay(
      dayNumber: dayNumber,
      settings: settings,
    );
    final target = requiredSlots * settings.prayersPerDay;
    return countMarkedForDay(dayNumber) >= target;
  }
}
