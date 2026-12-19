import 'package:flutter/foundation.dart';

enum PrayerType {
  sabah('sabah', 'Sabah'),
  ogle('ogle', 'Öğle'),
  ikindi('ikindi', 'İkindi'),
  aksam('aksam', 'Akşam'),
  yatsi('yatsi', 'Yatsı'),
  vitir('vitir', 'Vitir');

  const PrayerType(this.id, this.label);
  final String id;
  final String label;

  static PrayerType fromId(String id) {
    return PrayerType.values.firstWhere(
      (p) => p.id == id,
      orElse: () => PrayerType.sabah,
    );
  }

  static List<PrayerType> activePrayers({required bool includeVitir}) {
    if (includeVitir) return PrayerType.values;
    return const [sabah, ogle, ikindi, aksam, yatsi];
  }
}

enum AppThemeChoice {
  rose('rose', 'Gül Kurusu'),
  midnight('midnight', 'Zarif Gece'),
  emerald('emerald', 'Zümrüt'),
  paper('paper', 'Kağıt A4'),
  light('light', 'Açık'),
  dark('dark', 'Koyu');

  const AppThemeChoice(this.id, this.label);
  final String id;
  final String label;

  bool get isDark => this == AppThemeChoice.dark || this == AppThemeChoice.midnight;

  static AppThemeChoice fromId(String id) {
    return AppThemeChoice.values.firstWhere(
      (t) => t.id == id,
      orElse: () => AppThemeChoice.rose,
    );
  }
}

enum ReminderMode {
  off('off', 'Kapalı'),
  daily('daily', 'Günde 1 Kez'),
  perPrayer('per_prayer', 'Vakit Bazlı');

  const ReminderMode(this.id, this.label);
  final String id;
  final String label;

  static ReminderMode fromId(String id) {
    return ReminderMode.values.firstWhere(
      (r) => r.id == id,
      orElse: () => ReminderMode.off,
    );
  }
}

enum KazaTemplate {
  classic1883(
    'classic_1883',
    'Klasik 1883 Gün',
    '3\'lü setle 627 tam gün + 2 günlük kalan borç (628 satır)',
    1883,
    3,
    200,
    false,
  ),
  intensive2000(
    'intensive_2000',
    '2000 Günlük Yoğun Plan',
    '3\'lü setle 666 tam gün + 2 günlük kalan borç (667 satır)',
    2000,
    3,
    200,
    false,
  ),
  phased200(
    'phased_200',
    '200 Günlük Fazlı Plan',
    'Küçük ve motive edici 200 günlük ilk etap',
    200,
    3,
    200,
    false,
  ),
  phased300(
    'phased_300',
    '300 Günlük Fazlı Plan',
    'Orta vadeli 300 günlük kararlı takip planı',
    300,
    3,
    300,
    false,
  ),
  customLocked(
    'custom_locked',
    'Özel Borç & Kilit',
    'Kendi borç gününü belirle ve yanlışlıkla değişmesin diye kilitle',
    2000,
    3,
    200,
    true,
  );

  const KazaTemplate(
    this.id,
    this.label,
    this.description,
    this.debtDays,
    this.dailyTarget,
    this.phaseGoalDays,
    this.locksDebt,
  );

  final String id;
  final String label;
  final String description;
  final int debtDays;
  final int dailyTarget;
  final int phaseGoalDays;
  final bool locksDebt;
}

@immutable
class DebtSettings {
  const DebtSettings({
    this.totalDebtDays = 2000,
    this.dailyTarget = 3,
    this.phaseGoalDays = 200,
    this.includeVitir = false,
    this.theme = AppThemeChoice.rose,
    this.largeTextMode = false,
    this.reminderMode = ReminderMode.off,
    this.dailyReminderHour = 21,
    this.dailyReminderMinute = 0,
    this.biometricEnabled = false,
    this.pinLockEnabled = false,
    this.activePenColorHex = 0xFF881337,
    this.startDateIso = '2026-01-01',
    this.ownerName = 'Nazdar',
    this.senderName = '',
    this.dedicationMessage =
        'Nazdar için hazırlandı. Her adımında yanında olmak dileğiyle, Allah kabul etsin.',
    this.showDailyQuote = true,
    this.compactThreeColMobile = false,
    this.customAppTitle = 'Nazdar · Kaza Takip',
    this.customAccentHex,
    this.showGiftBanner = true,
    this.lockDedication = false,
    this.hideIdentityInPrivacy = true,
    this.decoyModeEnabled = false,
    this.hapticEnabled = true,
    this.soundEnabled = false,
    this.wideBoxesMode = false,
    this.oneHandedMode = false,
    this.backupReminderDays = 7,
    this.lastBackupEpochMs = 0,
    this.weeklyGoalMinPrayers = 75,
    this.streakFreezeAllowance = 2,
    this.debtLocked = false,
    this.autoLockTimeoutSeconds = 30,
    this.secureScreenEnabled = true,
  });

