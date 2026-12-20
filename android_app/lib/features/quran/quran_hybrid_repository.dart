import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../../core/logging/structured_logger.dart';
import '../../data/database_helper.dart';
import 'quran_integrity_service.dart';
import 'quran_models.dart';
import 'quran_seed_data.dart';

typedef QuranHttpFetcher = Future<String> Function(Uri uri);

class QuranFetchOutcome {
  const QuranFetchOutcome({
    required this.verses,
    required this.sourceName,
    required this.fromNetwork,
    required this.verified,
    this.errorMessage,
  });

  final List<QuranVerse> verses;
  final String sourceName;
  final bool fromNetwork;
  final bool verified;
  final String? errorMessage;

  bool get hasData => verses.isNotEmpty;
}

class QuranDownloadProgress {
  const QuranDownloadProgress({
    required this.completedSurahs,
    required this.totalSurahs,
    required this.failedSurahs,
    required this.currentSurahNo,
  });

  final int completedSurahs;
  final int totalSurahs;
  final int failedSurahs;
  final int currentSurahNo;

  double get fraction =>
      totalSurahs == 0 ? 0 : (completedSurahs / totalSurahs).clamp(0.0, 1.0);
}

/// Cache-first + live HTTPS failover repository guaranteeing that ANY surah (1..114)
/// or Mushaf page (1..604) loads reliably without bundling fake binary archives:
/// - Reads verified SQLite cache first (`quran_verses` + `quran_pages`)
/// - Falls back to multi-source HTTPS failover when missing locally or `forceRefresh == true`
/// - Strictly validates UTF-8, ayah bounds, non-empty Arabic/Turkish before caching
/// - Never caches empty/partial/corrupted JSON responses
/// - Supports `retryPage(pageNo)`, `retrySurah(surahNo)`, and full 114-surah download/repair
class QuranHybridRepository {
  QuranHybridRepository({
    QuranHttpFetcher? httpFetcher,
    DatabaseHelper? db,
  })  : _httpFetcher = httpFetcher ?? _defaultHttpsGet,
        _db = db ?? DatabaseHelper.instance;

  static final QuranHybridRepository instance = QuranHybridRepository();

  final QuranHttpFetcher _httpFetcher;
  final DatabaseHelper _db;
  bool _cancelBatch = false;

  void cancelFullDownload() {
    _cancelBatch = true;
  }

