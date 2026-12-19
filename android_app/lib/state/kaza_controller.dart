import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../core/crypto/e2ee_crypto_service.dart';
import '../data/database_helper.dart';
import '../data/repositories/kaza_repository.dart';
import '../domain/usecases/kaza_usecases.dart';
import '../features/messaging/contacts_directory_service.dart';
import '../features/messaging/messaging_transport.dart';
import '../features/messaging/pairing_and_outbox_service.dart';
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

  final E2eeCryptoService messagingCrypto = E2eeCryptoService();
  final LocalMemoryMessagingTransport messagingTransport =
      LocalMemoryMessagingTransport();
  final ContactsDirectoryService contactsDirectory = ContactsDirectoryService();
  late final SecureMessagingSession messagingSession = SecureMessagingSession(
    crypto: messagingCrypto,
    transport: messagingTransport,
  );
  final Map<String, DeviceIdentity> _peerIdentitiesByConvId = {};
  final Map<String, SecureMessagingSession> _peerReceiverSessions = {};
  final Map<String, int> _lastVerifiedSeqByConvId = {};

  DeviceIdentity? localMessagingIdentity;
  String? activeMessagingConvId;
  String? messagingInviteCode;
  bool messagingReady = false;
  bool messagingOnline = true;
  Future<void>? _messagingInitFuture;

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

  Future<void> ensureMessagingInitialized() {
    if (messagingReady) return Future<void>.value();
    _messagingInitFuture ??= _initMessagingInternal();
    return _messagingInitFuture!;
  }

  Future<void> _initMessagingInternal() async {
    final local = await messagingCrypto.generateDeviceIdentity(
      deviceId: 'device-a-local',
      deviceName: 'Bu Cihaz',
    );
    localMessagingIdentity = local;
    messagingInviteCode = messagingSession.createInvitationCode();

    final defaultPeer = await messagingCrypto.generateDeviceIdentity(
      deviceId: 'device-aile_eslesme',
      deviceName: 'Eşleştirilmiş Cihaz',
    );
    final fp = await messagingCrypto.computeSafetyFingerprint(
      local: local.publicBundle,
      remote: defaultPeer.publicBundle,
    );

    contactsDirectory.addOrUpdateContact(
      rawUsername: 'aile_eslesme',
      displayName: 'Eşleştirilmiş Cihaz',
      deviceId: defaultPeer.deviceId,
      fingerprintHex: fp,
      trustStatus: ContactTrustStatus.verified,
    );
    final defaultConv = contactsDirectory.openOrCreateDirectConversation(
      rawUsername: 'aile_eslesme',
      displayName: 'Eşleştirilmiş Cihaz',
    );
    _peerIdentitiesByConvId[defaultConv.convId] = defaultPeer;
    _peerReceiverSessions[defaultConv.convId] = SecureMessagingSession(
      crypto: messagingCrypto,
      transport: messagingTransport,
    );
    activeMessagingConvId = defaultConv.convId;
    messagingReady = true;
    notifyListeners();
  }

  Future<DeviceIdentity> getOrCreatePeerIdentity(ConversationThread conv) async {
    await ensureMessagingInitialized();
    final existing = _peerIdentitiesByConvId[conv.convId];
    if (existing != null) return existing;

    final peer = await messagingCrypto.generateDeviceIdentity(
      deviceId: 'device-${conv.peerUsername}',
      deviceName: conv.title,
    );
    final local = localMessagingIdentity!;
    final fp = await messagingCrypto.computeSafetyFingerprint(
      local: local.publicBundle,
      remote: peer.publicBundle,
    );
    final matchingContacts = contactsDirectory.allContacts
        .where((c) => c.username == conv.peerUsername)
        .toList();
    final currentContact =
        matchingContacts.isEmpty ? null : matchingContacts.first;
    contactsDirectory.addOrUpdateContact(
      rawUsername: conv.peerUsername,
      displayName: conv.title,
      deviceId: peer.deviceId,
      fingerprintHex: fp,
      trustStatus: currentContact?.trustStatus ?? ContactTrustStatus.pending,
    );
    _peerIdentitiesByConvId[conv.convId] = peer;
    _peerReceiverSessions[conv.convId] = SecureMessagingSession(
      crypto: messagingCrypto,
      transport: messagingTransport,
    );
    return peer;
  }

  Future<String> safetyFingerprintForConv(ConversationThread? conv) async {
    if (conv == null || localMessagingIdentity == null) return '—';
    final peer = await getOrCreatePeerIdentity(conv);
    return messagingCrypto.computeSafetyFingerprint(
      local: localMessagingIdentity!.publicBundle,
      remote: peer.publicBundle,
    );
  }

  String regenerateMessagingInvite() {
    final next = messagingSession.createInvitationCode();
    messagingInviteCode = next;
    notifyListeners();
    return next;
  }

  Future<int> flushAndVerifyMessaging({String? convId}) async {
    await ensureMessagingInitialized();
    final sent = await messagingSession.flushOutbox();
    for (final msg in messagingSession.messages) {
      if (msg.status == DeliveryStatus.delivered) {
        _updateEnvelopeStatusSilent(msg.msgId, DeliveryStatus.delivered.label);
      }
    }
    int verifiedCount = 0;
    final convs = convId == null
        ? [
            ...contactsDirectory.activeConversations(includeArchived: false),
            ...contactsDirectory.activeConversations(includeArchived: true),
          ]
        : [
            ...contactsDirectory.activeConversations(includeArchived: false),
            ...contactsDirectory.activeConversations(includeArchived: true),
          ].where((c) => c.convId == convId).toList();

    for (final c in convs) {
      verifiedCount += await verifyPeerDeliveryForConv(c);
    }
    notifyListeners();
    return sent > 0 ? sent : verifiedCount;
  }

  /// Pulls encrypted envelopes from the relay using the peer's E2EE receiver session,
  /// verifies AEAD + Ed25519 signature + replay guard, and marks delivery ACKs.
  Future<int> verifyPeerDeliveryForConv(ConversationThread conv) async {
    await ensureMessagingInitialized();
    final local = localMessagingIdentity;
    if (local == null) return 0;

    final peer = await getOrCreatePeerIdentity(conv);
    final receiverSession = _peerReceiverSessions.putIfAbsent(
      conv.convId,
      () => SecureMessagingSession(
        crypto: messagingCrypto,
        transport: messagingTransport,
      ),
    );
    final afterSeq = _lastVerifiedSeqByConvId[conv.convId] ?? -1;
    final accepted = await receiverSession.pullAndDecrypt(
      pairId: conv.convId,
      localIdentity: peer,
      peerBundle: local.publicBundle,
      afterSequenceExclusive: afterSeq,
    );
    if (accepted.isNotEmpty) {
      final maxSeq = accepted
          .map((m) => m.sequenceNumber)
          .reduce((a, b) => a > b ? a : b);
      _lastVerifiedSeqByConvId[conv.convId] = maxSeq;
      for (final m in accepted) {
        final idx = messagingSession.messages
            .indexWhere((localMsg) => localMsg.msgId == m.msgId);
        if (idx >= 0) {
          messagingSession.messages[idx] = messagingSession.messages[idx]
              .copyWith(status: DeliveryStatus.delivered);
        }
        _updateEnvelopeStatusSilent(m.msgId, DeliveryStatus.delivered.label);
      }
    }
    return accepted.length;
  }

  void _updateEnvelopeStatusSilent(String msgId, String statusLabel) {
    final idx = envelopeMetadata.indexWhere((r) => r.msgId == msgId);
    if (idx < 0) return;
    final old = envelopeMetadata[idx];
    if (old.statusLabel == statusLabel) return;
    envelopeMetadata[idx] = EnvelopeMetadataRecord(
      msgId: old.msgId,
      pairId: old.pairId,
      senderDeviceId: old.senderDeviceId,
      recipientDeviceId: old.recipientDeviceId,
      sequenceNumber: old.sequenceNumber,
      statusLabel: statusLabel,
      byteSize: old.byteSize,
      timestampMs: old.timestampMs,
    );
  }

  void setMessagingOnline(bool online) {
    messagingOnline = online;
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

  void clearEnvelopeMetadata() {
    if (authAdmin.currentSession?.isAdmin != true) {
      throw const AuthAccessException(
        'Tüm zarf kayıtlarını temizlemek için yönetici yetkisi gereklidir.',
      );
    }
    envelopeMetadata.clear();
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