  final int totalDebtDays;
  final int dailyTarget;
  final int phaseGoalDays;
  final bool includeVitir;
  final AppThemeChoice theme;
  final bool largeTextMode;
  final ReminderMode reminderMode;
  final int dailyReminderHour;
  final int dailyReminderMinute;
  final bool biometricEnabled;
  final bool pinLockEnabled;
  final int activePenColorHex;
  final String startDateIso;
  final String ownerName;
  final String senderName;
  final String dedicationMessage;
  final bool showDailyQuote;
  final bool compactThreeColMobile;
  final String customAppTitle;
  final int? customAccentHex;
  final bool showGiftBanner;
  final bool lockDedication;
  final bool hideIdentityInPrivacy;
  final bool decoyModeEnabled;
  final bool hapticEnabled;
  final bool soundEnabled;
  final bool wideBoxesMode;
  final bool oneHandedMode;
  final int backupReminderDays;
  final int lastBackupEpochMs;
  final int weeklyGoalMinPrayers;
  final int streakFreezeAllowance;
  final bool debtLocked;
  final int autoLockTimeoutSeconds;
  final bool secureScreenEnabled;

  int get prayersPerDay => includeVitir ? 6 : 5;

  DebtSettings copyWith({
    int? totalDebtDays,
    int? dailyTarget,
    int? phaseGoalDays,
    bool? includeVitir,
    AppThemeChoice? theme,
    bool? largeTextMode,
    ReminderMode? reminderMode,
    int? dailyReminderHour,
    int? dailyReminderMinute,
    bool? biometricEnabled,
    bool? pinLockEnabled,
    int? activePenColorHex,
    String? startDateIso,
    String? ownerName,
    String? senderName,
    String? dedicationMessage,
    bool? showDailyQuote,
    bool? compactThreeColMobile,
    String? customAppTitle,
    int? customAccentHex,
    bool clearCustomAccent = false,
    bool? showGiftBanner,
    bool? lockDedication,
    bool? hideIdentityInPrivacy,
    bool? decoyModeEnabled,
    bool? hapticEnabled,
    bool? soundEnabled,
    bool? wideBoxesMode,
    bool? oneHandedMode,
    int? backupReminderDays,
    int? lastBackupEpochMs,
    int? weeklyGoalMinPrayers,
    int? streakFreezeAllowance,
    bool? debtLocked,
    int? autoLockTimeoutSeconds,
    bool? secureScreenEnabled,
  }) {
    return DebtSettings(
      totalDebtDays: totalDebtDays ?? this.totalDebtDays,
      dailyTarget: dailyTarget ?? this.dailyTarget,
      phaseGoalDays: phaseGoalDays ?? this.phaseGoalDays,
      includeVitir: includeVitir ?? this.includeVitir,
      theme: theme ?? this.theme,
      largeTextMode: largeTextMode ?? this.largeTextMode,
      reminderMode: reminderMode ?? this.reminderMode,
      dailyReminderHour: dailyReminderHour ?? this.dailyReminderHour,
      dailyReminderMinute: dailyReminderMinute ?? this.dailyReminderMinute,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      pinLockEnabled: pinLockEnabled ?? this.pinLockEnabled,
      activePenColorHex: activePenColorHex ?? this.activePenColorHex,
      startDateIso: startDateIso ?? this.startDateIso,
      ownerName: ownerName ?? this.ownerName,
      senderName: senderName ?? this.senderName,
      dedicationMessage: dedicationMessage ?? this.dedicationMessage,
      showDailyQuote: showDailyQuote ?? this.showDailyQuote,
      compactThreeColMobile: compactThreeColMobile ?? this.compactThreeColMobile,
      customAppTitle: customAppTitle ?? this.customAppTitle,
      customAccentHex: clearCustomAccent ? null : (customAccentHex ?? this.customAccentHex),
      showGiftBanner: showGiftBanner ?? this.showGiftBanner,
      lockDedication: lockDedication ?? this.lockDedication,
      hideIdentityInPrivacy: hideIdentityInPrivacy ?? this.hideIdentityInPrivacy,
      decoyModeEnabled: decoyModeEnabled ?? this.decoyModeEnabled,
      hapticEnabled: hapticEnabled ?? this.hapticEnabled,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      wideBoxesMode: wideBoxesMode ?? this.wideBoxesMode,
      oneHandedMode: oneHandedMode ?? this.oneHandedMode,
      backupReminderDays: backupReminderDays ?? this.backupReminderDays,
      lastBackupEpochMs: lastBackupEpochMs ?? this.lastBackupEpochMs,
      weeklyGoalMinPrayers: weeklyGoalMinPrayers ?? this.weeklyGoalMinPrayers,
      streakFreezeAllowance: streakFreezeAllowance ?? this.streakFreezeAllowance,
      debtLocked: debtLocked ?? this.debtLocked,
      autoLockTimeoutSeconds: autoLockTimeoutSeconds ?? this.autoLockTimeoutSeconds,
      secureScreenEnabled: secureScreenEnabled ?? this.secureScreenEnabled,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': 1,
      'total_debt_days': totalDebtDays,
      'daily_target': dailyTarget,
      'phase_goal_days': phaseGoalDays,
      'include_vitir': includeVitir ? 1 : 0,
      'theme': theme.id,
      'large_text_mode': largeTextMode ? 1 : 0,
      'reminder_mode': reminderMode.id,
      'daily_reminder_hour': dailyReminderHour,
      'daily_reminder_minute': dailyReminderMinute,
      'biometric_enabled': biometricEnabled ? 1 : 0,
      'pin_lock_enabled': pinLockEnabled ? 1 : 0,
      'active_pen_color': activePenColorHex,
      'start_date_iso': startDateIso,
      'owner_name': ownerName,
      'sender_name': senderName,
      'dedication_message': dedicationMessage,
      'show_daily_quote': showDailyQuote ? 1 : 0,
      'compact_three_col_mobile': compactThreeColMobile ? 1 : 0,
      'custom_app_title': customAppTitle,
      'custom_accent_hex': customAccentHex,
      'show_gift_banner': showGiftBanner ? 1 : 0,
      'lock_dedication': lockDedication ? 1 : 0,
      'hide_identity_in_privacy': hideIdentityInPrivacy ? 1 : 0,
      'decoy_mode_enabled': decoyModeEnabled ? 1 : 0,
      'haptic_enabled': hapticEnabled ? 1 : 0,
      'sound_enabled': soundEnabled ? 1 : 0,
      'wide_boxes_mode': wideBoxesMode ? 1 : 0,
      'one_handed_mode': oneHandedMode ? 1 : 0,
      'backup_reminder_days': backupReminderDays,
      'last_backup_epoch_ms': lastBackupEpochMs,
      'weekly_goal_min_prayers': weeklyGoalMinPrayers,
      'streak_freeze_allowance': streakFreezeAllowance,
      'debt_locked': debtLocked ? 1 : 0,
      'auto_lock_timeout_seconds': autoLockTimeoutSeconds,
      'secure_screen_enabled': secureScreenEnabled ? 1 : 0,
    };
  }

