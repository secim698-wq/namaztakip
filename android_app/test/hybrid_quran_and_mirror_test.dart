import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaza_namazi_takip/features/library/library_catalog_service.dart';
import 'package:kaza_namazi_takip/features/quran/quran_hybrid_repository.dart';
import 'package:kaza_namazi_takip/features/quran/quran_integrity_service.dart';
import 'package:kaza_namazi_takip/features/quran/quran_models.dart';

String _ihlasAlQuranCloudJson({bool corruptArabic = false}) {
  return jsonEncode({
    'code': 200,
    'data': [
      {
        'number': 112,
        'ayahs': [
          {
            'numberInSurah': 1,
            'page': 604,
            'juz': 30,
            'hizbQuarter': 240,
            'text': corruptArabic
                ? 'قُلْ هُوَ \uFFFD أَحَدٌ'
                : 'قُلْ هُوَ اللَّهُ أَحَدٌ',
            'sajda': false,
          },
          {
            'numberInSurah': 2,
            'page': 604,
            'juz': 30,
            'hizbQuarter': 240,
            'text': 'اللَّهُ الصَّمَدُ',
            'sajda': false,
          },
          {
            'numberInSurah': 3,
            'page': 604,
            'juz': 30,
            'hizbQuarter': 240,
            'text': 'لَمْ يَلِدْ وَلَمْ يُولَدْ',
            'sajda': false,
          },
          {
            'numberInSurah': 4,
            'page': 604,
            'juz': 30,
            'hizbQuarter': 240,
            'text': 'وَلَمْ يَكُن لَّهُ كُفُوًا أَحَدٌ',
            'sajda': false,
          },
        ],
      },
      {
        'number': 112,
        'ayahs': [
          {'text': 'De ki: O, Allah birdir.'},
          {'text': 'Allah sameddir.'},
          {'text': 'O, doğurmamış ve doğmamıştır.'},
          {'text': 'Onun hiçbir dengi yoktur.'},
        ],
      },
    ],
  });
}

String _ihlasQuranComJson() {
  return jsonEncode({
    'verses': [
      {
        'verse_key': '112:1',
        'page_number': 604,
        'juz_number': 30,
        'hizb_number': 60,
        'text_uthmani': 'قُلْ هُوَ اللَّهُ أَحَدٌ',
        'translations': [
          {'text': 'De ki: O, <b>Allah</b> birdir.'},
        ],
      },
      {
        'verse_key': '112:2',
        'page_number': 604,
        'juz_number': 30,
        'hizb_number': 60,
        'text_uthmani': 'اللَّهُ الصَّمَدُ',
        'translations': [
          {'text': 'Allah sameddir.'},
        ],
      },
      {
        'verse_key': '112:3',
        'page_number': 604,
        'juz_number': 30,
        'hizb_number': 60,
        'text_uthmani': 'لَمْ يَلِدْ وَلَمْ يُولَدْ',
        'translations': [
          {'text': 'O, doğurmamış ve doğmamıştır.'},
        ],
      },
      {
        'verse_key': '112:4',
        'page_number': 604,
        'juz_number': 30,
        'hizb_number': 60,
        'text_uthmani': 'وَلَمْ يَكُن لَّهُ كُفُوًا أَحَدٌ',
        'translations': [
          {'text': 'Onun hiçbir dengi yoktur.'},
        ],
      },
    ],
  });
}

String _ihlasJsDelivrArJson() => jsonEncode({
      'chapter': [
        {'verse': 1, 'text': 'قُلْ هُوَ اللَّهُ أَحَدٌ'},
        {'verse': 2, 'text': 'اللَّهُ الصَّمَدُ'},
        {'verse': 3, 'text': 'لَمْ يَلِدْ وَلَمْ يُولَدْ'},
        {'verse': 4, 'text': 'وَلَمْ يَكُن لَّهُ كُفُوًا أَحَدٌ'},
      ],
    });

String _ihlasJsDelivrTrJson() => jsonEncode({
      'chapter': [
        {'verse': 1, 'text': 'De ki: O Allah birdir.'},
        {'verse': 2, 'text': 'Allah Sameddir.'},
        {'verse': 3, 'text': 'Doğurmamıştır ve doğurulmamıştır.'},
        {'verse': 4, 'text': 'Hiçbir şey Ona denk değildir.'},
      ],
    });

