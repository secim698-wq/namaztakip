import 'dart:convert';
import 'quran_models.dart';
import 'quran_seed_data.dart';

/// Canonical single source of truth for 0-based UI indices (`PageView`/`ListView`)
/// and 1-based Islamic Mushaf coordinates (`surahNo`, `ayahNo`, `pageNo`, `juzNo`).
/// Prevents off-by-one navigation bugs and empty-page crashes.
class QuranLocator {
  const QuranLocator._();

  static const int totalSurahs = 114;
  static const int totalAyahsCanonical = 6236;
  static const int totalPages = 604;
  static const int totalJuz = 30;

  static int clampSurah(int surahNo) => surahNo.clamp(1, totalSurahs);
  static int clampPage(int pageNo) => pageNo.clamp(1, totalPages);
  static int clampJuz(int juzNo) => juzNo.clamp(1, totalJuz);

  static int surahNoToIndex(int surahNo) => clampSurah(surahNo) - 1;
  static int indexToSurahNo(int zeroBasedIndex) =>
      clampSurah(zeroBasedIndex + 1);

  static int pageNoToIndex(int pageNo) => clampPage(pageNo) - 1;
  static int indexToPageNo(int zeroBasedIndex) => clampPage(zeroBasedIndex + 1);

  static int juzNoToIndex(int juzNo) => clampJuz(juzNo) - 1;
  static int indexToJuzNo(int zeroBasedIndex) => clampJuz(zeroBasedIndex + 1);

  static SurahMeta surahMeta(
    int surahNo, {
    List<SurahMeta> surahs = QuranSeedData.allSurahs,
  }) {
    final safe = clampSurah(surahNo);
    return surahs[safe - 1];
  }

  static int clampAyah(
    int surahNo,
    int ayahNo, {
    List<SurahMeta> surahs = QuranSeedData.allSurahs,
  }) {
    final meta = surahMeta(surahNo, surahs: surahs);
    return ayahNo.clamp(1, meta.ayahCount);
  }

  /// Resolves the canonical Mushaf surah that owns [pageNo] (1..604).
  static SurahMeta surahForPage(
    int pageNo, {
    List<SurahMeta> surahs = QuranSeedData.allSurahs,
  }) {
    final safePage = clampPage(pageNo);
    SurahMeta chosen = surahs.first;
    for (final s in surahs) {
      if (s.startPage <= safePage) {
        chosen = s;
      } else {
        break;
      }
    }
    return chosen;
  }

  /// Resolves the first surah starting in or owning [juzNo] (1..30).
  static SurahMeta surahForJuz(
    int juzNo, {
    List<SurahMeta> surahs = QuranSeedData.allSurahs,
  }) {
    final safeJuz = clampJuz(juzNo);
    SurahMeta chosen = surahs.first;
    for (final s in surahs) {
      if (s.startJuz == safeJuz) return s;
      if (s.startJuz < safeJuz) chosen = s;
    }
    return chosen;
  }

  /// Finds the exact 0-based `ListView` index for [ayahNo] within [sortedVerses],
  /// returning `0` safely if the ayah isn't in the current filtered slice.
  static int verseListIndex(List<QuranVerse> sortedVerses, int? ayahNo) {
    if (sortedVerses.isEmpty || ayahNo == null) return 0;
    for (int i = 0; i < sortedVerses.length; i++) {
      if (sortedVerses[i].ayahNumber == ayahNo) return i;
    }
    return 0;
  }
}

class QuranIntegrityIssue {
  const QuranIntegrityIssue({
    required this.code,
    required this.reference,
    required this.message,
  });

  final String code;
  final String reference;
  final String message;
}

class QuranIntegrityReport {
  const QuranIntegrityReport({
    required this.surahCount,
    required this.expectedSurahs,
    required this.validVerseCount,
    required this.expectedVerses,
    required this.quarantinedCount,
    required this.duplicateCount,
    required this.isFullCorpus,
    required this.isHealthy,
    required this.validVerses,
    required this.issues,
    required this.juzCovered,
    required this.pagesCovered,
  });

  final int surahCount;
  final int expectedSurahs;
  final int validVerseCount;
  final int expectedVerses;
  final int quarantinedCount;
  final int duplicateCount;
  final bool isFullCorpus;
  final bool isHealthy;
  final List<QuranVerse> validVerses;
  final List<QuranIntegrityIssue> issues;
  final int juzCovered;
  final int pagesCovered;

  double get coveragePercent =>
      expectedVerses == 0 ? 0 : (validVerseCount / expectedVerses) * 100.0;
}

/// Validates Quran metadata (114 surahs), UTF-8 integrity, duplicate/orphan verses,
/// and supports SHA-256 verified self-healing replacement from an offline backup corpus.
class QuranIntegrityService {
  const QuranIntegrityService._();

  static const String _replacementChar = '\uFFFD';