  factory DebtSettings.fromMap(Map<String, dynamic> map) {
    final total = ((map['total_debt_days'] as num?)?.toInt() ?? 2000).clamp(1, 99999);
    final rawOwner = (map['owner_name'] as String?) ?? '';
    return DebtSettings(
      totalDebtDays: total,
      dailyTarget: ((map['daily_target'] as num?)?.toInt() ?? 3).clamp(1, 20),
      phaseGoalDays: ((map['phase_goal_days'] as num?)?.toInt() ?? 200).clamp(1, 99999),
      includeVitir: (map['include_vitir'] as int?) == 1,
      theme: AppThemeChoice.fromId((map['theme'] as String?) ?? 'rose'),
      largeTextMode: (map['large_text_mode'] as int?) == 1,
      reminderMode: ReminderMode.fromId((map['reminder_mode'] as String?) ?? 'off'),
      dailyReminderHour: ((map['daily_reminder_hour'] as num?)?.toInt() ?? 21).clamp(0, 23),
      dailyReminderMinute: ((map['daily_reminder_minute'] as num?)?.toInt() ?? 0).clamp(0, 59),
      biometricEnabled: (map['biometric_enabled'] as int?) == 1,
      pinLockEnabled: (map['pin_lock_enabled'] as int?) == 1,
      activePenColorHex: (map['active_pen_color'] as num?)?.toInt() ?? 0xFF881337,
      startDateIso: (map['start_date_iso'] as String?) ?? '2026-01-01',
      ownerName: rawOwner.isEmpty ? 'Nazdar' : rawOwner,
      senderName: (map['sender_name'] as String?) ?? '',
      dedicationMessage: (map['dedication_message'] as String?) ??
          'Nazdar için hazırlandı. Her adımında yanında olmak dileğiyle, Allah kabul etsin.',
      showDailyQuote: (map['show_daily_quote'] as int?) != 0,
      compactThreeColMobile: (map['compact_three_col_mobile'] as int?) == 1,
      customAppTitle: ((map['custom_app_title'] as String?) ?? '').isEmpty
          ? 'Nazdar · Kaza Takip'
          : (map['custom_app_title'] as String),
      customAccentHex: (map['custom_accent_hex'] as num?)?.toInt(),
      showGiftBanner: (map['show_gift_banner'] as int?) != 0,
      lockDedication: (map['lock_dedication'] as int?) == 1,
      hideIdentityInPrivacy: (map['hide_identity_in_privacy'] as int?) != 0,
      decoyModeEnabled: (map['decoy_mode_enabled'] as int?) == 1,
      hapticEnabled: (map['haptic_enabled'] as int?) != 0,
      soundEnabled: (map['sound_enabled'] as int?) == 1,
      wideBoxesMode: (map['wide_boxes_mode'] as int?) == 1,
      oneHandedMode: (map['one_handed_mode'] as int?) == 1,
      backupReminderDays: ((map['backup_reminder_days'] as num?)?.toInt() ?? 7).clamp(0, 90),
      lastBackupEpochMs: (map['last_backup_epoch_ms'] as num?)?.toInt() ?? 0,
      weeklyGoalMinPrayers: ((map['weekly_goal_min_prayers'] as num?)?.toInt() ?? 75).clamp(5, 700),
      streakFreezeAllowance: ((map['streak_freeze_allowance'] as num?)?.toInt() ?? 2).clamp(0, 12),
      debtLocked: (map['debt_locked'] as int?) == 1,
      autoLockTimeoutSeconds:
          ((map['auto_lock_timeout_seconds'] as num?)?.toInt() ?? 30).clamp(0, 600),
      secureScreenEnabled: (map['secure_screen_enabled'] as int?) != 0,
    );
  }
}

