import 'dart:convert';
import 'package:cryptography/cryptography.dart';

class SurahMeta {
  const SurahMeta({
    required this.number,
    required this.nameTr,
    required this.nameAr,
    required this.ayahCount,
    required this.revelationType,
    required this.startJuz,
    required this.startPage,
  });

  final int number;
  final String nameTr;
  final String nameAr;
  final int ayahCount;
  final String revelationType; // 'Mekki' or 'Medeni'
  final int startJuz;
  final int startPage;

  Map<String, Object?> toMap() => {
        'surah_no': number,
        'name_tr': nameTr,
        'name_ar': nameAr,
        'ayah_count': ayahCount,
        'revelation_type': revelationType,
        'start_juz': startJuz,
        'start_page': startPage,
      };

  static SurahMeta fromMap(Map<String, Object?> row) => SurahMeta(
        number: (row['surah_no'] as num).toInt(),
        nameTr: row['name_tr'] as String,
        nameAr: row['name_ar'] as String,
        ayahCount: (row['ayah_count'] as num).toInt(),
        revelationType: row['revelation_type'] as String,
        startJuz: (row['start_juz'] as num).toInt(),
        startPage: (row['start_page'] as num).toInt(),
      );
}

class QuranVerse {
  const QuranVerse({
    required this.surahNumber,
    required this.ayahNumber,
    required this.pageNumber,
    required this.juzNumber,
    required this.hizbNumber,
    required this.arabicUthmani,
    required this.turkishMeal,
    required this.tefsirShort,
    this.isSajdah = false,
  });

  final int surahNumber;
  final int ayahNumber;
  final int pageNumber;
  final int juzNumber;
  final int hizbNumber;
  final String arabicUthmani;
  final String turkishMeal;
  final String tefsirShort;
  final bool isSajdah;

  String get referenceKey => '$surahNumber:$ayahNumber';

  String get arabicPlain => QuranTextNormalizer.normalizeArabic(arabicUthmani);
  String get turkishNorm => QuranTextNormalizer.normalizeTurkish(turkishMeal);

  Map<String, Object?> toMap() => {
        'surah_no': surahNumber,
        'ayah_no': ayahNumber,
        'page_no': pageNumber,
        'juz_no': juzNumber,
        'hizb_no': hizbNumber,
        'arabic_uthmani': arabicUthmani,
        'arabic_plain': arabicPlain,
        'turkish_meal': turkishMeal,
        'turkish_norm': turkishNorm,
        'tefsir_short': tefsirShort,
        'sajdah': isSajdah ? 1 : 0,
      };

  static QuranVerse fromMap(Map<String, Object?> row) => QuranVerse(
        surahNumber: (row['surah_no'] as num).toInt(),
        ayahNumber: (row['ayah_no'] as num).toInt(),
        pageNumber: (row['page_no'] as num).toInt(),
        juzNumber: (row['juz_no'] as num).toInt(),
        hizbNumber: (row['hizb_no'] as num).toInt(),
        arabicUthmani: row['arabic_uthmani'] as String,
        turkishMeal: row['turkish_meal'] as String,
        tefsirShort: (row['tefsir_short'] as String?) ?? '',
        isSajdah: ((row['sajdah'] as num?)?.toInt() ?? 0) == 1,
      );
}

class QuranBookmark {
  const QuranBookmark({
    this.id,
    required this.surahNumber,
    required this.ayahNumber,
    this.colorHex = 0xFF8B3D5E,
    this.note = '',
    required this.createdAtUtcMs,
  });

  final int? id;
  final int surahNumber;
  final int ayahNumber;
  final int colorHex;
  final String note;
  final int createdAtUtcMs;

