import 'dart:async';
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import '../services/mersin_prayer_times_service.dart';
import '../services/notification_service.dart';

class MersinLivePrayerCard extends StatefulWidget {
  const MersinLivePrayerCard({
    super.key,
    required this.hideIdentity,
  });

  final bool hideIdentity;

  @override
  State<MersinLivePrayerCard> createState() => _MersinLivePrayerCardState();
}

class _MersinLivePrayerCardState extends State<MersinLivePrayerCard> {
  final MersinPrayerTimesService _service = MersinPrayerTimesService.instance;
  final NotificationService _notifications = NotificationService.instance;

  Timer? _ticker;
  MersinDayTimings? _timings;
  Set<MersinPrayerSlot> _enabledAlarms = <MersinPrayerSlot>{};
  DateTime _now = DateTime.now();
  bool _loading = true;
  bool _refreshing = false;
  bool _isFromCache = false;
  bool _expanded = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initData();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final current = DateTime.now();
      final todayKey = MersinPrayerTimesService.formatDateKey(current);
      setState(() => _now = current);

      if (_timings != null && _timings!.dateKey != todayKey && !_refreshing) {
        _refresh(forceRefresh: true);
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _initData() async {
    final alarms = await _service.loadEnabledAlarms();
    final result = await _service.loadOrFetchToday(now: _now);
    if (!mounted) return;
    setState(() {
      _enabledAlarms = alarms;
      _timings = result.timings;
      _isFromCache = result.isFromCache;
      _error = result.errorMessage;
      _loading = false;
    });
  }

  Future<void> _refresh({bool forceRefresh = true}) async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    final result = await _service.loadOrFetchToday(
      forceRefresh: forceRefresh,
      now: DateTime.now(),
    );
    if (!mounted) return;
    setState(() {
      if (result.timings != null) {
        _timings = result.timings;
      }
      _isFromCache = result.isFromCache;
      _error = result.errorMessage;
      _refreshing = false;
    });
    if (result.timings != null && _enabledAlarms.isNotEmpty) {
      await _resyncEnabledAlarms(result.timings!);
    }
  }

  Future<void> _resyncEnabledAlarms(MersinDayTimings timings) async {
    for (final slot in _enabledAlarms) {
      final t = timings[slot];
      if (t == null) continue;
      await _notifications.schedulePrayerTimeAlarm(
        slotId: slot.slotId,
        label: slot.label,
        hour: t.hour,
        minute: t.minute,
        hideIdentity: widget.hideIdentity,
      );
    }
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

    final updated = await _service.setAlarmEnabled(slot, nextEnabled);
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
    final nextPrayer = timings != null
        ? MersinPrayerTimesService.computeNextPrayer(timings, _now)
        : null;
    final clockText =
        '${_now.hour.toString().padLeft(2, '0')}:'
        '${_now.minute.toString().padLeft(2, '0')}:'
        '${_now.second.toString().padLeft(2, '0')}';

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
                            : 'Diyanet İşleri Başkanlığı',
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
                    color: (_isFromCache ? const Color(0xFFD97706) : const Color(0xFF15803D))
                        .withValues(alpha: isDark ? 0.25 : 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _isFromCache ? 'Önbellek' : 'Canlı · $clockText',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: _isFromCache
                          ? const Color(0xFFD97706)
                          : const Color(0xFF15803D),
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
                            'Saat ${nextPrayer.formattedTime} · Mersin',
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
              if (_error != null && _isFromCache)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: Color(0xFFD97706),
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