@immutable
class PrayerMark {
  const PrayerMark({
    required this.dayNumber,
    required this.prayer,
    required this.slotIndex,
    required this.colorHex,
    required this.markedAtEpochMs,
  });

  final int dayNumber;
  final PrayerType prayer;
  final int slotIndex;
  final int colorHex;
  final int markedAtEpochMs;

  static String composeKey(int dayNumber, PrayerType prayer, int slotIndex) {
    return '$dayNumber:${prayer.id}:$slotIndex';
  }

  String get key => composeKey(dayNumber, prayer, slotIndex);

  Map<String, dynamic> toMap() {
    return {
      'day_number': dayNumber,
      'prayer_id': prayer.id,
      'slot_index': slotIndex,
      'color_hex': colorHex,
      'marked_at': markedAtEpochMs,
    };
  }

  factory PrayerMark.fromMap(Map<String, dynamic> map) {
    return PrayerMark(
      dayNumber: (map['day_number'] as num).toInt(),
      prayer: PrayerType.fromId(map['prayer_id'] as String),
      slotIndex: (map['slot_index'] as num).toInt(),
      colorHex: (map['color_hex'] as num).toInt(),
      markedAtEpochMs: (map['marked_at'] as num).toInt(),
    );
  }
}

@immutable
class DayNote {
  const DayNote({
    required this.dayNumber,
    required this.note,
    required this.updatedAtEpochMs,
    this.tags = const [],
  });

  final int dayNumber;
  final String note;
  final int updatedAtEpochMs;
  final List<String> tags;

  String get tagsCsv => tags.map((t) => t.trim()).where((t) => t.isNotEmpty).join(',');

  Map<String, dynamic> toMap() {
    return {
      'day_number': dayNumber,
      'note': note,
      'updated_at': updatedAtEpochMs,
      'tags': tagsCsv,
    };
  }

  factory DayNote.fromMap(Map<String, dynamic> map) {
    final rawTags = (map['tags'] as String?) ?? '';
    final parsedTags = rawTags
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    return DayNote(
      dayNumber: (map['day_number'] as num).toInt(),
      note: map['note'] as String,
      updatedAtEpochMs: (map['updated_at'] as num).toInt(),
      tags: parsedTags,
    );
  }
}