  String get referenceKey => '$surahNumber:$ayahNumber';

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'surah_no': surahNumber,
        'ayah_no': ayahNumber,
        'color_hex': colorHex,
        'note': note,
        'created_at_utc': createdAtUtcMs,
      };

  static QuranBookmark fromMap(Map<String, Object?> row) => QuranBookmark(
        id: (row['id'] as num?)?.toInt(),
        surahNumber: (row['surah_no'] as num).toInt(),
        ayahNumber: (row['ayah_no'] as num).toInt(),
        colorHex: (row['color_hex'] as num?)?.toInt() ?? 0xFF8B3D5E,
        note: (row['note'] as String?) ?? '',
        createdAtUtcMs: (row['created_at_utc'] as num?)?.toInt() ?? 0,
      );
}

class QuranReadingState {
  const QuranReadingState({
    required this.lastSurahNumber,
    required this.lastAyahNumber,
    required this.lastPageNumber,
    required this.hatimCount,
    required this.updatedAtUtcMs,
  });

  final int lastSurahNumber;
  final int lastAyahNumber;
  final int lastPageNumber;
  final int hatimCount;
  final int updatedAtUtcMs;

  static QuranReadingState initial() => const QuranReadingState(
        lastSurahNumber: 1,
        lastAyahNumber: 1,
        lastPageNumber: 1,
        hatimCount: 0,
        updatedAtUtcMs: 0,
      );

  Map<String, Object?> toMap() => {
        'id': 1,
        'last_surah_no': lastSurahNumber,
        'last_ayah_no': lastAyahNumber,
        'last_page_no': lastPageNumber,
        'hatim_count': hatimCount,
        'updated_at_utc': updatedAtUtcMs,
      };

  static QuranReadingState fromMap(Map<String, Object?> row) => QuranReadingState(
        lastSurahNumber: (row['last_surah_no'] as num?)?.toInt() ?? 1,
        lastAyahNumber: (row['last_ayah_no'] as num?)?.toInt() ?? 1,
        lastPageNumber: (row['last_page_no'] as num?)?.toInt() ?? 1,
        hatimCount: (row['hatim_count'] as num?)?.toInt() ?? 0,
        updatedAtUtcMs: (row['updated_at_utc'] as num?)?.toInt() ?? 0,
      );
}

/// Normalizes Arabic (diacritics/tashkeel-insensitive) and Turkish text for exact/FTS search.
class QuranTextNormalizer {
  const QuranTextNormalizer._();

  static final RegExp _arabicDiacritics = RegExp(
    r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06DC\u06DF-\u06E8\u06EA-\u06ED\u0640]',
  );
  static final RegExp _multiSpace = RegExp(r'\s+');
  static final RegExp _punctuation = RegExp(r'[^\p{L}\p{N}\s:]', unicode: true);

  static String normalizeArabic(String input) {
    var s = input.replaceAll(_arabicDiacritics, '');
    s = s
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ٱ', 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll('﴾', ' ')
        .replaceAll('﴿', ' ');
    return s.replaceAll(_multiSpace, ' ').trim();
  }

  static String normalizeTurkish(String input) {
    var s = input
        .replaceAll('İ', 'i')
        .replaceAll('I', 'i')
        .toLowerCase();
    s = s
        .replaceAll('ı', 'i')
        .replaceAll('ş', 's')
        .replaceAll('ğ', 'g')
        .replaceAll('ü', 'u')
        .replaceAll('ö', 'o')
        .replaceAll('ç', 'c')
        .replaceAll('â', 'a')
        .replaceAll('î', 'i')
        .replaceAll('û', 'u')
        .replaceAll("'", '')
        .replaceAll('’', '');
    s = s.replaceAll(_punctuation, ' ');
    return s.replaceAll(_multiSpace, ' ').trim();
  }

  static bool containsArabicScript(String input) {
    for (final unit in input.runes) {
      if ((unit >= 0x0600 && unit <= 0x06FF) ||
          (unit >= 0x0750 && unit <= 0x077F) ||
          (unit >= 0x08A0 && unit <= 0x08FF)) {
        return true;
      }
    }
    return false;
  }
}

enum QuranQueryType { reference, surah, juz, page, text }

