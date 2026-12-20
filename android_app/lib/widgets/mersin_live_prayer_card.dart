import 'dart:async';
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import '../features/prayer/mersin_daily_prayer_refresh_service.dart';
import '../features/prayer/solar_calculation_service.dart';
import '../services/mersin_prayer_times_service.dart';
import '../services/notification_service.dart';

class MersinLivePrayerCard extends StatefulWidget {
  const MersinLivePrayerCard({
    super.key,
    required this.hideIdentity,
    this.showKerahatBadge = true,
  });

  final bool hideIdentity;
  final bool showKerahatBadge;

  @override
  State<MersinLivePrayerCard> createState() => _MersinLivePrayerCardState();
}

class _MersinLivePrayerCardState extends State<MersinLivePrayerCard> {
  final MersinDailyPrayerRefreshService _refreshService =
      MersinDailyPrayerRefreshService.instance;
  final NotificationService _notifications = NotificationService.instance;

  Timer? _ticker;
  MersinDayTimings? _timings;
  Set<MersinPrayerSlot> _enabledAlarms = <MersinPrayerSlot>{};
  DateTime _nowUtc = DateTime.now().toUtc();
  bool _loading = true;
  bool _refreshing = false;
  bool _isFromCache = false;
  bool _hasDeviationWarning = false;
  bool _hasClockSkewWarning = false;
  bool _expanded = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initData();
    _refreshService.startDailyScheduler(
      hideIdentity: widget.hideIdentity,
      onRefreshed: (snap) {
        if (!mounted) return;
        _applySnapshot(snap);
      },
    );
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final currentUtc = DateTime.now().toUtc();
      final todayMersinKey = SolarCalculationService.mersinDateKey(currentUtc);
      setState(() => _nowUtc = currentUtc);

      if (_timings != null && _timings!.dateKey != todayMersinKey && !_refreshing) {
        _refresh(forceRefresh: true);
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _applySnapshot(MersinRefreshSnapshot snap) {
    setState(() {
      if (snap.timings != null) _timings = snap.timings;
      _isFromCache = snap.isFromCache;
      _hasDeviationWarning = snap.hasDeviationWarning;
      _hasClockSkewWarning = snap.hasClockSkewWarning;
      _error = snap.errorMessage;
      _loading = false;
    });
  }

  Future<void> _initData() async {
    final alarms = await _refreshService.loadEnabledAlarms();
    final snap = await _refreshService.checkAndRefreshIfNeeded(
      hideIdentity: widget.hideIdentity,
      overrideNow: _nowUtc,
    );
    if (!mounted) return;
    setState(() => _enabledAlarms = alarms);
    _applySnapshot(snap);
  }

  Future<void> _refresh({bool forceRefresh = true}) async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    final snap = await _refreshService.checkAndRefreshIfNeeded(
      force: forceRefresh,
      rescheduleAlarms: true,
      hideIdentity: widget.hideIdentity,
      overrideNow: DateTime.now().toUtc(),
    );
    if (!mounted) return;
    _applySnapshot(snap);
    setState(() => _refreshing = false);
  }