@immutable
class HistoryEntry {
  const HistoryEntry({
    this.id,
    required this.actionType,
    required this.summary,
    required this.payloadJson,
    required this.createdAtEpochMs,
  });

  final int? id;
  final String actionType;
  final String summary;
  final String payloadJson;
  final int createdAtEpochMs;

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'action_type': actionType,
      'summary': summary,
      'payload_json': payloadJson,
      'created_at': createdAtEpochMs,
    };
  }

  factory HistoryEntry.fromMap(Map<String, dynamic> map) {
    return HistoryEntry(
      id: (map['id'] as num?)?.toInt(),
      actionType: map['action_type'] as String,
      summary: map['summary'] as String,
      payloadJson: map['payload_json'] as String,
      createdAtEpochMs: (map['created_at'] as num).toInt(),
    );
  }
}

@immutable
class MilestoneProgress {
  const MilestoneProgress({
    required this.targetDays,
    required this.label,
    required this.completedDays,
  });

  final int targetDays;
  final String label;
  final int completedDays;

  double get ratio => targetDays <= 0 ? 0 : (completedDays / targetDays).clamp(0, 1);
  bool get reached => completedDays >= targetDays;
  int get remainingDays => (targetDays - completedDays).clamp(0, targetDays);
}

@immutable
class PrayerBreakdown {
  const PrayerBreakdown({
    required this.prayer,
    required this.completed,
    required this.total,
  });

  final PrayerType prayer;
  final int completed;
  final int total;

  double get ratio => total <= 0 ? 0 : (completed / total).clamp(0, 1);
}

@immutable
class DailyActivityPoint {
  const DailyActivityPoint({
    required this.date,
    required this.shortLabel,
    required this.count,
  });

  final DateTime date;
  final String shortLabel;
  final int count;
}

@immutable
class HeatmapCell {
  const HeatmapCell({
    required this.date,
    required this.dateKey,
    required this.count,
    required this.isFrozen,
    required this.isFriday,
    this.specialLabel,
    this.specialKind,
  });

  final DateTime date;
  final String dateKey;
  final int count;
  final bool isFrozen;
  final bool isFriday;
  final String? specialLabel;
  final String? specialKind;
}

enum WeeklyPaceStatus { ahead, onTrack, behind }

@immutable
class CalculatorInput {
  const CalculatorInput({
    required this.currentAge,
    required this.pubertyAge,
    this.startDelayYears = 0,
    this.regularYears = 0,
    this.travelDays = 0,
    this.customDeductionDays = 0,
    this.dailyTargetSlots = 3,
    this.includeVitir = false,
  });

  final int currentAge;
  final int pubertyAge;
  final double startDelayYears;
  final double regularYears;
  final int travelDays;
  final int customDeductionDays;
  final int dailyTargetSlots;
  final bool includeVitir;
}

@immutable
class ExtraDailySimulation {
  const ExtraDailySimulation({
    required this.extraPrayersPerDay,
    required this.daysNeeded,
    required this.daysSaved,
    required this.estimatedDate,
  });

  final int extraPrayersPerDay;
  final int daysNeeded;
  final int daysSaved;
  final DateTime estimatedDate;
}

@immutable
class CalculatorResult {
  const CalculatorResult({
    required this.grossDays,
    required this.deductedDays,
    required this.netDebtDays,
    required this.totalPrayers,
    required this.trackingDays,
    required this.baseFinishDate,
    required this.simulations,
  });

  final int grossDays;
  final int deductedDays;
  final int netDebtDays;
  final int totalPrayers;
  final int trackingDays;
  final DateTime baseFinishDate;
  final List<ExtraDailySimulation> simulations;
}

@immutable
class MergeResult {
  const MergeResult({
    required this.addedMarks,
    required this.updatedMarks,
    required this.keptLocalMarks,
    required this.mergedNotes,
    required this.mergedFreezes,
  });

  final int addedMarks;
  final int updatedMarks;
  final int keptLocalMarks;
  final int mergedNotes;
  final int mergedFreezes;

  int get totalChanges => addedMarks + updatedMarks + mergedNotes + mergedFreezes;
}

@immutable
class VerificationSummary {
  const VerificationSummary({
    required this.fingerprint,
    required this.shortCode,
    required this.totalMarks,
    required this.totalNotes,
    required this.generatedAtIso,
  });