class ParsedQuranQuery {
  const ParsedQuranQuery({
    required this.type,
    required this.raw,
    this.surahNumber,
    this.ayahNumber,
    this.juzNumber,
    this.pageNumber,
    this.normalizedText = '',
    this.isArabic = false,
  });

  final QuranQueryType type;
  final String raw;
  final int? surahNumber;
  final int? ayahNumber;
  final int? juzNumber;
  final int? pageNumber;
  final String normalizedText;
  final bool isArabic;
}

class QuranQueryParser {
  const QuranQueryParser._();

  static final RegExp _refPattern = RegExp(r'^(\d{1,3})\s*[:/.,-]\s*(\d{1,3})$');
  static final RegExp _juzPattern = RegExp(r'^(?:cuz|juz)\s*(\d{1,2})$');
  static final RegExp _pagePattern = RegExp(r'^(?:sayfa|syf|s\.?|page|p\.?)\s*(\d{1,3})$');
  static final RegExp _onlyNumPattern = RegExp(r'^(\d{1,3})$');
  static final RegExp _surahAndAyahPattern = RegExp(r'^([a-z\s]+?)\s+(\d{1,3})$');

  static ParsedQuranQuery parse(String raw, {required List<SurahMeta> surahs}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const ParsedQuranQuery(
        type: QuranQueryType.text,
        raw: '',
      );
    }

    final refMatch = _refPattern.firstMatch(trimmed);
    if (refMatch != null) {
      final s = int.tryParse(refMatch.group(1)!);
      final a = int.tryParse(refMatch.group(2)!);
      if (s != null && s >= 1 && s <= 114 && a != null && a >= 1) {
        return ParsedQuranQuery(
          type: QuranQueryType.reference,
          raw: trimmed,
          surahNumber: s,
          ayahNumber: a,
        );
      }
    }

    final normTr = QuranTextNormalizer.normalizeTurkish(trimmed);

    final juzMatch = _juzPattern.firstMatch(normTr);
    if (juzMatch != null) {
      final j = int.tryParse(juzMatch.group(1)!);
      if (j != null && j >= 1 && j <= 30) {
        return ParsedQuranQuery(
          type: QuranQueryType.juz,
          raw: trimmed,
          juzNumber: j,
        );
      }
    }

    final pageMatch = _pagePattern.firstMatch(normTr);
    if (pageMatch != null) {
      final p = int.tryParse(pageMatch.group(1)!);
      if (p != null && p >= 1 && p <= 604) {
        return ParsedQuranQuery(
          type: QuranQueryType.page,
          raw: trimmed,
          pageNumber: p,
        );
      }
    }

    final numMatch = _onlyNumPattern.firstMatch(trimmed);
    if (numMatch != null) {
      final n = int.tryParse(numMatch.group(1)!);
      if (n != null && n >= 1 && n <= 114) {
        return ParsedQuranQuery(
          type: QuranQueryType.surah,
          raw: trimmed,
          surahNumber: n,
        );
      }
      if (n != null && n > 114 && n <= 604) {
        return ParsedQuranQuery(
          type: QuranQueryType.page,
          raw: trimmed,
          pageNumber: n,
        );
      }
    }

    final saMatch = _surahAndAyahPattern.firstMatch(normTr);
    if (saMatch != null) {
      final candidateName = saMatch.group(1)!.trim();
      final ayah = int.tryParse(saMatch.group(2)!);
      final found = _findSurahByNormalizedName(candidateName, surahs);
      if (found != null && ayah != null && ayah >= 1 && ayah <= found.ayahCount) {
        return ParsedQuranQuery(
          type: QuranQueryType.reference,
          raw: trimmed,
          surahNumber: found.number,
          ayahNumber: ayah,
        );
      }
    }

