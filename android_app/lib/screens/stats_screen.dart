import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/kaza_models.dart';
import '../services/calculation_service.dart';
import '../state/kaza_controller.dart';
import '../widgets/heatmap_calendar_card.dart';

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key, required this.controller});

  final KazaController controller;

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  final TextEditingController _ageCtrl = TextEditingController(text: '26');
  final TextEditingController _pubertyCtrl = TextEditingController(text: '14');
  final TextEditingController _regularYearsCtrl = TextEditingController(text: '2');
  final TextEditingController _travelDaysCtrl = TextEditingController(text: '0');
  final TextEditingController _customDeductCtrl = TextEditingController(text: '0');
  final TextEditingController _simLabelCtrl = TextEditingController();
  PrayerType _bulkPrayer = PrayerType.sabah;
  bool _bulkBusy = false;

  @override
  void dispose() {
    _ageCtrl.dispose();
    _pubertyCtrl.dispose();
    _regularYearsCtrl.dispose();
    _travelDaysCtrl.dispose();
    _customDeductCtrl.dispose();
    _simLabelCtrl.dispose();
    super.dispose();
  }

  CalculatorResult _computeCalculator() {
    return widget.controller.calculateDebtPlan(
      input: CalculatorInput(
        currentAge: int.tryParse(_ageCtrl.text.trim()) ?? 26,
        pubertyAge: int.tryParse(_pubertyCtrl.text.trim()) ?? 14,
        regularYears: double.tryParse(_regularYearsCtrl.text.trim().replaceAll(',', '.')) ?? 0,
        travelDays: int.tryParse(_travelDaysCtrl.text.trim()) ?? 0,
        customDeductionDays: int.tryParse(_customDeductCtrl.text.trim()) ?? 0,
        dailyTargetSlots: widget.controller.settings.dailyTarget,
        includeVitir: widget.controller.settings.includeVitir,
      ),
    );
  }

  List<(String label, int count)> _computeMonthlyPaceBuckets(List<HeatmapCell> cells) {
    if (cells.isEmpty) return const [];
    final recent = cells.length > 28 ? cells.sublist(cells.length - 28) : cells;
    final buckets = <(String, int)>[];
    final totalWeeks = (recent.length / 7).ceil();
    for (int w = 0; w < totalWeeks; w += 1) {
      final start = w * 7;
      final end = (start + 7).clamp(0, recent.length);
      int sum = 0;
      for (int i = start; i < end; i += 1) {
        sum += recent[i].count;
      }
      final label = w == totalWeeks - 1 ? 'Bu Hf' : '${totalWeeks - w} Hf Önce';
      buckets.add((label, sum));
    }
    return buckets;
  }

  Future<void> _runBulkDays(int dayCount) async {
    if (_bulkBusy) return;
    setState(() => _bulkBusy = true);
    try {
      final c = widget.controller;
      final res = await c.bulkCompleteDayRange(
        startDay: c.summary?.nextIncompleteDay ?? 1,
        dayCount: dayCount,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res.summaryMessage)),
        );
      }
    } finally {
      if (mounted) setState(() => _bulkBusy = false);
    }
  }

  Future<void> _runBulkSinglePrayer() async {
    if (_bulkBusy) return;
    setState(() => _bulkBusy = true);
    try {
      final res = await widget.controller.bulkCompleteSinglePrayer(
        prayer: _bulkPrayer,
        count: 10,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res.summaryMessage)),
        );
      }
    } finally {
      if (mounted) setState(() => _bulkBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final summary = c.summary!;
    final dateFmt = DateFormat('d MMM yyyy', 'tr_TR');
    final primary = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final islamicProfile = c.todayIslamicProfile;
    final activePrayers = PrayerType.activePrayers(includeVitir: c.settings.includeVitir);
    if (!activePrayers.contains(_bulkPrayer)) {
      _bulkPrayer = activePrayers.first;
    }

    final simulations = CalculationService.simulateRemainingDebt(
      remainingPrayers: summary.remainingPrayerCount,
      dailyTargetPrayers: summary.dailyTarget * summary.prayersPerDay,
    );
    final maxLast7 = summary.last7Days.fold<int>(
      1,
      (prev, item) => item.count > prev ? item.count : prev,
    );
    final monthlyBuckets = _computeMonthlyPaceBuckets(summary.heatmapCells);
    final maxMonthly = monthlyBuckets.fold<int>(
      1,
      (prev, item) => item.$2 > prev ? item.$2 : prev,
    );

    final (paceTitle, paceColor, paceIcon) = switch (summary.weeklyPaceStatus) {
      WeeklyPaceStatus.ahead => (
          'Harika Tempo! Haftalık hedefin üzerindesiniz.',
          const Color(0xFF059669),
          Icons.trending_up,
        ),
      WeeklyPaceStatus.onTrack => (
          'Dengeli İlerleyiş · Haftalık hedefinize ulaştınız.',
          primary,
          Icons.check_circle_outline,
        ),
      WeeklyPaceStatus.behind => (
          'Nazik Hatırlatma: Haftalık hedefinize ${((c.settings.weeklyGoalMinPrayers - summary.weeklyVelocity).clamp(0, 999)).round()} vakit kaldı.',
          const Color(0xFFD97706),
          Icons.bolt_outlined,
        ),
    };

    final calcResult = _computeCalculator();

    return Scaffold(
      appBar: AppBar(
        title: const Text('İstatistik & Hesaplayıcı', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
        children: [
          if (islamicProfile != null) ...[
            Semantics(
              label: '${islamicProfile.label} hatırlatması: ${islamicProfile.reminderMessage}',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: isDark ? 0.2 : 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: primary.withValues(alpha: 0.32)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome, color: primary, size: 19),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            islamicProfile.label,
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 12.5,
                              color: primary,
                            ),
                          ),
                          Text(
                            islamicProfile.reminderMessage,
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          // Weekly Pace Coach banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: paceColor.withValues(alpha: isDark ? 0.16 : 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: paceColor.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(paceIcon, color: paceColor, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    paceTitle,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Core KPI Grid
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  label: 'Tamamlanan Vakit',
                  value: '${summary.completedPrayerCount}',
                  sub: '/ ${summary.totalPrayerDebt}',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatTile(
                  label: 'Tahmini Bitiş',
                  value: summary.estimatedFinishDate == null
                      ? '—'
                      : dateFmt.format(summary.estimatedFinishDate!),
                  sub: 'Günde ~${summary.dailyVelocity.toStringAsFixed(1)} vakit',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  label: 'Mevcut Seri',
                  value: '${summary.currentStreakDays} gün',
                  sub: 'En iyi: ${summary.bestStreakDays} gün',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatTile(
                  label: 'Kalan Gün',
                  value: '${summary.remainingTrackingDays}',
                  sub: 'Bugün ${summary.todayPrayersCount} vakit',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Streak Freeze Summary Row
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.ac_unit, color: primary, size: 20),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Seri Dondurma Hakkı (Bu Ay)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                  ),
                  Text(
                    'Kullanılan: ${summary.usedFreezesCount} · Kalan: ${summary.remainingFreezesCount}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          // 12-week heatmap calendar + streak freeze
          HeatmapCalendarCard(
            cells: summary.heatmapCells,
            remainingFreezes: summary.remainingFreezesCount,
            onToggleFreeze: c.toggleStreakFreeze,
          ),
          const SizedBox(height: 14),
          // Monthly 4-Week Pace Trend Chart
          if (monthlyBuckets.isNotEmpty) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Aylık Hız Trendi (Son 4 Hafta)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 118,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: monthlyBuckets.map((bucket) {
                          final ratio = bucket.$2 / maxMonthly;
                          return Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text(
                                  '${bucket.$2}',
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  height: (72 * ratio).clamp(6, 72),
                                  margin: const EdgeInsets.symmetric(horizontal: 10),
                                  decoration: BoxDecoration(
                                    color: bucket.$2 > 0
                                        ? primary
                                        : (isDark
                                            ? const Color(0xFF27272A)
                                            : const Color(0xFFE5E0DE)),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  bucket.$1,
                                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          // Quick & Bulk Deduction Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Hızlı & Toplu Düşüm',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sıradaki eksik günden başlayarak atomik işlemle toplu düşüm yapın. Borç sınırını aşan talepler otomatik engellenir.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _bulkBusy ? null : () => _runBulkDays(7),
                        icon: const Icon(Icons.fast_forward, size: 17),
                        label: const Text('Sonraki 7 Gün Düş'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _bulkBusy ? null : () => _runBulkDays(30),
                        icon: const Icon(Icons.calendar_month, size: 17),
                        label: const Text('Sonraki 30 Gün Düş'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<PrayerType>(
                          value: _bulkPrayer,
                          decoration: const InputDecoration(
                            labelText: 'Tek Vakit',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: activePrayers
                              .map(
                                (p) => DropdownMenuItem<PrayerType>(
                                  value: p,
                                  child: Text(p.label),
                                ),
                              )
                              .toList(),
                          onChanged: (val) {
                            if (val != null) setState(() => _bulkPrayer = val);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _bulkBusy ? null : _runBulkSinglePrayer,
                        child: const Text('+10 Düş'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          // What-if Simulator (+1/+2/+3/+5 extra prayers/day)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Hızlandırma Simülatörü',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Mevcut planınıza ek her gün fazladan kaza kılarsanız ne kadar erken biter?',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...simulations.map((sim) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: isDark ? 0.22 : 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '+${sim.extraPrayersPerDay}',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                color: primary,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${sim.daysSaved} gün erken biter',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                            ),
                          ),
                          Text(
                            dateFmt.format(sim.estimatedDate),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Smart Kaza Calculator + Saved Simulations
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Akıllı Kaza Hesaplayıcı',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _ageCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Yaş',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _pubertyCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Buluğ Yaşı',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _regularYearsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Düzenli Yıl',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _travelDaysCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Yolculuk / Düşüm (gün)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _customDeductCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Mazeret / Özel Düşüm',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: isDark ? 0.14 : 0.06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Net Tahmini Borç: ${calcResult.netDebtDays} gün (${calcResult.totalPrayers} vakit)',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13.5,
                            color: primary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Brüt ${calcResult.grossDays} gün − ${calcResult.deductedDays} gün düşüm · ${calcResult.trackingDays} takip satırı',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _simLabelCtrl,
                                decoration: const InputDecoration(
                                  hintText: 'Plan adı (isteğe bağlı)',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: calcResult.netDebtDays < 1
                                  ? null
                                  : () async {
                                      await c.saveSimulation(
                                        label: _simLabelCtrl.text.trim().isEmpty
                                            ? '${calcResult.netDebtDays} Günlük Senaryo'
                                            : _simLabelCtrl.text.trim(),
                                        totalDebtDays: calcResult.netDebtDays,
                                        dailyTarget: c.settings.dailyTarget,
                                        extraPrayersPerDay: 0,
                                        estimatedFinishDate: calcResult.baseFinishDate,
                                      );
                                      _simLabelCtrl.clear();
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(
                                            content: Text('Simülasyon kaydedildi.'),
                                          ),
                                        );
                                      }
                                    },
                              icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                              label: const Text('Kaydet'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        FilledButton.tonalIcon(
                          onPressed: c.settings.debtLocked || calcResult.netDebtDays < 1
                              ? null
                              : () async {
                                  await c.updateSettings(
                                    c.settings.copyWith(totalDebtDays: calcResult.netDebtDays),
                                  );
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Toplam borç ${calcResult.netDebtDays} gün olarak güncellendi.',
                                        ),
                                      ),
                                    );
                                  }
                                },
                          icon: const Icon(Icons.check, size: 17),
                          label: Text(
                            c.settings.debtLocked
                                ? 'Borç Kilidi Açık'
                                : 'Bu Hesabı Plana Uygula',
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (c.savedSimulations.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Kayıtlı Simülasyonlar',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    ...c.savedSimulations.map((sim) {
                      final parsedDate = DateTime.tryParse(sim.estimatedFinishIso);
                      final dateLabel = parsedDate == null ? '—' : dateFmt.format(parsedDate);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    sim.label,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  Text(
                                    '${sim.totalDebtDays} gün · Günde ${sim.dailyTarget} kaza · Bitiş: $dateLabel',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.7),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: c.settings.debtLocked
                                  ? null
                                  : () => c.updateSettings(
                                        c.settings.copyWith(
                                          totalDebtDays: sim.totalDebtDays,
                                          dailyTarget: sim.dailyTarget,
                                        ),
                                      ),
                              child: const Text('Uygula'),
                            ),
                            if (sim.id != null)
                              IconButton(
                                tooltip: 'Sil',
                                icon: const Icon(Icons.delete_outline, size: 18),
                                onPressed: () => c.deleteSimulation(sim.id!),
                              ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          // 7-day strip chart
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Son 7 Gün',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 120,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: summary.last7Days.map((pt) {
                        final ratio = pt.count / maxLast7;
                        return Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                '${pt.count}',
                                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                height: (76 * ratio).clamp(6, 76),
                                margin: const EdgeInsets.symmetric(horizontal: 5),
                                decoration: BoxDecoration(
                                  color: pt.count > 0
                                      ? primary
                                      : (isDark ? const Color(0xFF27272A) : const Color(0xFFE5E0DE)),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                pt.shortLabel,
                                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Prayer breakdown
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Vakit Dağılımı',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  ...summary.prayerBreakdown.map((item) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                item.prayer.label,
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                              ),
                              Text(
                                '${item.completed} / ${item.total}',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(value: item.ratio, minHeight: 7),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Milestones
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Kilometre Taşları',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  ...summary.milestones.map((m) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  m.label,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                ),
                              ),
                              Text(
                                m.reached ? 'Tamamlandı' : '${m.remainingDays} gün kaldı',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11.5,
                                  color: m.reached ? primary : null,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(value: m.ratio, minHeight: 7),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.sub,
  });

  final String label;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label: $value ($sub)',
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
              Text(
                sub,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.62),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
