import 'dart:convert';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaza_namazi_takip/features/games/game_models.dart';
import 'package:kaza_namazi_takip/features/library/library_catalog_service.dart';
import 'package:kaza_namazi_takip/features/library/library_models.dart';
import 'package:kaza_namazi_takip/features/prayer/mersin_daily_prayer_refresh_service.dart';
import 'package:kaza_namazi_takip/features/prayer/mersin_live_clock_controller.dart';
import 'package:kaza_namazi_takip/features/prayer/solar_calculation_service.dart';
import 'package:kaza_namazi_takip/features/quran/quran_integrity_service.dart';
import 'package:kaza_namazi_takip/features/quran/quran_models.dart';
import 'package:kaza_namazi_takip/features/quran/quran_seed_data.dart';
import 'package:kaza_namazi_takip/services/mersin_prayer_times_service.dart';

class _MemPrayerStore implements PrayerTimesKeyValueStore {
  final Map<String, String> _map = {};
  @override
  Future<String?> read(String key) async => _map[key];
  @override
  Future<void> write(String key, String value) async {
    _map[key] = value;
  }
}

void main() {
  group('QuranLocator & QuranIntegrityService (114 Surahs)', () {
    test('maps every single 1..114 surah, 1..604 page, and 1..30 juz without off-by-one', () {
      for (int s = 1; s <= 114; s++) {
        final idx = QuranLocator.surahNoToIndex(s);
        expect(idx, equals(s - 1));
        expect(QuranLocator.indexToSurahNo(idx), equals(s));
        final meta = QuranLocator.surahMeta(s);
        expect(meta.number, equals(s));
        expect(meta.ayahCount, greaterThan(0));
        expect(QuranLocator.clampAyah(s, 0), equals(1));
        expect(QuranLocator.clampAyah(s, 999), equals(meta.ayahCount));
      }
      for (int p = 1; p <= 604; p++) {
        expect(QuranLocator.indexToPageNo(QuranLocator.pageNoToIndex(p)), equals(p));
        final owner = QuranLocator.surahForPage(p);
        expect(owner.number, inInclusiveRange(1, 114));
      }
      for (int j = 1; j <= 30; j++) {
        expect(QuranLocator.indexToJuzNo(QuranLocator.juzNoToIndex(j)), equals(j));
        final owner = QuranLocator.surahForJuz(j);
        expect(owner.number, inInclusiveRange(1, 114));
      }
    });

    test('audits starter seed cleanly and quarantines corrupt/duplicate/out-of-range rows', () {
      final cleanReport = QuranIntegrityService.audit(
        surahs: QuranSeedData.allSurahs,
        verses: QuranSeedData.starterVerses,
      );
      expect(cleanReport.surahCount, equals(114));
      expect(cleanReport.quarantinedCount, equals(0));
      expect(cleanReport.duplicateCount, equals(0));
      expect(cleanReport.isHealthy, isTrue);

      final corruptVerses = [
        ...QuranSeedData.starterVerses,
        QuranSeedData.starterVerses.first, // duplicate
        const QuranVerse(
          surahNumber: 1,
          ayahNumber: 99, // out of range
          pageNumber: 1,
          juzNumber: 1,
          hizbNumber: 1,
          arabicUthmani: 'test',
          turkishMeal: 'test',
          tefsirShort: '',
        ),
        const QuranVerse(
          surahNumber: 2,
          ayahNumber: 1,
          pageNumber: 2,
          juzNumber: 1,
          hizbNumber: 1,
          arabicUthmani: 'bad\uFFFDutf8',
          turkishMeal: 'ok',
          tefsirShort: '',
        ),
      ];
      final dirtyReport = QuranIntegrityService.audit(
        surahs: QuranSeedData.allSurahs,
        verses: corruptVerses,
      );
      expect(dirtyReport.duplicateCount, equals(1));
      expect(dirtyReport.quarantinedCount, equals(2));
      expect(dirtyReport.validVerseCount, equals(QuranSeedData.starterVerses.length));
    });
  });

  group('MersinLiveClockController (00:01 Rollover & Districts)', () {
    test('triggers day rollover strictly on Europe/Istanbul midnight boundary', () async {
      final store = _MemPrayerStore();
      int apiCalls = 0;
      DateTime fakeUtc = DateTime.utc(2026, 12, 19, 20, 59, 55); // 23:59:55 TR

      final refreshService = MersinDailyPrayerRefreshService(
        store: store,
        nowProvider: () => fakeUtc,
        httpFetcher: (_) async {
          apiCalls++;
          final times = SolarCalculationService.calculateMersinTimes(
            anyDateInMersin: fakeUtc,
          );
          String f(MersinPrayerSlot s) => '${times[s]!.formatted} (+03)';
          return (
            body: jsonEncode({
              'data': {
                'timings': {
                  'Fajr': f(MersinPrayerSlot.fajr),
                  'Sunrise': f(MersinPrayerSlot.sunrise),
                  'Dhuhr': f(MersinPrayerSlot.dhuhr),
                  'Asr': f(MersinPrayerSlot.asr),
                  'Maghrib': f(MersinPrayerSlot.maghrib),
                  'Isha': f(MersinPrayerSlot.isha),
                },
                'date': {
                  'gregorian': {'date': '20-12-2026'},
                  'hijri': {
                    'day': '10',
                    'year': '1448',
                    'month': {'number': 7, 'en': 'Rajab'},
                  },
                },
                'meta': {
                  'method': {'name': 'Diyanet İşleri Başkanlığı'},
                },
              },
            }),
            serverDateUtc: fakeUtc,
          );
        },
      );

      final clock = MersinLiveClockController(
        refreshService: refreshService,
        utcNowProvider: () => fakeUtc,
      );
      await clock.refresh(force: true);
      expect(clock.currentDateKey, equals('2026-12-19'));
      expect(apiCalls, equals(1));

      // Advance 10s -> 2026-12-20 00:00:05 TR
      fakeUtc = DateTime.utc(2026, 12, 19, 21, 0, 5);
      final rolled = clock.stepTick(overrideUtc: fakeUtc);
      expect(rolled, isTrue);
      expect(clock.currentDateKey, equals('2026-12-20'));

      final schedule = clock.build30DayDistrictSchedule(startUtc: fakeUtc);
      expect(schedule.length, equals(30));
      expect(schedule.first.dateKey, equals('2026-12-20'));
      clock.dispose();
    });
  });

  group('LibraryCatalogService & BlockPuzzleEngine', () {
    test('covers all 7 religious library categories and verifies SHA-256 package import', () async {
      final catalog = LibraryCatalogService();
      for (final cat in LibraryCategory.values) {
        expect(catalog.booksByCategory(cat), isNotEmpty);
      }

      final hits = catalog.search('Veda Hutbesi');
      expect(hits, isNotEmpty);
      expect(hits.first.book.category, equals(LibraryCategory.siyer));

      const rawPkg = '''
      {
        "book": {
          "book_id": "test_hadis",
          "title": "Test Hadis",
          "author": "Kaynak",
          "category_id": "hadith"
        },
        "chunks": [
          {
            "chunk_id": "c1",
            "order_index": 0,
            "chapter_title": "Bölüm 1",
            "page_no": 1,
            "content_text": "Niyet üzerine metin."
          }
        ]
      }
      ''';
      final sha = await QuranIntegrityService.computeTextSha256Hex(rawPkg);
      final imported = await LibraryCatalogService.importVerifiedBookPackage(
        rawJson: rawPkg,
        expectedSha256Hex: sha,
      );
      expect(imported.book.bookId, equals('test_hadis'));
      expect(imported.chunks.length, equals(1));

      await expectLater(
        () => LibraryCatalogService.importVerifiedBookPackage(
          rawJson: rawPkg,
          expectedSha256Hex:
              'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('BlockPuzzleEngine places pieces and clears a completed row', () {
      final bp = BlockPuzzleEngine(size: 8, random: Random(1));
      // Fill row 0 except last column (0,7).
      for (int c = 0; c < 7; c++) {
        bp.board[c] = true;
      }
      bp.tray[0] = BlockPuzzleEngine.catalog.first; // 1x1 dot
      final placed = bp.placeFromTray(0, 0, 7);
      expect(placed, isTrue);
      expect(bp.board.take(8).every((v) => !v), isTrue);
      expect(bp.score, equals(11)); // 1 block + 10 row clear bonus
    });
  });
}