    final isArabic = QuranTextNormalizer.containsArabicScript(trimmed);
    if (!isArabic) {
      final cleanSurahName = normTr.replaceAll(RegExp(r'\s+suresi$'), '').trim();
      final found = _findSurahByNormalizedName(cleanSurahName, surahs);
      if (found != null) {
        return ParsedQuranQuery(
          type: QuranQueryType.surah,
          raw: trimmed,
          surahNumber: found.number,
          normalizedText: cleanSurahName,
        );
      }
    }

    return ParsedQuranQuery(
      type: QuranQueryType.text,
      raw: trimmed,
      normalizedText: isArabic
          ? QuranTextNormalizer.normalizeArabic(trimmed)
          : normTr,
      isArabic: isArabic,
    );
  }

  static SurahMeta? _findSurahByNormalizedName(
    String normQuery,
    List<SurahMeta> surahs,
  ) {
    if (normQuery.isEmpty) return null;
    for (final s in surahs) {
      final n = QuranTextNormalizer.normalizeTurkish(s.nameTr);
      if (n == normQuery) return s;
    }
    return null;
  }
}

/// Offline 300 MB+ expansion bundle manifest entry (SHA-256 verified before activation).
class QuranAssetPackageSpec {
  const QuranAssetPackageSpec({
    required this.id,
    required this.title,
    required this.relativePath,
    required this.estimatedSizeMb,
    required this.expectedSha256Hex,
    required this.isBundledInStarterApk,
  });

  final String id;
  final String title;
  final String relativePath;
  final int estimatedSizeMb;
  final String expectedSha256Hex;
  final bool isBundledInStarterApk;
}

class QuranAssetVerifier {
  const QuranAssetVerifier._();

  static final Sha256 _sha256 = Sha256();

  static Future<String> computeSha256Hex(List<int> bytes) async {
    final hash = await _sha256.hash(bytes);
    return hash.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static Future<bool> verifyIntegrity({
    required List<int> bytes,
    required String expectedSha256Hex,
  }) async {
    final cleanExpected = expectedSha256Hex.trim().toLowerCase();
    if (cleanExpected.length != 64) return false;
    final actual = await computeSha256Hex(bytes);
    return actual == cleanExpected;
  }

  /// Validates and parses an imported full-corpus JSON file into [QuranVerse] records.
  /// Supports seamless upgrade from the built-in starter seed to all 6,236 verses.
  static Future<List<QuranVerse>> importVerifiedCorpusJson({
    required String rawJson,
    String? expectedSha256Hex,
  }) async {
    final bytes = utf8.encode(rawJson);
    if (expectedSha256Hex != null && expectedSha256Hex.isNotEmpty) {
      final ok = await verifyIntegrity(
        bytes: bytes,
        expectedSha256Hex: expectedSha256Hex,
      );
      if (!ok) {
        throw const FormatException('SHA-256 bütünlük doğrulaması başarısız.');
      }
    }
    final decoded = jsonDecode(rawJson);
    if (decoded is! List) {
      throw const FormatException('Kur’an korpusu geçerli bir JSON dizisi değil.');
    }
    final verses = <QuranVerse>[];
    for (final item in decoded) {
      if (item is Map<String, dynamic>) {
        final s = (item['surah_no'] as num?)?.toInt();
        final a = (item['ayah_no'] as num?)?.toInt();
        final ar = item['arabic_uthmani'];
        final tr = item['turkish_meal'];
        if (s == null || a == null || ar is! String || tr is! String) continue;
        verses.add(
          QuranVerse(
            surahNumber: s,
            ayahNumber: a,
            pageNumber: (item['page_no'] as num?)?.toInt() ?? 1,
            juzNumber: (item['juz_no'] as num?)?.toInt() ?? 1,
            hizbNumber: (item['hizb_no'] as num?)?.toInt() ?? 1,
            arabicUthmani: ar,
            turkishMeal: tr,
            tefsirShort: (item['tefsir_short'] as String?) ?? '',
            isSajdah: (item['sajdah'] as bool?) ?? false,
          ),
        );
      }
    }
    return verses;
  }
}
