import 'package:flutter/material.dart';
import '../../data/database_helper.dart';
import 'quran_hybrid_repository.dart';
import 'quran_integrity_service.dart';
import 'quran_models.dart';
import 'quran_search_engine.dart';
import 'quran_seed_data.dart';

enum _QuranViewMode { study, mushaf }

class QuranReaderScreen extends StatefulWidget {
  const QuranReaderScreen({super.key});

  @override
  State<QuranReaderScreen> createState() => _QuranReaderScreenState();
}

class _QuranReaderScreenState extends State<QuranReaderScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  QuranSearchEngine _engine = QuranSearchEngine();
  _QuranViewMode _viewMode = _QuranViewMode.study;

  int _selectedSurahNo = 1;
  int? _highlightAyahNo;
  double _arabicFontSize = 26;
  bool _showTefsir = true;
  bool _loading = true;
  bool _fetchingSurah = false;
  String _activeSourceLabel = 'Yerel SQLite';
  String? _fetchError;
  QuranDownloadProgress? _batchProgress;

  List<QuranVerse> _versesInSurah = [];
  Map<String, QuranBookmark> _bookmarks = {};
  QuranReadingState _readingState = QuranReadingState.initial();
  QuranIntegrityReport? _integrityReport;

  @override
  void initState() {
    super.initState();
    _initReader();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initReader() async {
    try {
      await DatabaseHelper.instance.seedQuranIfEmpty();
      final allVerses = await DatabaseHelper.instance.loadAllQuranVerses();
      final bookmarks = await DatabaseHelper.instance.loadQuranBookmarks();
      final state = await DatabaseHelper.instance.loadQuranReadingState();
      final report = QuranIntegrityService.audit(
        surahs: QuranSeedData.allSurahs,
        verses: allVerses.isNotEmpty ? allVerses : QuranSeedData.starterVerses,
      );
      if (!mounted) return;
      _engine = QuranSearchEngine(
        surahs: QuranSeedData.allSurahs,
        verses: report.validVerses,
      );
      setState(() {
        _integrityReport = report;
        _readingState = state;
        _selectedSurahNo = QuranLocator.clampSurah(state.lastSurahNumber);
        _bookmarks = {for (final b in bookmarks) b.referenceKey: b};
        _versesInSurah = _engine.versesForSurah(_selectedSurahNo);
        _loading = false;
      });
    } catch (_) {
      final report = QuranIntegrityService.audit(
        surahs: QuranSeedData.allSurahs,
        verses: QuranSeedData.starterVerses,
      );
      if (!mounted) return;
      _engine = QuranSearchEngine(
        surahs: QuranSeedData.allSurahs,
        verses: report.validVerses,
      );
      setState(() {
        _integrityReport = report;
        _versesInSurah = _engine.versesForSurah(_selectedSurahNo);
        _loading = false;
      });
    }
  }

  Future<void> _selectSurah(
    int surahNo, {
    int? ayahNo,
    bool forceRefresh = false,
  }) async {
    final safeSurah = QuranLocator.clampSurah(surahNo);
    final meta = QuranLocator.surahMeta(safeSurah);
    final safeAyah = ayahNo != null ? QuranLocator.clampAyah(safeSurah, ayahNo) : 1;
    final cachedSlice = _engine.versesForSurah(safeSurah);

    setState(() {
      _selectedSurahNo = safeSurah;
      _highlightAyahNo = ayahNo != null ? safeAyah : null;
      _versesInSurah = cachedSlice;
      _fetchError = null;
      _fetchingSurah = forceRefresh || cachedSlice.length < meta.ayahCount;
    });

    final nextState = QuranReadingState(
      lastSurahNumber: safeSurah,
      lastAyahNumber: safeAyah,
      lastPageNumber: meta.startPage,
      hatimCount: _readingState.hatimCount,
      updatedAtUtcMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    _readingState = nextState;
    try {
      await DatabaseHelper.instance.saveQuranReadingState(nextState);
    } catch (_) {}

    if (forceRefresh || cachedSlice.length < meta.ayahCount) {
      final outcome = await QuranHybridRepository.instance.getSurah(
        safeSurah,
        forceRefresh: forceRefresh,
      );
      if (!mounted || _selectedSurahNo != safeSurah) return;
      if (outcome.hasData) {
        final merged = <String, QuranVerse>{
          for (final v in _engine.verses) v.referenceKey: v,
          for (final v in outcome.verses) v.referenceKey: v,
        };
        _engine = QuranSearchEngine(
          surahs: QuranSeedData.allSurahs,
          verses: merged.values.toList(),
        );
      }
      setState(() {
        _versesInSurah = outcome.hasData ? outcome.verses : cachedSlice;
        _activeSourceLabel = outcome.sourceName;
        _fetchError = outcome.verified ? null : outcome.errorMessage;
        _fetchingSurah = false;
      });
    } else {
      setState(() {
        _activeSourceLabel = 'Yerel SQLite Önbelleği';
        _fetchingSurah = false;
      });
    }
  }

  Future<void> _incrementHatim() async {
    final nextState = QuranReadingState(
      lastSurahNumber: _readingState.lastSurahNumber,
      lastAyahNumber: _readingState.lastAyahNumber,
      lastPageNumber: _readingState.lastPageNumber,
      hatimCount: _readingState.hatimCount + 1,
      updatedAtUtcMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    setState(() => _readingState = nextState);
    try {
      await DatabaseHelper.instance.saveQuranReadingState(nextState);
    } catch (_) {
      // Non-fatal persistence fallback.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Hatim sayısı güncellendi: ${nextState.hatimCount}')),
    );
  }

  Future<void> _toggleBookmark(QuranVerse verse) async {
    final key = verse.referenceKey;
    final existing = _bookmarks[key];
    if (existing != null) {
      setState(() => _bookmarks.remove(key));
      try {
        await DatabaseHelper.instance
            .deleteQuranBookmark(verse.surahNumber, verse.ayahNumber);
      } catch (_) {}
      return;
    }
    final bm = QuranBookmark(
      surahNumber: verse.surahNumber,
      ayahNumber: verse.ayahNumber,
      createdAtUtcMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    setState(() => _bookmarks[key] = bm);
    try {
      await DatabaseHelper.instance.upsertQuranBookmark(bm);
    } catch (_) {}
  }

  Future<void> _editAyahNote(QuranVerse verse) async {
    final existing = _bookmarks[verse.referenceKey];
    final ctrl = TextEditingController(text: existing?.note ?? '');
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${verse.surahNumber}:${verse.ayahNumber} Ayet Notu'),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Tefekkür veya çalışma notunuzu yazın…',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null) return;
    final bm = QuranBookmark(
      surahNumber: verse.surahNumber,
      ayahNumber: verse.ayahNumber,
      note: saved.trim(),
      createdAtUtcMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    setState(() => _bookmarks[verse.referenceKey] = bm);
    try {
      await DatabaseHelper.instance.upsertQuranBookmark(bm);
    } catch (_) {}
  }

  Future<void> _openSearchSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final query = _searchCtrl.text;
          final hits = query.trim().isEmpty
              ? const <QuranSearchHit>[]
              : _engine.search(query);
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.78,
            maxChildSize: 0.94,
            minChildSize: 0.45,
            builder: (_, scrollCtrl) => Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                MediaQuery.of(ctx).viewInsets.bottom + 12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    onChanged: (_) => setModalState(() {}),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchCtrl.clear();
                                setModalState(() {});
                              },
                            )
                          : null,
                      hintText: '2:255, Bakara, Yasin, cüz 30, sayfa 604, rahmet…',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final sample in const [
                        '2:255',
                        '18:10',
                        'Yasin',
                        'cüz 30',
                        'sayfa 604',
                        'zorluk',
                      ])
                        ActionChip(
                          label: Text(sample, style: const TextStyle(fontSize: 11.5)),
                          onPressed: () {
                            _searchCtrl.text = sample;
                            setModalState(() {});
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: hits.isEmpty
                        ? const Center(
                            child: Text(
                              'Tam ayet (2:255), sure adı (Bakara), cüz, sayfa, Türkçe meal veya harekesiz Arapça arayın.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12.5),
                            ),
                          )
                        : ListView.separated(
                            controller: scrollCtrl,
                            itemCount: hits.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final hit = hits[i];
                              return ListTile(
                                title: Text(
                                  '${hit.surah.number}. ${hit.surah.nameTr}'
                                  '${hit.verse != null ? ' · ${hit.verse!.referenceKey}' : ''}',
                                  style: const TextStyle(fontWeight: FontWeight.w800),
                                ),
                                subtitle: Text(
                                  hit.verse != null
                                      ? hit.verse!.turkishMeal
                                      : '${hit.matchLabel} · Sayfa ${hit.targetPage} · Cüz ${hit.targetJuz}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Text(
                                  hit.matchLabel,
                                  style: const TextStyle(fontSize: 10.5),
                                ),
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  _selectSurah(
                                    hit.targetSurah,
                                    ayahNo: hit.verse?.ayahNumber,
                                  );
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openSurahPicker() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        maxChildSize: 0.92,
        builder: (_, scrollCtrl) => ListView.separated(
          controller: scrollCtrl,
          itemCount: QuranSeedData.allSurahs.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final s = QuranSeedData.allSurahs[i];
            final loadedCount = _engine.versesForSurah(s.number).length;
            return ListTile(
              leading: CircleAvatar(
                radius: 16,
                child: Text('${s.number}', style: const TextStyle(fontSize: 11)),
              ),
              title: Text(
                '${s.nameTr} (${s.nameAr})',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${s.revelationType} · ${s.ayahCount} ayet · Cüz ${s.startJuz} · Syf ${s.startPage}'
                '${loadedCount > 0 ? ' · $loadedCount ayet hazır' : ''}',
                style: const TextStyle(fontSize: 11.5),
              ),
              selected: s.number == _selectedSurahNo,
              onTap: () {
                Navigator.of(ctx).pop();
                _selectSurah(s.number);
              },
            );
          },
        ),
      ),
    );
  }

  void _openPackageInfoSheet() {
    final totalMb = QuranSeedData.offlineBundleManifest
        .fold<int>(0, (sum, item) => sum + item.estimatedSizeMb);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Hibrit Çevrimdışı Paket (~$totalMb MB Hedef)',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 6),
                if (_integrityReport != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Bütünlük: ${_integrityReport!.surahCount}/${_integrityReport!.expectedSurahs} sure · '
                      '${_engine.verses.length}/${_integrityReport!.expectedVerses} ayet · '
                      'Kaynak: $_activeSourceLabel',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                FilledButton.icon(
                  onPressed: _batchProgress != null &&
                          _batchProgress!.completedSurahs +
                                  _batchProgress!.failedSurahs <
                              QuranLocator.totalSurahs
                      ? () {
                          QuranHybridRepository.instance.cancelFullDownload();
                          setModalState(() {});
                        }
                      : () async {
                          final prog = await QuranHybridRepository.instance
                              .downloadAllSurahs(
                            repairOnlyMissing: true,
                            onProgress: (p) {
                              if (!mounted) return;
                              setState(() => _batchProgress = p);
                              if (ctx.mounted) setModalState(() {});
                            },
                          );
                          if (!mounted) return;
                          setState(() => _batchProgress = prog);
                          await _initReader();
                        },
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: Text(
                    _batchProgress == null
                        ? 'Tüm Kur’an’ı İndir / Onar (114 Sure)'
                        : 'İndiriliyor: ${_batchProgress!.completedSurahs}/114 (Hata: ${_batchProgress!.failedSurahs})',
                  ),
                ),
                if (_batchProgress != null) ...[
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: _batchProgress!.fraction),
                ],
                const SizedBox(height: 10),
                const Text(
                  'Herhangi bir sure seçildiğinde SQLite’ta eksikse 3 katmanlı HTTPS failover (alquran.cloud → quran.com v4 → statik CDN) ile otomatik indirilip doğrulanarak önbelleğe kaydedilir.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 10),
                for (final pkg in QuranSeedData.offlineBundleManifest)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      pkg.isBundledInStarterApk
                          ? Icons.check_circle
                          : Icons.download_for_offline_outlined,
                    ),
                    title: Text(pkg.title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    subtitle: Text('${pkg.relativePath} · ~${pkg.estimatedSizeMb} MB', style: const TextStyle(fontSize: 11)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final surah = _engine.surahByNumber(_selectedSurahNo) ?? QuranSeedData.allSurahs.first;
    final primary = Theme.of(context).colorScheme.primary;
    final progress = (surah.startPage / 604.0).clamp(0.0, 1.0);

    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: _openSurahPicker,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${surah.number}. ${surah.nameTr}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                  ),
                  const Icon(Icons.arrow_drop_down),
                ],
              ),
              Text(
                '${surah.revelationType} · Cüz ${surah.startJuz} · Syf ${surah.startPage}',
                style: const TextStyle(fontSize: 11),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Sureyi Yeniden İndir / Onar',
            icon: _fetchingSurah
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            onPressed: _fetchingSurah
                ? null
                : () => _selectSurah(_selectedSurahNo, forceRefresh: true),
          ),
          IconButton(
            tooltip: 'Kur’an’da Ara (2:255, Sure, Cüz, Sayfa)',
            icon: const Icon(Icons.search),
            onPressed: _openSearchSheet,
          ),
          IconButton(
            tooltip: 'Çevrimdışı Paket & Ses Durumu',
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: _openPackageInfoSheet,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: Row(
                    children: [
                      SegmentedButton<_QuranViewMode>(
                        segments: const [
                          ButtonSegment(
                            value: _QuranViewMode.study,
                            label: Text('Meal & Tefsir'),
                          ),
                          ButtonSegment(
                            value: _QuranViewMode.mushaf,
                            label: Text('Mushaf'),
                          ),
                        ],
                        selected: {_viewMode},
                        onSelectionChanged: (s) => setState(() => _viewMode = s.first),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Yazı Küçült',
                        icon: const Icon(Icons.text_decrease),
                        onPressed: _arabicFontSize > 18
                            ? () => setState(() => _arabicFontSize -= 2)
                            : null,
                      ),
                      IconButton(
                        tooltip: 'Yazı Büyüt',
                        icon: const Icon(Icons.text_increase),
                        onPressed: _arabicFontSize < 40
                            ? () => setState(() => _arabicFontSize += 2)
                            : null,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: LinearProgressIndicator(value: progress),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Syf ${surah.startPage}/604 · Hatim: ${_readingState.hatimCount}',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      TextButton(
                        onPressed: _incrementHatim,
                        child: const Text('+Hatim'),
                      ),
                    ],
                  ),
                ),
                if (_viewMode == _QuranViewMode.study)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FilterChip(
                        label: const Text('Özet Tefsir Göster'),
                        selected: _showTefsir,
                        onSelected: (v) => setState(() => _showTefsir = v),
                      ),
                    ),
                  ),
                if (_fetchingSurah) const LinearProgressIndicator(minHeight: 2),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 2),
                  child: Row(
                    children: [
                      Icon(
                        _fetchError == null
                            ? Icons.verified_outlined
                            : Icons.cloud_off_outlined,
                        size: 14,
                        color: _fetchError == null ? primary : Colors.orange,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _fetchingSurah
                              ? '${surah.nameTr} internetten doğrulanıyor…'
                              : 'Kaynak: $_activeSourceLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (_fetchError != null && !_fetchingSurah)
                        TextButton(
                          onPressed: () =>
                              _selectSurah(_selectedSurahNo, forceRefresh: true),
                          child: const Text('Tekrar Dene', style: TextStyle(fontSize: 11)),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: _versesInSurah.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_fetchingSurah) ...[
                                  const CircularProgressIndicator(),
                                  const SizedBox(height: 14),
                                  Text(
                                    '${surah.number}. ${surah.nameTr} (${surah.nameAr})',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${surah.nameTr} internetten doğrulanarak indiriliyor…',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ] else ...[
                                  Icon(
                                    _fetchError != null
                                        ? Icons.cloud_off_outlined
                                        : Icons.menu_book_outlined,
                                    size: 48,
                                    color: primary,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    '${surah.number}. ${surah.nameTr} (${surah.nameAr})',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    _fetchError ??
                                        '${surah.ayahCount} ayet · Başlangıç: Cüz ${surah.startJuz}, Sayfa ${surah.startPage}.\n\nBu sureyi canlı kaynaklardan (alquran.cloud → quran.com v4 → statik CDN) indirip çevrimdışı önbelleğe almak için aşağıdaki butonu kullanın.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                  const SizedBox(height: 14),
                                  FilledButton.icon(
                                    onPressed: () =>
                                        _selectSurah(_selectedSurahNo, forceRefresh: true),
                                    icon: const Icon(Icons.refresh),
                                    label: const Text('Tekrar Dene'),
                                  ),
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    onPressed: () => _selectSurah(1),
                                    icon: const Icon(Icons.auto_stories),
                                    label: const Text('Fatiha Suresi’ne Dön'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                      : _viewMode == _QuranViewMode.mushaf
                          ? _buildMushafView(surah)
                          : _buildStudyView(primary),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _selectedSurahNo > 1
                            ? () => _selectSurah(_selectedSurahNo - 1)
                            : null,
                        icon: const Icon(Icons.chevron_left),
                        label: const Text('Önceki Sure'),
                      ),
                      Text(
                        '${_bookmarks.length} Yer İmi',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      OutlinedButton.icon(
                        onPressed: _selectedSurahNo < 114
                            ? () => _selectSurah(_selectedSurahNo + 1)
                            : null,
                        icon: const Icon(Icons.chevron_right),
                        label: const Text('Sonraki Sure'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildMushafView(SurahMeta surah) {
    final buffer = StringBuffer();
    for (final v in _versesInSurah) {
      buffer.write('${v.arabicUthmani} ﴿${v.ayahNumber}﴾ ');
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
          child: Column(
            children: [
              Text(
                surah.nameAr,
                style: TextStyle(fontSize: _arabicFontSize + 6, fontWeight: FontWeight.w700),
                textDirection: TextDirection.rtl,
              ),
              const Divider(height: 24),
              SelectableText(
                buffer.toString(),
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.justify,
                style: TextStyle(
                  fontSize: _arabicFontSize,
                  height: 2.0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStudyView(Color primary) {
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _versesInSurah.length,
      itemBuilder: (_, idx) {
        final v = _versesInSurah[idx];
        final bm = _bookmarks[v.referenceKey];
        final isHighlighted = _highlightAyahNo == v.ayahNumber;
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: isHighlighted ? primary : Colors.transparent,
              width: isHighlighted ? 2 : 0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        v.referenceKey,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                          color: primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Syf ${v.pageNumber} · Cüz ${v.juzNumber}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Kişisel Not',
                      icon: Icon(
                        bm != null && bm.note.isNotEmpty
                            ? Icons.note_alt
                            : Icons.note_alt_outlined,
                        size: 20,
                      ),
                      onPressed: () => _editAyahNote(v),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Yer İmi',
                      icon: Icon(
                        bm != null ? Icons.bookmark : Icons.bookmark_border,
                        color: bm != null ? primary : null,
                        size: 20,
                      ),
                      onPressed: () => _toggleBookmark(v),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SelectableText(
                  v.arabicUthmani,
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: _arabicFontSize,
                    height: 1.9,
                  ),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  v.turkishMeal,
                  style: const TextStyle(fontSize: 14.5, height: 1.45),
                ),
                if (_showTefsir && v.tefsirShort.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Özet Tefsir: ${v.tefsirShort}',
                      style: const TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic),
                    ),
                  ),
                ],
                if (bm != null && bm.note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Notum: ${bm.note}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