  Future<void> _toggleAlarm(MersinPrayerSlot slot) async {
    final timings = _timings;
    final prayerTime = timings?[slot];
    if (prayerTime == null) return;

    final nextEnabled = !_enabledAlarms.contains(slot);
    if (nextEnabled) {
      final scheduled = await _notifications.schedulePrayerTimeAlarm(
        slotId: slot.slotId,
        label: slot.label,
        hour: prayerTime.hour,
        minute: prayerTime.minute,
        hideIdentity: widget.hideIdentity,
      );
      if (!scheduled) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Alarm kurulamadı. Android bildirim iznini kontrol edin.',
            ),
          ),
        );
        return;
      }
    } else {
      await _notifications.cancelPrayerTimeAlarm(slot.slotId);
    }

    final updated = await _refreshService.setAlarmEnabled(slot, nextEnabled);
    if (!mounted) return;
    setState(() => _enabledAlarms = updated);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(
          nextEnabled
              ? 'Mersin ${slot.label} alarmı kuruldu (${prayerTime.formatted}).'
              : 'Mersin ${slot.label} alarmı kapatıldı.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;
    final timings = _timings;
    final mersinWall = SolarCalculationService.toMersinWallClock(_nowUtc);
    final nextPrayer = timings != null
        ? MersinPrayerTimesService.computeNextPrayer(timings, _nowUtc)
        : null;
    final kerahat = (timings != null && widget.showKerahatBadge)
        ? SolarCalculationService.evaluateKerahat(timings: timings, anyNow: _nowUtc)
        : null;
    final clockText =
        '${mersinWall.hour.toString().padLeft(2, '0')}:'
        '${mersinWall.minute.toString().padLeft(2, '0')}:'
        '${mersinWall.second.toString().padLeft(2, '0')}';

    final badgeColor = _hasDeviationWarning
        ? const Color(0xFFB91C1C)
        : (_isFromCache ? const Color(0xFFD97706) : const Color(0xFF15803D));
    final badgeText = _hasDeviationWarning
        ? 'Sapma Uyarısı'
        : (_isFromCache ? 'Önbellek · $clockText' : 'TR · $clockText');

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.mosque_outlined, size: 18, color: primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Mersin Canlı Vakitler',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        timings != null
                            ? '${timings.gregorianDisplay}'
                                '${timings.hijriDisplay.isNotEmpty ? ' · ${timings.hijriDisplay}' : ''}'
                            : 'Europe/Istanbul (UTC+3)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: isDark ? 0.25 : 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: badgeColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Vakitleri yenile',
                  onPressed: _refreshing ? null : () => _refresh(forceRefresh: true),
                  icon: _refreshing
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 18),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: _expanded ? 'Daralt' : 'Genişlet',
                  onPressed: () => setState(() => _expanded = !_expanded),
                  icon: Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 19,
                  ),
                ),
              ],
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (timings == null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _error ?? 'Vakitler yüklenemedi.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _refresh(forceRefresh: true),
                      child: const Text('Tekrar Dene'),
                    ),
                  ],
                ),
              )
            else ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: isDark ? 0.18 : 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: primary.withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            nextPrayer!.isTomorrow
                                ? 'Sıradaki (Yarın): ${nextPrayer.label}'
                                : 'Sıradaki Vakit: ${nextPrayer.label}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: primary,
                            ),
                          ),
                          Text(
                            'Saat ${nextPrayer.formattedTime} · Mersin (UTC+3)',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      MersinPrayerTimesService.formatCountdown(
                        nextPrayer.remaining,
                      ),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (kerahat != null && kerahat.isActive)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded,
                          size: 15, color: Color(0xFFD97706)),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '${kerahat.label}: ${kerahat.description}',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_hasClockSkewWarning)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'Cihaz saati ağ saatinden sapmış görünüyor; otomatik tarih/saat ayarını kontrol edin.',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: Color(0xFFB91C1C),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              if (_error != null && (_isFromCache || _hasDeviationWarning))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: _hasDeviationWarning
                          ? const Color(0xFFB91C1C)
                          : const Color(0xFFD97706),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (_expanded) ...[
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (ctx, constraints) {
                    final itemWidth = (constraints.maxWidth - 12) / 3;
                    return Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final slot in MersinPrayerSlot.values)
                          _PrayerTimeTile(
                            width: itemWidth,
                            label: slot.label,
                            timeText: timings[slot]?.formatted ?? '--:--',
                            isNext: nextPrayer.slot == slot,
                            alarmEnabled: _enabledAlarms.contains(slot),
                            onToggleAlarm: () => _toggleAlarm(slot),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _PrayerTimeTile extends StatelessWidget {
  const _PrayerTimeTile({
    required this.width,
    required this.label,
    required this.timeText,
    required this.isNext,
    required this.alarmEnabled,
    required this.onToggleAlarm,
  });

  final double width;
  final String label;
  final String timeText;
  final bool isNext;
  final bool alarmEnabled;
  final VoidCallback onToggleAlarm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: isNext
            ? primary.withValues(alpha: isDark ? 0.24 : 0.12)
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isNext ? primary : theme.dividerColor.withValues(alpha: 0.5),
          width: isNext ? 1.4 : 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: isNext ? primary : null,
                  ),
                ),
              ),
              Semantics(
                label: alarmEnabled ? '$label alarmını kapat' : '$label alarmı kur',
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onToggleAlarm,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      alarmEnabled
                          ? Icons.notifications_active
                          : Icons.notifications_none_outlined,
                      size: 16,
                      color: alarmEnabled
                          ? primary
                          : theme.colorScheme.onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            timeText,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w900,
              color: isNext ? primary : null,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
