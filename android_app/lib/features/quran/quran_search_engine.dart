import 'quran_models.dart';
import 'quran_seed_data.dart';

class QuranSearchHit {
  const QuranSearchHit({
    required this.surah,
    this.verse,
    required this.matchLabel,
    required this.score,
  });

  final SurahMeta surah;
  final QuranVerse? verse;
  final String matchLabel;
  final int score;

  int get targetSurah => surah.number;
  int get targetAyah => verse?.ayahNumber ?? 1;
  int get targetPage => verse?.pageNumber ?? surah.startPage;
  int get targetJuz => verse?.juzNumber ?? surah.startJuz;
}

/// Pure-Dart + optional SQLite FTS5 hybrid search engine supporting:
/// - Exact references: `2:255`, `18:10`, `Bakara 255`
/// - Surah name/number: `Yasin`, `İhlas`, `112`
/// - Juz/page jumps: `cüz 30`, `sayfa 582`
/// - Diacritic-insensitive Arabic search
/// - Turkish character-tolerant meal & tefsir search
class QuranSearchEngine {
  QuranSearchEngine({
    List<SurahMeta>? surahs,
    List<QuranVerse>? verses,
  })  : _surahs = surahs ?? QuranSeedData.allSurahs,
        _verses = verses ?? QuranSeedData.starterVerses {
    _surahByNo = {for (final s in _surahs) s.number: s};
    _verseByRef = {for (final v in _verses) v.referenceKey: v};
  }

  final List<SurahMeta> _surahs;
  final List<QuranVerse> _verses;
  late final Map<int, SurahMeta> _surahByNo;
  late final Map<String, QuranVerse> _verseByRef;

  List<SurahMeta> get surahs => _surahs;
  List<QuranVerse> get verses => _verses;

  SurahMeta? surahByNumber(int number) => _surahByNo[number];

  List<QuranVerse> versesForSurah(int surahNumber) {
    final out = _verses.where((v) => v.surahNumber == surahNumber).toList()
      ..sort((a, b) => a.ayahNumber.compareTo(b.ayahNumber));
    return out;
  }

  List<QuranSearchHit> search(String rawQuery, {int limit = 40}) {
    final parsed = QuranQueryParser.parse(rawQuery, surahs: _surahs);
    final hits = <QuranSearchHit>[];

    switch (parsed.type) {
      case QuranQueryType.reference:
        final s = _surahByNo[parsed.surahNumber];
        if (s != null && parsed.ayahNumber != null) {
          final v = _verseByRef['${s.number}:${parsed.ayahNumber}'];
          hits.add(
            QuranSearchHit(
              surah: s,
              verse: v,
              matchLabel: v != null
                  ? 'Tam Ayet (${s.number}:${v.ayahNumber})'
                  : 'Sure Referansı (${s.number}:${parsed.ayahNumber})',
              score: 1000,
            ),
          );
        }
        return hits;

      case QuranQueryType.surah:
        final s = _surahByNo[parsed.surahNumber];
        if (s != null) {
          final firstVerse = _verseByRef['${s.number}:1'];
          hits.add(
            QuranSearchHit(
              surah: s,
              verse: firstVerse,
              matchLabel: 'Sure Eşleşmesi (${s.nameTr})',
              score: 950,
            ),
          );
        }
        return hits;

      case QuranQueryType.juz:
        for (final s in _surahs) {
          if (s.startJuz == parsed.juzNumber) {
            hits.add(
              QuranSearchHit(
                surah: s,
                verse: _verseByRef['${s.number}:1'],
                matchLabel: 'Cüz ${parsed.juzNumber}',
                score: 900 - s.number,
              ),
            );
          }
        }
        return hits.take(limit).toList();

      case QuranQueryType.page:
        final p = parsed.pageNumber!;
        for (final v in _verses) {
          if (v.pageNumber == p) {
            final s = _surahByNo[v.surahNumber]!;
            hits.add(
              QuranSearchHit(
                surah: s,
                verse: v,
                matchLabel: 'Sayfa $p',
                score: 920 - v.ayahNumber,
              ),
            );
          }
        }
        if (hits.isEmpty) {
          // Find the nearest surah starting at or before requested Mushaf page.
          SurahMeta? nearest;
          for (final s in _surahs) {
            if (s.startPage <= p) {
              nearest = s;
            } else {
              break;
            }
          }
          if (nearest != null) {
            hits.add(
              QuranSearchHit(
                surah: nearest,
                matchLabel: 'Sayfa $p (${nearest.nameTr})',
                score: 850,
              ),
            );
          }
        }
        return hits.take(limit).toList();

      case QuranQueryType.text:
        if (parsed.normalizedText.isEmpty) return hits;
        final needle = parsed.normalizedText;
        final tokens = needle.split(' ').where((t) => t.isNotEmpty).toList();

        if (!parsed.isArabic) {
          for (final s in _surahs) {
            final sNorm = QuranTextNormalizer.normalizeTurkish(s.nameTr);
            if (sNorm.contains(needle)) {
              hits.add(
                QuranSearchHit(
                  surah: s,
                  verse: _verseByRef['${s.number}:1'],
                  matchLabel: 'Sure Adı',
                  score: sNorm.startsWith(needle) ? 880 : 800,
                ),
              );
            }
          }
        }

        for (final v in _verses) {
          final s = _surahByNo[v.surahNumber];
          if (s == null) continue;
          if (parsed.isArabic) {
            final hay = v.arabicPlain;
            if (hay.contains(needle)) {
              hits.add(
                QuranSearchHit(
                  surah: s,
                  verse: v,
                  matchLabel: 'Arapça Metin',
                  score: 760,
                ),
              );
            }
          } else {
            final mealNorm = v.turkishNorm;
            final tefsirNorm = QuranTextNormalizer.normalizeTurkish(v.tefsirShort);
            final allInMeal = tokens.every((t) => mealNorm.contains(t));
            final allInBoth = tokens.every(
              (t) => mealNorm.contains(t) || tefsirNorm.contains(t),
            );
            if (allInMeal) {
              hits.add(
                QuranSearchHit(
                  surah: s,
                  verse: v,
                  matchLabel: 'Türkçe Meal',
                  score: mealNorm.contains(needle) ? 740 : 690,
                ),
              );
            } else if (allInBoth) {
              hits.add(
                QuranSearchHit(
                  surah: s,
                  verse: v,
                  matchLabel: 'Tefsir / Meal',
                  score: 620,
                ),
              );
            }
          }
        }

        hits.sort((a, b) => b.score.compareTo(a.score));
        return hits.take(limit).toList();
    }
  }
}