void main() {
  group('QuranHybridRepository parsers & 3-tier failover', () {
    test('parses AlQuran Cloud dual-edition payload accurately', () {
      final verses = QuranHybridRepository.parseAlQuranCloudDualResponse(
        _ihlasAlQuranCloudJson(),
        expectedSurahNo: 112,
      );
      expect(verses.length, equals(4));
      expect(verses.first.surahNumber, equals(112));
      expect(verses.first.pageNumber, equals(604));
      expect(verses.last.ayahNumber, equals(4));
    });

    test('parses Quran.com v4 payload and strips HTML tags from meal', () {
      final verses = QuranHybridRepository.parseQuranComV4Response(
        _ihlasQuranComJson(),
      );
      expect(verses.length, equals(4));
      expect(verses.first.turkishMeal, equals('De ki: O, Allah birdir.'));
    });

    test('parses jsDelivr Arabic/Turkish pair accurately', () {
      final meta = QuranLocator.surahMeta(112);
      final verses = QuranHybridRepository.parseJsDelivrSurahPair(
        arabicJson: _ihlasJsDelivrArJson(),
        turkishJson: _ihlasJsDelivrTrJson(),
        meta: meta,
      );
      expect(verses.length, equals(4));
      expect(verses.first.surahNumber, equals(112));
    });

    test('fails over to quran.com v4 when primary API throws', () async {
      final repo = QuranHybridRepository(
        httpFetcher: (uri) async {
          if (uri.host.contains('alquran.cloud')) {
            throw const SocketException('primary offline');
          }
          if (uri.host.contains('api.quran.com')) {
            return _ihlasQuranComJson();
          }
          throw const HttpException('unexpected host');
        },
      );
      final outcome = await repo.getSurah(112, forceRefresh: true);
      expect(outcome.verified, isTrue);
      expect(outcome.fromNetwork, isTrue);
      expect(outcome.sourceName, equals('quran.com v4'));
      expect(outcome.verses.length, equals(4));
    });

    test('fails over to tertiary CDN when both primary and secondary fail', () async {
      final repo = QuranHybridRepository(
        httpFetcher: (uri) async {
          if (uri.host.contains('alquran.cloud') || uri.host.contains('api.quran.com')) {
            throw const HttpException('upstream down');
          }
          if (uri.path.contains('ara-quranuthmani')) {
            return _ihlasJsDelivrArJson();
          }
          return _ihlasJsDelivrTrJson();
        },
      );
      final outcome = await repo.getSurah(112, forceRefresh: true);
      expect(outcome.verified, isTrue);
      expect(outcome.sourceName, equals('Statik CDN Yedeği'));
      expect(outcome.verses.length, equals(4));
    });

    test('rejects corrupted U+FFFD payload and empty secondary response', () async {
      final repo = QuranHybridRepository(
        httpFetcher: (uri) async {
          if (uri.host.contains('alquran.cloud')) {
            return _ihlasAlQuranCloudJson(corruptArabic: true);
          }
          if (uri.host.contains('api.quran.com')) {
            return '{"verses":[]}';
          }
          throw const SocketException('cdn down');
        },
      );
      final outcome = await repo.retrySurah(112);
      expect(outcome.fromNetwork, isFalse);
      expect(outcome.errorMessage, isNotNull);
    });

    test('retryPage fails over from primary to secondary API', () async {
      final repo = QuranHybridRepository(
        httpFetcher: (uri) async {
          if (uri.host.contains('alquran.cloud')) {
            throw const HttpException('HTTP 503');
          }
          return _ihlasQuranComJson();
        },
      );
      final outcome = await repo.retryPage(604);
      expect(outcome.verified, isTrue);
      expect(outcome.fromNetwork, isTrue);
      expect(outcome.verses.length, equals(4));
    });

    test('downloadAllSurahs iterates 114 surahs and reports progress without crashing', () async {
      final repo = QuranHybridRepository(
        httpFetcher: (_) async => throw const SocketException('offline'),
      );
      int calls = 0;
      final finalProgress = await repo.downloadAllSurahs(
        repairOnlyMissing: false,
        onProgress: (_) => calls++,
      );
      expect(calls, equals(QuranLocator.totalSurahs));
      expect(finalProgress.completedSurahs + finalProgress.failedSurahs, equals(114));
    });
  });

  group('LibraryMirrorDownloader failover, HTTP Range resume & SHA-256', () {
    final sampleBookJson = jsonEncode({
      'book': {
        'book_id': 'book_test_pack',
        'title': 'Test Külliyatı',
        'author': 'Doğrulama Kaynağı',
        'category_id': 'hadith',
        'summary': 'SHA-256 test paketi.',
        'estimated_size_mb': 2,
      },
      'chunks': [
        {
          'chunk_id': 'tc_1',
          'order_index': 0,
          'chapter_title': '1. Bölüm',
          'page_no': 1,
          'content_text': 'İhlas ve devamlılık hakkında test metni.',
          'source_ref': 'Test Ref 1',
        },
      ],
    });

    test('fails over across mirrors and rejects non-HTTPS mirror', () async {
      final bytes = Uint8List.fromList(utf8.encode(sampleBookJson));
      final sha = await QuranAssetVerifier.computeSha256Hex(bytes);

      final dl = LibraryMirrorDownloader(
        fetcher: (uri, {int startOffset = 0}) async {
          if (uri.host == 'mirror1.example.org') {
            throw const HttpException('HTTP 502');
          }
          return MirrorDownloadResponse(statusCode: HttpStatus.ok, bytes: bytes);
        },
      );

      final parsed = await LibraryCatalogService.downloadAndVerifyBookPackage(
        mirrorUrls: [
          Uri.parse('http://insecure.example.org/book.json'),
          Uri.parse('https://mirror1.example.org/book.json'),
          Uri.parse('https://mirror2.example.org/book.json'),
        ],
        expectedSha256Hex: sha,
        downloader: dl,
      );

      expect(parsed.book.bookId, equals('book_test_pack'));
      expect(parsed.chunks.length, equals(1));
      expect(parsed.mirrorUri.host, equals('mirror2.example.org'));
    });

    test('resumes partial download via HTTP 206 Range and verifies SHA-256', () async {
      final fullBytes = Uint8List.fromList(utf8.encode(sampleBookJson));
      final split = fullBytes.length ~/ 2;
      final firstHalf = Uint8List.sublistView(fullBytes, 0, split);
      final secondHalf = Uint8List.sublistView(fullBytes, split);
      final sha = await QuranAssetVerifier.computeSha256Hex(fullBytes);

      int? observedOffset;
      final dl = LibraryMirrorDownloader(
        fetcher: (uri, {int startOffset = 0}) async {
          observedOffset = startOffset;
          return MirrorDownloadResponse(
            statusCode: HttpStatus.partialContent,
            bytes: secondHalf,
          );
        },
      );

      final result = await dl.downloadFromMirrorsWithResume(
        mirrorUrls: [Uri.parse('https://cdn.example.org/book.json')],
        expectedSha256Hex: sha,
        existingPartialBytes: firstHalf,
      );

      expect(observedOffset, equals(split));
      expect(result.resumedFromBytes, equals(split));
      expect(result.bytes.length, equals(fullBytes.length));
      expect(result.sha256Hex, equals(sha));
    });

    test('rejects tampered bytes when SHA-256 does not match', () async {
      final tampered = Uint8List.fromList(utf8.encode('{"corrupt":true}'));
      final dl = LibraryMirrorDownloader(
        fetcher: (uri, {int startOffset = 0}) async => MirrorDownloadResponse(
          statusCode: HttpStatus.ok,
          bytes: tampered,
        ),
      );

      expect(
        () => dl.downloadFromMirrorsWithResume(
          mirrorUrls: [Uri.parse('https://cdn.example.org/book.json')],
          expectedSha256Hex: 'deadbeef' * 8,
        ),
        throwsA(isA<HttpException>()),
      );
    });
  });
}
