import 'package:flutter/material.dart';
import '../models/kaza_models.dart';
import '../services/calculation_service.dart';
import '../state/kaza_controller.dart';
import '../theme/app_theme.dart';
import '../features/tools/module_flags_service.dart';
import '../features/quran/quran_reader_screen.dart';
import '../features/library/religious_library_screen.dart';
import '../widgets/day_kaza_card.dart';
import '../widgets/mersin_live_prayer_card.dart';

enum _DayFilter { all, incomplete, completed, phase }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final KazaController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const List<String> _dailyQuotes = [
    'Amellerin en sevimlisi, az da olsa devamlı olanıdır.',
    'Bugün attığın küçük bir adım, yarının büyük huzurudur.',
    'Sabır ve namazla yardım isteyin; şüphesiz Allah sabredenlerle beraberdir.',
    'Her tamamlanan vakit, omuzundan inen bir yük ve kalbine dolan bir ferahlıktır.',
    'Kendine karşı nazik ol; önemli olan bugün devam edebilmek.',
    'Yavaş ilerlemekten korkma; durmaktan sakın. Her gün bir adım.',
    'Bir damla bir damla göl olur; bir vakit bir vakit koca borç biter.',
    'Niyetin halis, adımın sakin olsun; Allah kolaylık verir.',
    'Bugünün gayreti, yarının duası ve huzurudur.',
    'Her günü bir sayfa gibi düşün; bugün güzel bir iz bırak.',
    'Zorlukla beraber muhakkak bir kolaylık vardır.',
    'Bir vakti kılmak, bir dünyayı kazanmaktan daha hayırlıdır.',
    'Düzen, motivasyonun bittiği yerde seni taşıyan güçtür.',
    'Bugün bir kutu bile doldursan, dünden daha ileridesin.',
    'Vefayla ve sabırla sürdürülen her amel bereketlenir.',
    'Kalbini ferah tut; niyet edildiği an yol yarılanmıştır.',
  ];

  final ScrollController _scrollCtrl = ScrollController();
  final TextEditingController _jumpCtrl = TextEditingController();
  _DayFilter _filter = _DayFilter.all;
  int _loadedCount = 120;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(() {
      if (!_scrollCtrl.hasClients) return;
      if (_scrollCtrl.position.pixels >= _scrollCtrl.position.maxScrollExtent - 500) {
        setState(() => _loadedCount += 90);
      }
    });
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _jumpCtrl.dispose();
    super.dispose();
  }

  String _todayQuote() {
    final now = DateTime.now();
    final dayOfYear = now.difference(DateTime(now.year, 1, 1)).inDays;
    return _dailyQuotes[dayOfYear % _dailyQuotes.length];
  }

  List<int> _buildFilteredDays(DebtSummary summary, DebtSettings settings) {
    final total = summary.totalTrackingDays;
    final list = <int>[];
    for (int d = 1; d <= total; d += 1) {
      if (_filter == _DayFilter.phase && d > settings.phaseGoalDays) continue;
      if (_filter == _DayFilter.incomplete && widget.controller.isDayComplete(d)) continue;
      if (_filter == _DayFilter.completed && !widget.controller.isDayComplete(d)) continue;
      list.add(d);
    }
    return list;
  }

  Future<void> _openJumpDialog(DebtSummary summary) async {
    _jumpCtrl.text = '${summary.nextIncompleteDay}';
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Güne Atla', style: TextStyle(fontWeight: FontWeight.w800)),
        content: TextField(
          controller: _jumpCtrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Gün numarası (1 - ${summary.totalTrackingDays})',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () {
              final val = int.tryParse(_jumpCtrl.text.trim());
              if (val != null && val >= 1 && val <= summary.totalTrackingDays) {
                Navigator.of(ctx).pop(val);
              }
            },
            child: const Text('Git'),
          ),
        ],
      ),
    );

    if (chosen == null || !mounted) return;
    setState(() {
      _filter = _DayFilter.all;
      if (chosen > _loadedCount) {
        _loadedCount = chosen + 60;
      }
    });
    _openDayActionsSheet(chosen);
  }

  Future<void> _openTemplateSheet() async {
    final settings = widget.controller.settings;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Hazır Plan Şablonları',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                settings.debtLocked
                    ? 'Borç kilidi açık. Değiştirmek için Ayarlar\'dan kilidi kaldırın.'
                    : 'Mevcut işaretli vakitleriniz korunur; yalnızca toplam gün hedefi güncellenir.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(ctx).colorScheme.onSurface.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 12),
              ...KazaTemplate.values.map((tpl) {
                final isSelected = settings.totalDebtDays == tpl.debtDays &&
                    settings.dailyTarget == tpl.dailyTarget &&
                    settings.debtLocked == tpl.locksDebt;
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: Icon(
                      isSelected ? Icons.check_circle : Icons.view_timeline_outlined,
                      color: isSelected ? Theme.of(ctx).colorScheme.primary : null,
                    ),
                    title: Text(
                      tpl.label,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                    subtitle: Text(tpl.description, style: const TextStyle(fontSize: 12)),
                    enabled: !settings.debtLocked || tpl == KazaTemplate.customLocked,
                    onTap: () async {
                      await widget.controller.applyTemplate(tpl);
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openDayActionsSheet(int dayNumber) async {
    final existingNote = widget.controller.notes[dayNumber]?.note ?? '';
    final noteCtrl = TextEditingController(text: existingNote);
    final requiredSlots = CalculationService.slotsRequiredForDay(
      dayNumber: dayNumber,
      settings: widget.controller.settings,
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            4,
            18,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Gün $dayNumber İşlemleri',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: () async {
                    await widget.controller.completeDaySet(dayNumber);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  icon: const Icon(Icons.done_all),
                  label: Text(
                    requiredSlots == 3
                        ? 'Gün $dayNumber · 3\'lü seti tamamla'
                        : 'Gün $dayNumber · Tüm kutuları ($requiredSlots) tamamla',
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    await widget.controller.clearDay(dayNumber);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Bu günü temizle (Geri alınabilir)'),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: noteCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Günün Notu',
                    hintText: 'Örn. Yatsı sonrası kılındı, dua notu…',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.tonal(
                  onPressed: () async {
                    await widget.controller.saveNote(dayNumber, noteCtrl.text);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: const Text('Notu Kaydet'),
                ),
              ],
            ),
          ),
        );
      },
    );
    noteCtrl.dispose();
  }

  Future<void> _openHistorySheet() async {
    final entries = widget.controller.history;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'İşlem Geçmişi',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  TextButton.icon(
                    onPressed: entries.isEmpty
                        ? null
                        : () async {
                            await widget.controller.undoLastAction();
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          },
                    icon: const Icon(Icons.undo, size: 17),
                    label: const Text('Son işlemi geri al'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: entries.isEmpty
                    ? const Center(child: Text('Henüz kayıtlı işlem yok.'))
                    : ListView.separated(
                        itemCount: entries.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final entry = entries[idx];
                          final dt = DateTime.fromMillisecondsSinceEpoch(entry.createdAtEpochMs);
                          final hh = dt.hour.toString().padLeft(2, '0');
                          final mm = dt.minute.toString().padLeft(2, '0');
                          return ListTile(
                            dense: true,
                            leading: Icon(
                              entry.actionType == 'toggle_off' || entry.actionType == 'clear_day'
                                  ? Icons.remove_circle_outline
                                  : Icons.check_circle_outline,
                              size: 20,
                            ),
                            title: Text(
                              entry.summary,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                            ),
                            trailing: Text(
                              '$hh:$mm',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final settings = c.settings;
    final summary = c.summary!;
    final prayers = PrayerType.activePrayers(includeVitir: settings.includeVitir);
    final filteredDays = _buildFilteredDays(summary, settings);
    final visibleDays = filteredDays.take(_loadedCount).toList();
    final primary = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isThreeColCompact = settings.compactThreeColMobile;
    final showGift = settings.showGiftBanner && !settings.lockDedication;
    final hideDedication = settings.lockDedication && (settings.pinLockEnabled || settings.biometricEnabled);
    final owner = settings.ownerName.trim().isEmpty ? 'Nazdar' : settings.ownerName.trim();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              settings.customAppTitle,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            Text(
              '${summary.totalDebtDays} gün borç · ${summary.totalTrackingDays} takip satırı',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
              ),
            ),
          ],
        ),
        actions: [
          if (ModuleFlagsService.instance.flags.quranReaderEnabled)
            IconButton(
              tooltip: 'Kur’an-ı Kerim & Arama',
              icon: const Icon(Icons.menu_book_outlined),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const QuranReaderScreen(),
                  ),
                );
              },
            ),
          if (ModuleFlagsService.instance.flags.libraryEnabled)
            IconButton(
              tooltip: 'Dini Kitaplar Kütüphanesi',
              icon: const Icon(Icons.local_library_outlined),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ReligiousLibraryScreen(),
                  ),
                );
              },
            ),
          IconButton(
            tooltip: 'Hazır Şablonlar',
            icon: const Icon(Icons.view_timeline_outlined),
            onPressed: _openTemplateSheet,
          ),
          IconButton(
            tooltip: 'Güne Atla',
            icon: const Icon(Icons.search),
            onPressed: () => _openJumpDialog(summary),
          ),
          IconButton(
            tooltip: 'Geçmiş',
            icon: const Icon(Icons.history),
            onPressed: _openHistorySheet,
          ),
          IconButton(
            tooltip: 'Geri Al',
            icon: const Icon(Icons.undo),
            onPressed: c.history.isEmpty
                ? null
                : () async {
                    final ok = await c.undoLastAction();
                    if (ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Son işlem geri alındı.'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
          ),
        ],
      ),
      body: CustomScrollView(
        controller: _scrollCtrl,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MersinLivePrayerCard(
                    hideIdentity: settings.hideIdentityInPrivacy &&
                        (settings.pinLockEnabled || settings.biometricEnabled),
                    showKerahatBadge:
                        ModuleFlagsService.instance.flags.kerahatBadgeEnabled,
                  ),
                  if (c.isBackupOverdue)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.18 : 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFFD97706).withValues(alpha: 0.45),
                      ),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.backup_outlined, size: 17, color: Color(0xFFD97706)),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Yedekleme hatırlatması: Ayarlar\'dan şifreli yedeğinizi almayı unutmayın.',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (showGift && !hideDedication)
                  GestureDetector(
                    onTap: c.openWelcomeCard,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: isDark ? 0.16 : 0.07),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: primary.withValues(alpha: 0.25)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.favorite_outline, size: 18, color: primary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$owner için hazırlandı',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: primary,
                                  ),
                                ),
                                Text(
                                  settings.dedicationMessage,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: 18,
                            color: primary.withValues(alpha: 0.7),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (settings.showDailyQuote)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8, left: 2, right: 2),
                    child: Text(
                      '“${_todayQuote()}”',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${summary.completedTrackingDays} / ${summary.totalTrackingDays} gün tamam',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                            ),
                            Text(
                              '%${summary.completionPercent.toStringAsFixed(1)} · Seri ${summary.currentStreakDays}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                                color: primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: summary.completionPercent / 100.0,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: AppTheme.penColors.map((pen) {
                                    final selected = settings.activePenColorHex == pen.hex;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: GestureDetector(
                                        onTap: () => c.setActivePenColor(pen.hex),
                                        child: Container(
                                          width: 22,
                                          height: 22,
                                          decoration: BoxDecoration(
                                            color: Color(pen.hex),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: selected
                                                  ? Theme.of(context).colorScheme.onSurface
                                                  : Colors.transparent,
                                              width: 2.2,
                                            ),
                                          ),
                                          child: selected
                                              ? const Icon(Icons.check, size: 12, color: Colors.white)
                                              : null,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: isThreeColCompact ? 'Rahat görünüm' : '3 sütun A4 görünüm',
                              icon: Icon(
                                isThreeColCompact ? Icons.view_agenda_outlined : Icons.grid_view,
                                size: 20,
                              ),
                              onPressed: () => c.updateSettings(
                                settings.copyWith(compactThreeColMobile: !isThreeColCompact),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterButton(
                        label: 'Tümü (${summary.totalTrackingDays})',
                        selected: _filter == _DayFilter.all,
                        onTap: () => setState(() => _filter = _DayFilter.all),
                      ),
                      const SizedBox(width: 6),
                      _FilterButton(
                        label: 'Eksik (${summary.remainingTrackingDays})',
                        selected: _filter == _DayFilter.incomplete,
                        onTap: () => setState(() => _filter = _DayFilter.incomplete),
                      ),
                      const SizedBox(width: 6),
                      _FilterButton(
                        label: 'Tamam (${summary.completedTrackingDays})',
                        selected: _filter == _DayFilter.completed,
                        onTap: () => setState(() => _filter = _DayFilter.completed),
                      ),
                      const SizedBox(width: 6),
                      _FilterButton(
                        label: 'İlk ${settings.phaseGoalDays} Gün',
                        selected: _filter == _DayFilter.phase,
                        onTap: () => setState(() => _filter = _DayFilter.phase),
                      ),
                    ],
                  ),
                ),
                ],
              ),
            ),
          ),
          // Lazy-loaded day grid
          if (visibleDays.isEmpty)
            const SliverToBoxAdapter(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Bu filtrede gösterilecek gün bulunmuyor.',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            )
          else
            SliverLayoutBuilder(
              builder: (ctx, constraints) {
                final maxW = constraints.crossAxisExtent - 24;
                final int crossAxisCount = isThreeColCompact
                    ? 3
                    : (maxW >= 700 ? 3 : (maxW >= 460 ? 2 : 1));
                final double estimatedHeight = isThreeColCompact
                    ? (settings.includeVitir ? 156 : 138)
                    : (settings.wideBoxesMode
                        ? (settings.includeVitir ? 305 : 265)
                        : (settings.includeVitir ? 265 : 230));
                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    2,
                    12,
                    settings.oneHandedMode ? 88 : 22,
                  ),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      mainAxisSpacing: isThreeColCompact ? 6 : 10,
                      crossAxisSpacing: isThreeColCompact ? 6 : 10,
                      mainAxisExtent: estimatedHeight,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (_, idx) {
                        final dayNumber = visibleDays[idx];
                        final requiredSlots = CalculationService.slotsRequiredForDay(
                          dayNumber: dayNumber,
                          settings: settings,
                        );
                        return DayKazaCard(
                          dayNumber: dayNumber,
                          prayers: prayers,
                          slotCount: requiredSlots,
                          marks: c.marks,
                          hasNote: c.notes.containsKey(dayNumber),
                          largeText: settings.largeTextMode,
                          compact: isThreeColCompact,
                          wideBoxes: settings.wideBoxesMode,
                          onToggleBox: (prayer, slotIdx) => c.toggleMark(
                            dayNumber: dayNumber,
                            prayer: prayer,
                            slotIndex: slotIdx,
                          ),
                          onOpenDayActions: () => _openDayActionsSheet(dayNumber),
                        );
                      },
                      childCount: visibleDays.length,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
      bottomSheet: settings.oneHandedMode
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  top: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => c.completeDaySet(summary.nextIncompleteDay),
                        icon: const Icon(Icons.done_all, size: 18),
                        label: Text('Gün ${summary.nextIncompleteDay} Seti Tamamla'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: 'Geri Al',
                      onPressed: c.history.isEmpty ? null : c.undoLastAction,
                      icon: const Icon(Icons.undo),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Güne Atla',
                      onPressed: () => _openJumpDialog(summary),
                      icon: const Icon(Icons.search),
                    ),
                  ],
                ),
              ),
            )
          : null,
      floatingActionButton: settings.oneHandedMode
          ? null
          : FloatingActionButton.extended(
              onPressed: () => c.completeDaySet(summary.nextIncompleteDay),
              icon: const Icon(Icons.done_all),
              label: Text('Gün ${summary.nextIncompleteDay} · 3\'lü Set'),
            ),
    );
  }
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: selected ? Colors.white : null,
        ),
      ),
      selected: selected,
      selectedColor: primary,
      checkmarkColor: Colors.white,
      onSelected: (_) => onTap(),
    );
  }
}
