import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaza_namazi_takip/features/games/game_models.dart';
import 'package:kaza_namazi_takip/features/prayer/solar_calculation_service.dart';
import 'package:kaza_namazi_takip/features/quran/quran_models.dart';
import 'package:kaza_namazi_takip/features/quran/quran_search_engine.dart';
import 'package:kaza_namazi_takip/features/quran/quran_seed_data.dart';
import 'package:kaza_namazi_takip/services/mersin_prayer_times_service.dart';

void main() {
  group('QuranSeedData & QuranQueryParser', () {
    final engine = QuranSearchEngine();

    test('contains all 114 surah metadata entries in order', () {
      expect(QuranSeedData.allSurahs.length, equals(114));
      expect(QuranSeedData.allSurahs.first.nameTr, equals('Fatiha'));
      expect(QuranSeedData.allSurahs.last.nameTr, equals('Nas'));
      for (int i = 0; i < 114; i++) {
        expect(QuranSeedData.allSurahs[i].number, equals(i + 1));
      }
    });

    test('parses exact refs, surah names/numbers, juz, and page queries', () {
      final pRef1 = QuranQueryParser.parse('2:255', surahs: QuranSeedData.allSurahs);
      expect(pRef1.type, equals(QuranQueryType.reference));
      expect(pRef1.surahNumber, equals(2));
      expect(pRef1.ayahNumber, equals(255));

      final pRef2 = QuranQueryParser.parse('18:10', surahs: QuranSeedData.allSurahs);
      expect(pRef2.type, equals(QuranQueryType.reference));
      expect(pRef2.surahNumber, equals(18));
      expect(pRef2.ayahNumber, equals(10));

      final pBakara = QuranQueryParser.parse('Bakara', surahs: QuranSeedData.allSurahs);
      expect(pBakara.type, equals(QuranQueryType.surah));
      expect(pBakara.surahNumber, equals(2));

      final pYasin = QuranQueryParser.parse('Yasin', surahs: QuranSeedData.allSurahs);
      expect(pYasin.type, equals(QuranQueryType.surah));
      expect(pYasin.surahNumber, equals(36));

      final pNum = QuranQueryParser.parse('112', surahs: QuranSeedData.allSurahs);
      expect(pNum.type, equals(QuranQueryType.surah));
      expect(pNum.surahNumber, equals(112));

      final pJuz = QuranQueryParser.parse('cüz 30', surahs: QuranSeedData.allSurahs);
      expect(pJuz.type, equals(QuranQueryType.juz));
      expect(pJuz.juzNumber, equals(30));

      final pPage = QuranQueryParser.parse('sayfa 582', surahs: QuranSeedData.allSurahs);
      expect(pPage.type, equals(QuranQueryType.page));
      expect(pPage.pageNumber, equals(582));
    });

    test('finds exact Ayetel Kursi, Kehf 18:10, Turkish meal, and diacritic-free Arabic', () {
      final ayetelKursi = engine.search('2:255');
      expect(ayetelKursi, isNotEmpty);
      expect(ayetelKursi.first.verse?.referenceKey, equals('2:255'));
      expect(ayetelKursi.first.verse?.turkishMeal, contains('Diridir'));

      final kehf10 = engine.search('18:10');
      expect(kehf10, isNotEmpty);
      expect(kehf10.first.surah.number, equals(18));
      expect(kehf10.first.verse?.ayahNumber, equals(10));

      final trHits = engine.search('zorlukla beraber');
      expect(trHits, isNotEmpty);
      expect(trHits.any((h) => h.surah.number == 94), isTrue);

      final arHits = engine.search('قل هو الله احد');
      expect(arHits, isNotEmpty);
      expect(arHits.any((h) => h.verse?.referenceKey == '112:1'), isTrue);
    });

    test('verifies SHA-256 integrity on imported corpus JSON', () async {
      const sampleJson =
          '[{"surah_no":1,"ayah_no":1,"page_no":1,"juz_no":1,"hizb_no":1,"arabic_uthmani":"بِسْمِ اللّٰهِ","turkish_meal":"Allahın adıyla"}]';
      final imported = await QuranAssetVerifier.importVerifiedCorpusJson(
        rawJson: sampleJson,
      );
      expect(imported.length, equals(1));
      expect(imported.first.referenceKey, equals('1:1'));

      await expectLater(
        () => QuranAssetVerifier.importVerifiedCorpusJson(
          rawJson: sampleJson,
          expectedSha256Hex:
              '0000000000000000000000000000000000000000000000000000000000000000',
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Mersin 2026-12-20 Akdeniz Checkpoint & Districts', () {
    test('supports all 13 Mersin districts and validates 2026-12-20 Diyanet checkpoint', () {
      expect(MersinDistrict.values.length, equals(13));
      expect(MersinDistrict.akdeniz.displayName, equals('Akdeniz'));
      expect(
        MersinPrayerTimesService.endpointForDistrict(MersinDistrict.tarsus)
            .queryParameters['method'],
        equals('13'),
      );

      final checkpoint = MersinDayTimings(
        dateKey: '2026-12-20',
        gregorianDisplay: '20.12.2026',
        hijriDisplay: '10 Recep 1448',
        methodName: 'Diyanet İşleri Başkanlığı',
        fetchedAtMs: DateTime.utc(2026, 12, 20, 3, 0).millisecondsSinceEpoch,
        times: const {
          MersinPrayerSlot.fajr:
              MersinPrayerTime(slot: MersinPrayerSlot.fajr, hour: 6, minute: 17),
          MersinPrayerSlot.sunrise:
              MersinPrayerTime(slot: MersinPrayerSlot.sunrise, hour: 7, minute: 43),
          MersinPrayerSlot.dhuhr:
              MersinPrayerTime(slot: MersinPrayerSlot.dhuhr, hour: 12, minute: 46),
          MersinPrayerSlot.asr:
              MersinPrayerTime(slot: MersinPrayerSlot.asr, hour: 15, minute: 15),
          MersinPrayerSlot.maghrib:
              MersinPrayerTime(slot: MersinPrayerSlot.maghrib, hour: 17, minute: 35),
          MersinPrayerSlot.isha:
              MersinPrayerTime(slot: MersinPrayerSlot.isha, hour: 18, minute: 56),
        },
      );

      final report = SolarCalculationService.validateAgainstSolar(
        apiTimings: checkpoint,
        referenceDateUtc: DateTime.utc(2026, 12, 20, 9, 0),
        toleranceMinutes: 2,
      );
      expect(report.hasWarning, isFalse);
      expect(report.maxDeviationMinutes, lessThanOrEqualTo(2));
    });
  });

  group('SnakeEngine & MinesweeperEngine', () {
    test('Snake moves, eats food, grows, and detects wall collision', () {
      final snake = SnakeEngine(gridSize: 10, random: Random(3));
      final startLen = snake.body.length;
      final head = snake.body.first;
      snake.food = SnakePoint(head.x + 1, head.y);

      final alive = snake.tick();
      expect(alive, isTrue);
      expect(snake.score, equals(10));
      expect(snake.body.length, equals(startLen + 1));

      while (!snake.gameOver) {
        snake.tick();
      }
      expect(snake.gameOver, isTrue);
    });

    test('Minesweeper protects first click and supports flagging', () {
      final ms = MinesweeperEngine(rows: 8, cols: 8, mineCount: 10, random: Random(5));
      ms.toggleFlag(0, 0);
      expect(ms.flagsUsed, equals(1));
      ms.toggleFlag(0, 0);
      expect(ms.flagsUsed, equals(0));

      ms.reveal(4, 4);
      expect(ms.gameOver, isFalse);
      expect(ms.revealedSafeCount, greaterThan(0));
      expect(ms.cells.where((c) => c.isMine).length, equals(10));
    });
  });
}