  static QuranIntegrityReport audit({
    required List<SurahMeta> surahs,
    required List<QuranVerse> verses,
  }) {
    final issues = <QuranIntegrityIssue>[];
    final validVerses = <QuranVerse>[];
    final seenRefs = <String>{};
    final surahByNo = <int, SurahMeta>{};
    final juzSet = <int>{};
    final pageSet = <int>{};
    int quarantined = 0;
    int duplicates = 0;

    if (surahs.length != QuranLocator.totalSurahs) {
      issues.add(
        QuranIntegrityIssue(
          code: 'SURAH_COUNT_MISMATCH',
          reference: 'metadata',
          message:
              'Sure sayısı ${surahs.length}; beklenen ${QuranLocator.totalSurahs}.',
        ),
      );
    }

    int metaAyahSum = 0;
    for (int i = 0; i < surahs.length; i++) {
      final s = surahs[i];
      if (s.number != i + 1) {
        issues.add(
          QuranIntegrityIssue(
            code: 'SURAH_INDEX_ORDER',
            reference: '${s.number}',
            message: 'Sure sıra numarası tutarsız (indeks ${i + 1}, sure ${s.number}).',
          ),
        );
      }
      if (s.ayahCount <= 0 || s.startPage < 1 || s.startPage > QuranLocator.totalPages) {
        issues.add(
          QuranIntegrityIssue(
            code: 'SURAH_BOUNDS_INVALID',
            reference: '${s.number}',
            message: '${s.nameTr} sayfa/ayet sınırı geçersiz.',
          ),
        );
      }
      surahByNo[s.number] = s;
      metaAyahSum += s.ayahCount;
    }

    if (metaAyahSum != QuranLocator.totalAyahsCanonical) {
      issues.add(
        QuranIntegrityIssue(
          code: 'META_AYAH_SUM_MISMATCH',
          reference: 'metadata',
          message:
              'Toplam sure ayet sayısı $metaAyahSum; beklenen ${QuranLocator.totalAyahsCanonical}.',
        ),
      );
    }

    for (final v in verses) {
      final meta = surahByNo[v.surahNumber];
      final ref = '${v.surahNumber}:${v.ayahNumber}';
      if (meta == null || v.ayahNumber < 1 || v.ayahNumber > meta.ayahCount) {
        quarantined++;
        issues.add(
          QuranIntegrityIssue(
            code: 'AYAH_OUT_OF_RANGE',
            reference: ref,
            message: 'Ayet sure sınırları dışında, karantinaya alındı.',
          ),
        );
        continue;
      }

      if (v.pageNumber < 1 ||
          v.pageNumber > QuranLocator.totalPages ||
          v.juzNumber < 1 ||
          v.juzNumber > QuranLocator.totalJuz) {
        quarantined++;
        issues.add(
          QuranIntegrityIssue(
            code: 'PAGE_JUZ_OUT_OF_RANGE',
            reference: ref,
            message: 'Sayfa (${v.pageNumber}) veya cüz (${v.juzNumber}) sınırı geçersiz.',
          ),
        );
        continue;
      }

      if (seenRefs.contains(ref)) {
        duplicates++;
        issues.add(
          QuranIntegrityIssue(
            code: 'DUPLICATE_VERSE',
            reference: ref,
            message: 'Yinelenen ayet kaydı temizlendi.',
          ),
        );
        continue;
      }

      final arClean = v.arabicUthmani.trim();
      final trClean = v.turkishMeal.trim();
      if (arClean.isEmpty ||
          trClean.isEmpty ||
          arClean.contains(_replacementChar) ||
          trClean.contains(_replacementChar)) {
        quarantined++;
        issues.add(
          QuranIntegrityIssue(
            code: 'UTF8_OR_EMPTY_TEXT',
            reference: ref,
            message: 'Boş veya bozuk UTF-8 karakteri içeren ayet izole edildi.',
          ),
        );
        continue;
      }

      seenRefs.add(ref);
      juzSet.add(v.juzNumber);
      pageSet.add(v.pageNumber);
      validVerses.add(v);
    }

    validVerses.sort((a, b) {
      final sCmp = a.surahNumber.compareTo(b.surahNumber);
      return sCmp != 0 ? sCmp : a.ayahNumber.compareTo(b.ayahNumber);
    });

    final isFull = validVerses.length == QuranLocator.totalAyahsCanonical &&
        juzSet.length == QuranLocator.totalJuz &&
        pageSet.length == QuranLocator.totalPages;

    return QuranIntegrityReport(
      surahCount: surahs.length,
      expectedSurahs: QuranLocator.totalSurahs,
      validVerseCount: validVerses.length,
      expectedVerses: QuranLocator.totalAyahsCanonical,
      quarantinedCount: quarantined,
      duplicateCount: duplicates,
      isFullCorpus: isFull,
      isHealthy: surahs.length == QuranLocator.totalSurahs &&
          quarantined == 0 &&
          duplicates == 0 &&
          validVerses.isNotEmpty,
      validVerses: validVerses,
      issues: issues,
      juzCovered: juzSet.length,
      pagesCovered: pageSet.length,
    );
  }

  /// Self-healing importer: verifies SHA-256 checksum (if provided), parses corpus JSON,
  /// audits every verse, and returns only verified canonical records.
  static Future<QuranIntegrityReport> healFromVerifiedCorpusJson({
    required String rawJson,
    String? expectedSha256Hex,
    List<SurahMeta> surahs = QuranSeedData.allSurahs,
  }) async {
    final parsed = await QuranAssetVerifier.importVerifiedCorpusJson(
      rawJson: rawJson,
      expectedSha256Hex: expectedSha256Hex,
    );
    return audit(surahs: surahs, verses: parsed);
  }

  static Future<String> computeTextSha256Hex(String text) =>
      QuranAssetVerifier.computeSha256Hex(utf8.encode(text));
}