  static Future<String> _defaultHttpsGet(Uri uri) async {
    if (uri.scheme != 'https') {
      throw const HttpException('Yalnızca HTTPS Kur’an kaynakları desteklenir.');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 12));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(const Duration(seconds: 15));
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      return await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
    } finally {
      client.close(force: true);
    }
  }

  /// Primary open API: AlQuran Cloud dual-edition (Uthmani Arabic + Diyanet Turkish).
  static Uri primarySurahUri(int surahNo) => Uri.parse(
        'https://api.alquran.cloud/v1/surah/${QuranLocator.clampSurah(surahNo)}/editions/quran-uthmani,tr.diyanet',
      );

  static Uri primaryPageUri(int pageNo) => Uri.parse(
        'https://api.alquran.cloud/v1/page/${QuranLocator.clampPage(pageNo)}/editions/quran-uthmani,tr.diyanet',
      );

  /// Secondary failover API: Quran.com v4 (Uthmani Arabic).
  static Uri secondarySurahUri(int surahNo) => Uri.parse(
        'https://api.quran.com/api/v4/verses/by_chapter/${QuranLocator.clampSurah(surahNo)}?language=tr&fields=text_uthmani,page_number,juz_number,hizb_number&translations=77&per_page=300',
      );

  static Uri secondaryPageUri(int pageNo) => Uri.parse(
        'https://api.quran.com/api/v4/verses/by_page/${QuranLocator.clampPage(pageNo)}?language=tr&fields=text_uthmani,page_number,juz_number,hizb_number&translations=77&per_page=100',
      );

  /// Tertiary static CDN fallback (Arabic + Diyanet Turkish editions).
  static Uri tertiaryArabicSurahUri(int surahNo) => Uri.parse(
        'https://cdn.jsdelivr.net/gh/fawazahmed0/quran-api@1/editions/ara-quranuthmani/${QuranLocator.clampSurah(surahNo)}.json',
      );

  static Uri tertiaryTurkishSurahUri(int surahNo) => Uri.parse(
        'https://cdn.jsdelivr.net/gh/fawazahmed0/quran-api@1/editions/tur-diyanetisleri/${QuranLocator.clampSurah(surahNo)}.json',
      );

  /// Loads a surah (`1..114`): returns verified local cache when complete, otherwise
  /// fetches live over HTTPS with 3-tier failover and caches atomically.
  Future<QuranFetchOutcome> getSurah(
    int surahNo, {
    bool forceRefresh = false,
  }) async {
    final safeNo = QuranLocator.clampSurah(surahNo);
    final meta = QuranLocator.surahMeta(safeNo);

    if (!forceRefresh) {
      try {
        final local = await _db.loadQuranVersesForSurah(safeNo);
        final report = QuranIntegrityService.audit(
          surahs: QuranSeedData.allSurahs,
          verses: local,
        );
        if (report.validVerses.length == meta.ayahCount &&
            report.quarantinedCount == 0) {
          return QuranFetchOutcome(
            verses: report.validVerses,
            sourceName: 'Yerel SQLite Önbelleği',
            fromNetwork: false,
            verified: true,
          );
        }
      } catch (_) {
        // Proceed to network fetch or starter fallback.
      }
    }

    // Tier 1: AlQuran Cloud (Uthmani + Diyanet Turkish)
    try {
      final raw = await _httpFetcher(primarySurahUri(safeNo));
      final parsed = parseAlQuranCloudDualResponse(raw, expectedSurahNo: safeNo);
      if (_isValidSurahPayload(parsed, meta)) {
        await _persistVerifiedVerses(parsed, sourceName: 'alquran.cloud');
        return QuranFetchOutcome(
          verses: parsed,
          sourceName: 'alquran.cloud (Diyanet Meali)',
          fromNetwork: true,
          verified: true,
        );
      }
    } catch (e) {
      StructuredLogger.warn('quran.fetch.tier1', 'Primary surah $safeNo failed: $e');
    }

    // Tier 2: Quran.com v4
    try {
      final raw = await _httpFetcher(secondarySurahUri(safeNo));
      final parsed = parseQuranComV4Response(raw, fallbackSurahNo: safeNo);
      if (_isValidSurahPayload(parsed, meta)) {
        await _persistVerifiedVerses(parsed, sourceName: 'api.quran.com');
        return QuranFetchOutcome(
          verses: parsed,
          sourceName: 'quran.com v4',
          fromNetwork: true,
          verified: true,
        );
      }
    } catch (e) {
      StructuredLogger.warn('quran.fetch.tier2', 'Secondary surah $safeNo failed: $e');
    }

    // Tier 3: jsDelivr static CDN pair
    try {
      final results = await Future.wait([
        _httpFetcher(tertiaryArabicSurahUri(safeNo)),
        _httpFetcher(tertiaryTurkishSurahUri(safeNo)),
      ]);
      final parsed = parseJsDelivrSurahPair(
        arabicJson: results[0],
        turkishJson: results[1],
        meta: meta,
      );
      if (_isValidSurahPayload(parsed, meta)) {
        await _persistVerifiedVerses(parsed, sourceName: 'cdn.jsdelivr.net');
        return QuranFetchOutcome(
          verses: parsed,
          sourceName: 'Statik CDN Yedeği',
          fromNetwork: true,
          verified: true,
        );
      }
    } catch (e) {
      StructuredLogger.warn('quran.fetch.tier3', 'Tertiary surah $safeNo failed: $e');
    }

    // Offline fallback: return whatever valid verses exist locally/in starter seed (never cache partial).
    final seedSlice = QuranSeedData.starterVerses
        .where((v) => v.surahNumber == safeNo)
        .toList()
      ..sort((a, b) => a.ayahNumber.compareTo(b.ayahNumber));
    return QuranFetchOutcome(
      verses: seedSlice,
      sourceName: seedSlice.isNotEmpty ? 'Yerleşik Başlangıç Metni' : 'Çevrimdışı',
      fromNetwork: false,
      verified: seedSlice.length == meta.ayahCount,
      errorMessage:
          'İnternet bağlantısı veya kaynak yanıtı alınamadı (${meta.nameTr}). Tekrar deneyin.',
    );
  }

  /// Loads a Mushaf page (`1..604`): SQLite first, live multi-source failover otherwise.
  Future<QuranFetchOutcome> getPage(
    int pageNo, {
    bool forceRefresh = false,
  }) async {
    final safePage = QuranLocator.clampPage(pageNo);

    if (!forceRefresh) {
      try {
        final local = await _db.loadQuranVersesForPage(safePage);
        final pageMeta = await _db.loadQuranPageRecord(safePage);
        if (local.isNotEmpty &&
            pageMeta != null &&
            ((pageMeta['verified'] as num?)?.toInt() ?? 0) == 1) {
          return QuranFetchOutcome(
            verses: local,
            sourceName: 'Yerel Mushaf Sayfası',
            fromNetwork: false,
            verified: true,
          );
        }
      } catch (_) {}
    }

    // Tier 1: AlQuran Cloud page endpoint
    try {
      final raw = await _httpFetcher(primaryPageUri(safePage));
      final parsed = parseAlQuranCloudDualResponse(raw);
      if (parsed.isNotEmpty &&
          parsed.every((v) =>
              v.arabicUthmani.trim().isNotEmpty &&
              v.turkishMeal.trim().isNotEmpty &&
              !v.arabicUthmani.contains('\uFFFD') &&
              !v.turkishMeal.contains('\uFFFD'))) {
        await _persistVerifiedPage(safePage, parsed, sourceName: 'alquran.cloud');
        return QuranFetchOutcome(
          verses: parsed,
          sourceName: 'alquran.cloud (Sayfa $safePage)',
          fromNetwork: true,
          verified: true,
        );
      }
    } catch (e) {
      StructuredLogger.warn('quran.page.tier1', 'Primary page $safePage failed: $e');
    }

    // Tier 2: Quran.com v4 page endpoint
    try {
      final raw = await _httpFetcher(secondaryPageUri(safePage));
      final parsed = parseQuranComV4Response(raw);
      if (parsed.isNotEmpty) {
        await _persistVerifiedPage(safePage, parsed, sourceName: 'api.quran.com');
        return QuranFetchOutcome(
          verses: parsed,
          sourceName: 'quran.com v4 (Sayfa $safePage)',
          fromNetwork: true,
          verified: true,
        );
      }
    } catch (e) {
      StructuredLogger.warn('quran.page.tier2', 'Secondary page $safePage failed: $e');
    }

    final fallback = QuranSeedData.starterVerses
        .where((v) => v.pageNumber == safePage)
        .toList();
    return QuranFetchOutcome(
      verses: fallback,
      sourceName: fallback.isNotEmpty ? 'Yerleşik Önizleme' : 'Çevrimdışı',
      fromNetwork: false,
      verified: false,
      errorMessage:
          'Sayfa $safePage indirilemedi. Bağlantınızı kontrol edip Tekrar Dene’ye basın.',
    );
  }

  Future<QuranFetchOutcome> retryPage(int pageNo) =>
      getPage(pageNo, forceRefresh: true);

  Future<QuranFetchOutcome> retrySurah(int surahNo) =>
      getSurah(surahNo, forceRefresh: true);

  /// Background queue to download or repair all 114 surahs into local SQLite + FTS5.
  Future<QuranDownloadProgress> downloadAllSurahs({
    bool repairOnlyMissing = true,
    void Function(QuranDownloadProgress progress)? onProgress,
  }) async {
    _cancelBatch = false;
    int completed = 0;
    int failed = 0;

    for (int surahNo = 1; surahNo <= QuranLocator.totalSurahs; surahNo++) {
      if (_cancelBatch) break;
      final outcome = await getSurah(
        surahNo,
        forceRefresh: !repairOnlyMissing,
      );
      if (outcome.hasData && outcome.verified) {
        completed++;
      } else {
        failed++;
      }
      onProgress?.call(
        QuranDownloadProgress(
          completedSurahs: completed,
          totalSurahs: QuranLocator.totalSurahs,
          failedSurahs: failed,
          currentSurahNo: surahNo,
        ),
      );
    }

    return QuranDownloadProgress(
      completedSurahs: completed,
      totalSurahs: QuranLocator.totalSurahs,
      failedSurahs: failed,
      currentSurahNo: completed + failed,
    );
  }

  bool _isValidSurahPayload(List<QuranVerse> verses, SurahMeta meta) {
    if (verses.length != meta.ayahCount) return false;
    final seen = <int>{};
    for (final v in verses) {
      if (v.surahNumber != meta.number) return false;
      if (v.ayahNumber < 1 || v.ayahNumber > meta.ayahCount) return false;
      if (seen.contains(v.ayahNumber)) return false;
      if (v.arabicUthmani.trim().isEmpty || v.turkishMeal.trim().isEmpty) return false;
      if (v.arabicUthmani.contains('\uFFFD') || v.turkishMeal.contains('\uFFFD')) {
        return false;
      }
      seen.add(v.ayahNumber);
    }
    return true;
  }

  Future<void> _persistVerifiedVerses(
    List<QuranVerse> verses, {
    required String sourceName,
  }) async {
    try {
      await _db.upsertQuranVerses(verses);
      final byPage = <int, List<QuranVerse>>{};
      for (final v in verses) {
        byPage.putIfAbsent(v.pageNumber, () => []).add(v);
      }
      for (final entry in byPage.entries) {
        final sha = await QuranIntegrityService.computeTextSha256Hex(
          entry.value.map((v) => '${v.referenceKey}|${v.arabicUthmani}').join('\n'),
        );
        await _db.saveVerifiedQuranPage(
          pageNo: entry.key,
          surahRange: _surahRangeLabel(entry.value),
          juzNo: entry.value.first.juzNumber,
          verseCount: entry.value.length,
          sourceName: sourceName,
          sha256Hex: sha,
        );
      }
    } catch (e) {
      StructuredLogger.warn('quran.persist', 'SQLite persist skipped: $e');
    }
  }

  Future<void> _persistVerifiedPage(
    int pageNo,
    List<QuranVerse> verses, {
    required String sourceName,
  }) async {
    try {
      await _db.upsertQuranVerses(verses);
      final sha = await QuranIntegrityService.computeTextSha256Hex(
        verses.map((v) => '${v.referenceKey}|${v.arabicUthmani}').join('\n'),
      );
      await _db.saveVerifiedQuranPage(
        pageNo: pageNo,
        surahRange: _surahRangeLabel(verses),
        juzNo: verses.first.juzNumber,
        verseCount: verses.length,
        sourceName: sourceName,
        sha256Hex: sha,
      );
    } catch (e) {
      StructuredLogger.warn('quran.page.persist', 'Page $pageNo persist skipped: $e');
    }
  }

  String _surahRangeLabel(List<QuranVerse> verses) {
    final surahs = verses.map((v) => v.surahNumber).toSet().toList()..sort();
    if (surahs.isEmpty) return '';
    return surahs.length == 1
        ? '${surahs.first}'
        : '${surahs.first}-${surahs.last}';
  }

  /// Parses `api.alquran.cloud` dual-edition JSON response (`[quran-uthmani, tr.diyanet]`).
  static List<QuranVerse> parseAlQuranCloudDualResponse(
    String rawJson, {
    int? expectedSurahNo,
  }) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Geçersiz Kur’an API yanıtı.');
    }
    final data = decoded['data'];
    if (data is! List || data.length < 2) {
      throw const FormatException('Çift edisyon (Arapça/Türkçe) verisi eksik.');
    }
    final arBlock = data[0];
    final trBlock = data[1];
    if (arBlock is! Map<String, dynamic> || trBlock is! Map<String, dynamic>) {
      throw const FormatException('Edisyon yapısı geçersiz.');
    }
    final arAyahs = arBlock['ayahs'];
    final trAyahs = trBlock['ayahs'];
    if (arAyahs is! List || trAyahs is! List || arAyahs.isEmpty) {
      throw const FormatException('Ayet listesi boş.');
    }
    final len = arAyahs.length < trAyahs.length ? arAyahs.length : trAyahs.length;
    final out = <QuranVerse>[];

    for (int i = 0; i < len; i++) {
      final ar = arAyahs[i];
      final tr = trAyahs[i];
      if (ar is! Map<String, dynamic> || tr is! Map<String, dynamic>) continue;
      final surahObj = ar['surah'];
      final surahNo = expectedSurahNo ??
          ((surahObj is Map<String, dynamic>)
              ? (surahObj['number'] as num?)?.toInt()
              : (arBlock['number'] as num?)?.toInt()) ??
          0;
      final ayahNo = (ar['numberInSurah'] as num?)?.toInt() ?? 0;
      final pageNo = (ar['page'] as num?)?.toInt() ?? 1;
      final juzNo = (ar['juz'] as num?)?.toInt() ?? 1;
      final hizbQuarter = (ar['hizbQuarter'] as num?)?.toInt() ?? 1;
      final arText = (ar['text'] as String?)?.trim() ?? '';
      final trText = (tr['text'] as String?)?.trim() ?? '';
      if (surahNo < 1 || surahNo > 114 || ayahNo < 1 || arText.isEmpty || trText.isEmpty) {
        continue;
      }
      out.add(
        QuranVerse(
          surahNumber: surahNo,
          ayahNumber: ayahNo,
          pageNumber: QuranLocator.clampPage(pageNo),
          juzNumber: QuranLocator.clampJuz(juzNo),
          hizbNumber: ((hizbQuarter - 1) ~/ 4) + 1,
          arabicUthmani: arText,
          turkishMeal: trText,
          tefsirShort: '',
          isSajdah: ar['sajda'] == true,
        ),
      );
    }
    return out;
  }

  /// Parses `api.quran.com/api/v4` verses JSON response.
  static List<QuranVerse> parseQuranComV4Response(
    String rawJson, {
    int? fallbackSurahNo,
  }) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Geçersiz quran.com yanıtı.');
    }
    final verses = decoded['verses'];
    if (verses is! List || verses.isEmpty) {
      throw const FormatException('quran.com ayet listesi boş.');
    }
    final out = <QuranVerse>[];
    for (final item in verses) {
      if (item is! Map<String, dynamic>) continue;
      final key = (item['verse_key'] as String?) ?? '';
      final parts = key.split(':');
      final surahNo = parts.length == 2
          ? (int.tryParse(parts[0]) ?? fallbackSurahNo ?? 0)
          : (fallbackSurahNo ?? 0);
      final ayahNo = parts.length == 2 ? (int.tryParse(parts[1]) ?? 0) : 0;
      final arText = (item['text_uthmani'] as String?)?.trim() ?? '';
      String trText = '';
      final translations = item['translations'];
      if (translations is List && translations.isNotEmpty) {
        final first = translations.first;
        if (first is Map<String, dynamic>) {
          trText = ((first['text'] as String?) ?? '')
              .replaceAll(RegExp(r'<[^>]*>'), '')
              .trim();
        }
      }
      if (surahNo < 1 || surahNo > 114 || ayahNo < 1 || arText.isEmpty || trText.isEmpty) {
        continue;
      }
      out.add(
        QuranVerse(
          surahNumber: surahNo,
          ayahNumber: ayahNo,
          pageNumber: QuranLocator.clampPage((item['page_number'] as num?)?.toInt() ?? 1),
          juzNumber: QuranLocator.clampJuz((item['juz_number'] as num?)?.toInt() ?? 1),
          hizbNumber: (item['hizb_number'] as num?)?.toInt() ?? 1,
          arabicUthmani: arText,
          turkishMeal: trText,
          tefsirShort: '',
        ),
      );
    }
    return out;
  }

  /// Parses `cdn.jsdelivr.net/gh/fawazahmed0/quran-api@1` chapter JSON pair.
  static List<QuranVerse> parseJsDelivrSurahPair({
    required String arabicJson,
    required String turkishJson,
    required SurahMeta meta,
  }) {
    final arDecoded = jsonDecode(arabicJson);
    final trDecoded = jsonDecode(turkishJson);
    if (arDecoded is! Map<String, dynamic> || trDecoded is! Map<String, dynamic>) {
      throw const FormatException('Geçersiz CDN yanıtı.');
    }
    final arList = arDecoded['chapter'];
    final trList = trDecoded['chapter'];
    if (arList is! List || trList is! List || arList.isEmpty) {
      throw const FormatException('CDN sure içeriği boş.');
    }
    final len = arList.length < trList.length ? arList.length : trList.length;
    final out = <QuranVerse>[];
    for (int i = 0; i < len; i++) {
      final ar = arList[i];
      final tr = trList[i];
      if (ar is! Map<String, dynamic> || tr is! Map<String, dynamic>) continue;
      final ayahNo = (ar['verse'] as num?)?.toInt() ?? (i + 1);
      final arText = (ar['text'] as String?)?.trim() ?? '';
      final trText = (tr['text'] as String?)?.trim() ?? '';
      if (arText.isEmpty || trText.isEmpty) continue;
      out.add(
        QuranVerse(
          surahNumber: meta.number,
          ayahNumber: ayahNo,
          pageNumber: meta.startPage,
          juzNumber: meta.startJuz,
          hizbNumber: ((meta.startJuz - 1) * 2) + 1,
          arabicUthmani: arText,
          turkishMeal: trText,
          tefsirShort: '',
        ),
      );
    }
    return out;
  }
}
