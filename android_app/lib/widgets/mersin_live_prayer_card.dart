import 'package:flutter/material.dart';
import '../features/prayer/mersin_daily_prayer_refresh_service.dart';
import '../features/prayer/mersin_live_clock_controller.dart';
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
  late final MersinLiveClockController _clock;

  Set<MersinPrayerSlot> _enabledAlarms = <MersinPrayerSlot>{};
  bool _expanded = true;

  @override
  void initState() {
    super.initState();
    _clock = MersinLiveClockController(refreshService: _refreshService);
    _clock.addListener(_onClockTick);
    _initData();
  }

  void _onClockTick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _clock.removeListener(_onClockTick);
    _clock.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    final alarms = await _refreshService.loadEnabledAlarms();
    if (mounted) setState(() => _enabledAlarms = alarms);
    await _clock.start(hideIdentity: widget.hideIdentity);
  }

  Future<void> _refresh({bool forceRefresh = true}) => _clock.refresh(
        force: forceRefresh,
        rescheduleAlarms: true,
        hideIdentity: widget.hideIdentity,
      );

  Future<void> _openDistrictPicker() async {
    final chosen = await showModalBottomSheet<MersinDistrict>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                'Mersin İlçesi Seç (Diyanet GMT+03:00)',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
            for (final d in MersinDistrict.values)
              ListTile(
                dense: true,
                leading: Icon(
                  d == _clock.district
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(d.displayName, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                  '${d.latitude.toStringAsFixed(4)}° K, ${d.longitude.toStringAsFixed(4)}° D',
                  style: const TextStyle(fontSize: 11),
                ),
                onTap: () => Navigator.of(ctx).pop(d),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) {
      await _clock.selectDistrict(chosen, hideIdentity: widget.hideIdentity);
    }
  }

  void _open30DaySheet() {
    final days = _clock.build30DayDistrictSchedule();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.68,
        maxChildSize: 0.92,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Mersin (${_clock.district.displayName}) · 30 Günlük Çevrimdışı Takvim',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
            Expanded(
              child: ListView.separated(
                controller: scrollCtrl,
                itemCount: days.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, idx) {
                  final row = days[idx];
                  final t = row.times;
                  return ListTile(
                    dense: true,
                    title: Text(row.dateKey, style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      'İms ${t[MersinPrayerSlot.fajr]!.formatted} · '
                      'Gün ${t[MersinPrayerSlot.sunrise]!.formatted} · '
                      'Öğl ${t[MersinPrayerSlot.dhuhr]!.formatted} · '
                      'İkn ${t[MersinPrayerSlot.asr]!.formatted} · '
                      'Akş ${t[MersinPrayerSlot.maghrib]!.formatted} · '
                      'Yat ${t[MersinPrayerSlot.isha]!.formatted}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleAlarm(MersinPrayerSlot slot) async {
    final timings = _clock.timings;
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
    final timings = _clock.timings;
    final nextPrayer = _clock.nextPrayer;
    final kerahat = widget.showKerahatBadge ? _clock.kerahatStatus : null;
    final clockText = _clock.formattedClock;
    final loading = _clock.loading;
    final refreshing = _clock.refreshing;
    final isFromCache = _clock.isFromCache;
    final hasDeviationWarning = _clock.hasDeviationWarning;
    final hasClockSkewWarning = _clock.hasClockSkewWarning;
    final error = _clock.errorMessage;

    final badgeColor = hasDeviationWarning
        ? const Color(0xFFB91C1C)
        : (isFromCache ? const Color(0xFFD97706) : const Color(0xFF15803D));
    final badgeText = hasDeviationWarning
        ? 'Sapma Uyarısı'
        : (isFromCache ? 'Önbellek · $clockText' : 'TR · $clockText');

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
                  child: GestureDetector(
                    onTap: _openDistrictPicker,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Mersin · ${_clock.district.displayName} ▾',
                          style: const TextStyle(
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
                  tooltip: '30 Günlük Takvim',
                  onPressed: _open30DaySheet,
                  icon: const Icon(Icons.calendar_month_outlined, size: 18),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Vakitleri yenile',
                  onPressed: refreshing ? null : () => _refresh(forceRefresh: true),
                  icon: refreshing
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
            if (loading)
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
                        error ?? 'Vakitler yüklenemedi.',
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
              if (hasClockSkewWarning)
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
              if (error != null && (isFromCache || hasDeviationWarning))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    error,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: hasDeviationWarning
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