  final String fingerprint;
  final String shortCode;
  final int totalMarks;
  final int totalNotes;
  final String generatedAtIso;
}

@immutable
class SavedSimulation {
  const SavedSimulation({
    this.id,
    required this.label,
    required this.totalDebtDays,
    required this.dailyTarget,
    required this.extraPrayersPerDay,
    required this.estimatedFinishIso,
    required this.createdAtEpochMs,
  });

  final int? id;
  final String label;
  final int totalDebtDays;
  final int dailyTarget;
  final int extraPrayersPerDay;
  final String estimatedFinishIso;
  final int createdAtEpochMs;

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'label': label,
      'total_debt_days': totalDebtDays,
      'daily_target': dailyTarget,
      'extra_prayers_per_day': extraPrayersPerDay,
      'estimated_finish_iso': estimatedFinishIso,
      'created_at': createdAtEpochMs,
    };
  }

  factory SavedSimulation.fromMap(Map<String, dynamic> map) {
    return SavedSimulation(
      id: (map['id'] as num?)?.toInt(),
      label: (map['label'] as String?) ?? 'Plan',
      totalDebtDays: (map['total_debt_days'] as num).toInt(),
      dailyTarget: (map['daily_target'] as num).toInt(),
      extraPrayersPerDay: (map['extra_prayers_per_day'] as num?)?.toInt() ?? 0,
      estimatedFinishIso: (map['estimated_finish_iso'] as String?) ?? '',
      createdAtEpochMs: (map['created_at'] as num).toInt(),
    );
  }
}

@immutable
class BulkDeductionResult {
  const BulkDeductionResult({
    required this.addedMarksCount,
    required this.skippedExistingCount,
    required this.clampedOverDebtCount,
    required this.summaryMessage,
  });

  final int addedMarksCount;
  final int skippedExistingCount;
  final int clampedOverDebtCount;
  final String summaryMessage;
}

enum NotificationScheduleStatus { scheduled, permissionDenied, disabled, failed }

@immutable
class NotificationScheduleResult {
  const NotificationScheduleResult({
    required this.status,
    required this.scheduledCount,
    this.message,
  });

  final NotificationScheduleStatus status;
  final int scheduledCount;
  final String? message;
}

@immutable
class IslamicDayProfile {
  const IslamicDayProfile({
    required this.kind,
    required this.label,
    required this.recommendedExtraSlots,
    required this.reminderMessage,
  });

  final String kind;
  final String label;
  final int recommendedExtraSlots;
  final String reminderMessage;
}

@immutable
class DebtSummary {
  const DebtSummary({
    required this.totalDebtDays,
    required this.dailyTarget,
    required this.fullTrackingDays,
    required this.remainderDebtDays,
    required this.totalTrackingDays,
    required this.prayersPerDay,
    required this.totalPrayerDebt,
    required this.completedPrayerCount,
    required this.remainingPrayerCount,
    required this.completedTrackingDays,
    required this.remainingTrackingDays,
    required this.completionPercent,
    required this.currentStreakDays,
    required this.bestStreakDays,
    required this.usedFreezesCount,
    required this.remainingFreezesCount,
    required this.dailyVelocity,
    required this.weeklyVelocity,
    required this.weeklyPaceStatus,
    required this.estimatedFinishDate,
    required this.milestones,
    required this.prayerBreakdown,
    required this.last7Days,
    required this.heatmapCells,
    required this.todayPrayersCount,
    required this.nextIncompleteDay,
  });

  final int totalDebtDays;
  final int dailyTarget;
  final int fullTrackingDays;
  final int remainderDebtDays;
  final int totalTrackingDays;
  final int prayersPerDay;
  final int totalPrayerDebt;
  final int completedPrayerCount;
  final int remainingPrayerCount;
  final int completedTrackingDays;
  final int remainingTrackingDays;
  final double completionPercent;
  final int currentStreakDays;
  final int bestStreakDays;
  final int usedFreezesCount;
  final int remainingFreezesCount;
  final double dailyVelocity;
  final double weeklyVelocity;
  final WeeklyPaceStatus weeklyPaceStatus;
  final DateTime? estimatedFinishDate;
  final List<MilestoneProgress> milestones;
  final List<PrayerBreakdown> prayerBreakdown;
  final List<DailyActivityPoint> last7Days;
  final List<HeatmapCell> heatmapCells;
  final int todayPrayersCount;
  final int nextIncompleteDay;
}
