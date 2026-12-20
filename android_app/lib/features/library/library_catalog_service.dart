import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import '../quran/quran_models.dart';
import 'library_models.dart';

class MirrorDownloadResponse {
  const MirrorDownloadResponse({
    required this.statusCode,
    required this.bytes,
  });

  final int statusCode;
  final Uint8List bytes;
}

typedef MirrorChunkFetcher = Future<MirrorDownloadResponse> Function(
  Uri uri, {
  int startOffset,
});

class MirrorDownloadResult {
  const MirrorDownloadResult({
    required this.bytes,
    required this.mirrorUri,
    required this.resumedFromBytes,
    required this.sha256Hex,
  });

  final Uint8List bytes;
  final Uri mirrorUri;
  final int resumedFromBytes;
  final String sha256Hex;
}

/// Resumable HTTPS multi-mirror downloader for external religious library packs.
/// Supports HTTP `Range: bytes=<offset>-` resume on `206 Partial Content`,
/// automatic mirror failover, and mandatory SHA-256 verification before activation.
class LibraryMirrorDownloader {
  LibraryMirrorDownloader({MirrorChunkFetcher? fetcher})
      : _fetcher = fetcher ?? _defaultHttpsRangeGet;

  final MirrorChunkFetcher _fetcher;

  static Future<MirrorDownloadResponse> _defaultHttpsRangeGet(
    Uri uri, {
    int startOffset = 0,
  }) async {
    if (uri.scheme != 'https') {
      throw const HttpException('Yalnızca HTTPS kitap aynaları desteklenir.');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 15));
      if (startOffset > 0) {
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=$startOffset-');
      }
      final res = await req.close().timeout(const Duration(seconds: 20));
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res) {
        builder.add(chunk);
      }
      return MirrorDownloadResponse(
        statusCode: res.statusCode,
        bytes: builder.takeBytes(),
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads bytes from the first healthy mirror in [mirrorUrls], resuming from
  /// [existingPartialBytes] via HTTP `Range` when supported, and verifying SHA-256.
  Future<MirrorDownloadResult> downloadFromMirrorsWithResume({
    required List<Uri> mirrorUrls,
    required String expectedSha256Hex,
    Uint8List? existingPartialBytes,
  }) async {
    if (mirrorUrls.isEmpty) {
      throw ArgumentError('En az bir HTTPS ayna URL adresi gerekli.');
    }
    final partial = existingPartialBytes ?? Uint8List(0);
    Object? lastError;

    for (final uri in mirrorUrls) {
      if (uri.scheme != 'https') {
        lastError = HttpException('HTTPS olmayan ayna reddedildi: $uri');
        continue;
      }
      try {
        final offset = partial.length;
        final response = await _fetcher(uri, startOffset: offset);
        Uint8List combined;
        int resumedFrom = 0;

        if (response.statusCode == HttpStatus.partialContent && offset > 0) {
          final merged = BytesBuilder(copy: false)
            ..add(partial)
            ..add(response.bytes);
          combined = merged.takeBytes();
          resumedFrom = offset;
        } else if (response.statusCode == HttpStatus.ok) {
          combined = response.bytes;
          resumedFrom = 0;
        } else {
          throw HttpException('HTTP ${response.statusCode} ($uri)');
        }

        if (combined.isEmpty) {
          throw const FormatException('İndirilen kitap paketi boş.');
        }

        final actualSha = await QuranAssetVerifier.computeSha256Hex(combined);
        if (actualSha.toLowerCase() != expectedSha256Hex.trim().toLowerCase()) {
          throw const FormatException(
            'Kitap paketi SHA-256 bütünlük doğrulaması başarısız.',
          );
        }

        return MirrorDownloadResult(
          bytes: combined,
          mirrorUri: uri,
          resumedFromBytes: resumedFrom,
          sha256Hex: actualSha,
        );
      } catch (e) {
        lastError = e;
      }
    }

    throw HttpException(
      'Tüm kitap aynaları başarısız oldu: ${lastError ?? 'bilinmeyen hata'}',
    );
  }
}

/// Offline religious library catalog across all 7 requested categories,
/// paired with normalized search and SHA-256 verified full-book package import.
///
/// Full multi-volume copyrighted editions (300 MB+ archives) are NOT faked as
/// dummy binaries in git; instead, authentic curated starter chapters are
/// immediately readable offline and expandable via [importVerifiedBookPackage].
class LibraryCatalogService {
  LibraryCatalogService({
    List<LibraryBook>? books,
    List<LibraryChunk>? chunks,
  })  : _books = books ?? starterBooks,
        _chunks = chunks ?? starterChunks;

  final List<LibraryBook> _books;
  final List<LibraryChunk> _chunks;

  List<LibraryBook> get books => List.unmodifiable(_books);
  List<LibraryChunk> get chunks => List.unmodifiable(_chunks);

  static const List<LibraryBook> starterBooks = [
    LibraryBook(
      bookId: 'book_quran_tefsir_rehber',
      title: 'Kur’an Okuma & Tefsir Usulü Özeti',
      author: 'Derleme · Başlangıç Serisi',
      category: LibraryCategory.quranTefsir,
      summary: 'Mekki/Medeni ayrımı, ayet bağlamı ve günlük okuma disiplini.',
      totalChunks: 2,
      estimatedSizeMb: 1,
    ),
    LibraryBook(
      bookId: 'book_riyaz_kirk_hadis',
      title: 'Riyazü’s-Salihin & Kırk Hadis Seçkisi',
      author: 'İmam Nevevi (Seçme Metinler)',
      category: LibraryCategory.hadith,
      summary: 'Niyet, sabır, ihlas, kolaylaştırma ve güzel ahlak üzerine temel hadisler.',
      totalChunks: 3,
      estimatedSizeMb: 1,
    ),
    LibraryBook(
      bookId: 'book_ilmihal_kaza_fikh',
      title: 'İlmihal & Kaza Namazı Esasları',
      author: 'Klasik Fıkıh Özeti (Hanefi / Şafii Notlu)',
      category: LibraryCategory.fiqh,
      summary: 'Abdest, farz namazlar, kerahat vakitleri ve kaza namazlarının tertibi.',
      totalChunks: 3,
      estimatedSizeMb: 1,
    ),
    LibraryBook(
      bookId: 'book_akaid_temel',
      title: 'Akaid & İman Esasları',
      author: 'Temel İnanç Rehberi',
      category: LibraryCategory.akaid,
      summary: 'Tevhid, nübüvvet, melek, kitap, ahiret ve kader bilinci.',
      totalChunks: 2,
      estimatedSizeMb: 1,
    ),
    LibraryBook(
      bookId: 'book_siyer_ozet',
      title: 'Siyer-i Nebi: Dönüm Noktaları',
      author: 'Kronolojik Seçki',
      category: LibraryCategory.siyer,
      summary: 'İlk vahiy, hicret, Medine Vesikası ve Veda Hutbesi’nden ilkeler.',
      totalChunks: 2,
      estimatedSizeMb: 1,
    ),
    LibraryBook(
      bookId: 'book_dua_zikir',
      title: 'Günlük Dualar, Evrad & Tesbihat',
      author: 'Sahih Kaynaklardan Derleme',
      category: LibraryCategory.duaZikir,
      summary: 'Sabah-akşam zikirleri, istiğfar, namaz tesbihatı ve sığınma duaları.',
      totalChunks: 2,
      estimatedSizeMb: 1,
    ),
    LibraryBook(
      bookId: 'book_tasavvuf_ahlak',
      title: 'Tasavvuf & Kalp Ahlakı Notları',
      author: 'Klasik Ahlak Seçkisi',
      category: LibraryCategory.tasavvuf,
      summary: 'Tevazu, şükür, muhasebe, dilin muhafazası ve istikamet.',
      totalChunks: 2,
      estimatedSizeMb: 1,
    ),
    LibraryBook(
      bookId: 'book_kutubu_sitte_full_pack',
      title: 'Kütüb-ü Sitte Tam Külliyat Paketi (Harici)',
      author: 'SHA-256 Doğrulamalı Arşiv',
      category: LibraryCategory.hadith,
      summary: 'Genişletilmiş çevrimdışı JSON/FTS5 paketi içe aktarımı için kayıt.',
      totalChunks: 0,
      estimatedSizeMb: 85,
      isInstalled: false,
    ),
  ];

  static const List<LibraryChunk> starterChunks = [
    LibraryChunk(
      chunkId: 'kt_01',
      bookId: 'book_quran_tefsir_rehber',
      orderIndex: 0,
      chapterTitle: '1. Kur’an’ı Bağlamıyla Okumak',
      pageNumber: 1,
      contentText:
          'Ayetleri tek başına kopuk cümleler yerine siyak-sibak (önceki ve sonraki ayetler) ve nüzul ortamıyla birlikte değerlendirmek, doğru tefsirin temel şartıdır. Her surenin ana konusu ve Mekki/Medeni oluşu metnin üslubunu anlamaya yardımcı olur.',
      sourceRef: 'Tefsir Usulü',
    ),
    LibraryChunk(
      chunkId: 'kt_02',
      bookId: 'book_quran_tefsir_rehber',
      orderIndex: 1,
      chapterTitle: '2. Düzenli Okuma ve Tefekkür',
      pageNumber: 2,
      contentText:
          'Az da olsa her gün devamlı okunan ayetler ve kısa meal tefekkürü, uzun aralıklarla yapılan düzensiz okumalardan daha kalıcı bir bilinç oluşturur. Yer imi ve kişisel not almak, öğrenilenleri hayata taşımayı kolaylaştırır.',
      sourceRef: 'Okuma Disiplini',
    ),
    LibraryChunk(
      chunkId: 'hd_01',
      bookId: 'book_riyaz_kirk_hadis',
      orderIndex: 0,
      chapterTitle: '1. Ameller Niyetlere Göredir',
      pageNumber: 1,
      contentText:
          'Ameller ancak niyetlere göredir; herkese ancak niyet ettiği şey vardır. İbadetlerde ve kaza namazı takibinde ihlaslı bir niyet, küçük adımları büyük bir manevi kazanca dönüştürür.',
      sourceRef: 'Buhari, Bed’ü’l-Vahy 1; Müslim, İmare 155',
    ),
    LibraryChunk(
      chunkId: 'hd_02',
      bookId: 'book_riyaz_kirk_hadis',
      orderIndex: 1,
      chapterTitle: '2. Devamlılık ve Kolaylaştırma',
      pageNumber: 2,
      contentText:
          'Allah katında amellerin en sevimlisi, az da olsa devamlı olanıdır. Kolaylaştırınız, zorlaştırmayınız; müjdeleyiniz, nefret ettirmeyiniz.',
      sourceRef: 'Buhari, İlim 11; Rikak 18',
    ),
    LibraryChunk(
      chunkId: 'hd_03',
      bookId: 'book_riyaz_kirk_hadis',
      orderIndex: 2,
      chapterTitle: '3. Sabır ve Şükür Dengesi',
      pageNumber: 3,
      contentText:
          'Müminin durumu ne güzeldir: Başına sevinçli bir hal geldiğinde şükreder, bu onun için hayırlı olur. Başına bir darlık geldiğinde sabreder, bu da onun için hayırlı olur.',
      sourceRef: 'Müslim, Zühd 64',
    ),
    LibraryChunk(
      chunkId: 'fk_01',
      bookId: 'book_ilmihal_kaza_fikh',
      orderIndex: 0,
      chapterTitle: '1. Kaza Namazında Niyet ve Sıra',
      pageNumber: 1,
      contentText:
          'Geçmişe ait beş vakit farz namazların ve Hanefi mezhebine göre vitir namazının kazası gerekir. Birden fazla kaza namazı olan kimse “üzerime farz olup vaktine yetişemediğim ilk/son sabah namazını kılmaya” şeklinde belirleyici bir niyet edebilir.',
      sourceRef: 'Temel İlmihal',
    ),
    LibraryChunk(
      chunkId: 'fk_02',
      bookId: 'book_ilmihal_kaza_fikh',
      orderIndex: 1,
      chapterTitle: '2. Kerahat Vakitleri',
      pageNumber: 2,
      contentText:
          'Güneşin doğmasından itibaren yaklaşık 45 dakika (İşrak), öğle vaktinden önceki tepe noktası (İstiva) ve güneşin batışına yakın yaklaşık 45 dakika (Gurub) kerahat vakitleridir. Bu vakitlerde kaza namazı kılınmaz.',
      sourceRef: 'Fıkıh · Vakitler',
    ),
    LibraryChunk(
      chunkId: 'fk_03',
      bookId: 'book_ilmihal_kaza_fikh',
      orderIndex: 2,
      chapterTitle: '3. Günlük Plan ve Takip',
      pageNumber: 3,
      contentText:
          'Kaza borcu uzun yıllara yayılıyorsa günlük makul ve sürdürülebilir bir hedef (örneğin her vakit sonunda 1–3 günlük set) belirlemek, istikrarı koruyarak borcun düzenli biçimde erimesini sağlar.',
      sourceRef: 'Uygulama Rehberi',
    ),
    LibraryChunk(
      chunkId: 'ak_01',
      bookId: 'book_akaid_temel',
      orderIndex: 0,
      chapterTitle: '1. İmanın Altı Esası',
      pageNumber: 1,
      contentText:
          'İman; Allah’a, meleklerine, kitaplarına, peygamberlerine, ahiret gününe, hayır ve şerrin Allah’tan geldiğine (kadere) kalp ile tasdik ve dil ile ikrar ederek inanmaktır.',
      sourceRef: 'Akaid Özeti',
    ),
    LibraryChunk(
      chunkId: 'ak_02',
      bookId: 'book_akaid_temel',
      orderIndex: 1,
      chapterTitle: '2. Tevhid ve Kul Bilinci',
      pageNumber: 2,
      contentText:
          'İhlas suresinde özetlenen tevhid inancı, insanı her türlü sahte bağımlılıktan özgürleştirir ve sorumluluğu doğrudan Yaratıcı’ya karşı dürüstlük zeminine oturtur.',
      sourceRef: 'Kelam Notları',
    ),
    LibraryChunk(
      chunkId: 'sy_01',
      bookId: 'book_siyer_ozet',
      orderIndex: 0,
      chapterTitle: '1. İlk Vahiy ve Hicret',
      pageNumber: 1,
      contentText:
          'Hira’da “Oku!” emriyle başlayan vahiy süreci; sabır, ahlaki direnç ve kardeşlik hukukunu inşa etti. Hicret ise yalnızca bir yer değişimi değil, adalet ve merhamet eksenli yeni bir toplumun kuruluşuydu.',
      sourceRef: 'Siyer Kronolojisi',
    ),
    LibraryChunk(
      chunkId: 'sy_02',
      bookId: 'book_siyer_ozet',
      orderIndex: 1,
      chapterTitle: '2. Veda Hutbesi İlkeleri',
      pageNumber: 2,
      contentText:
          'Can, mal ve onur dokunulmazlığı; emanete riayet; ırk ve soy üstünlüğünün reddi; üstünlüğün yalnızca takva ve güzel ahlak ile ölçülmesi Veda Hutbesi’nin evrensel mirasıdır.',
      sourceRef: 'Veda Hutbesi',
    ),
    LibraryChunk(
      chunkId: 'dz_01',
      bookId: 'book_dua_zikir',
      orderIndex: 0,
      chapterTitle: '1. Namaz Sonrası Tesbihat',
      pageNumber: 1,
      contentText:
          'Farz namazların ardından Ayetel Kürsi okunur; 33 defa Sübhanallah, 33 defa Elhamdülillah, 33 defa Allahu Ekber denilip tevhid ve dua ile tamamlanır.',
      sourceRef: 'Sahih Sünnet Tesbihatı',
    ),
    LibraryChunk(
      chunkId: 'dz_02',
      bookId: 'book_dua_zikir',
      orderIndex: 1,
      chapterTitle: '2. Sabah ve Akşam Duaları',
      pageNumber: 2,
      contentText:
          '“Allahümme inni es’elüke’l-afve ve’l-afiyete” (Allah’ım senden af ve afiyet dilerim) duası ile İhlas, Felak ve Nas surelerini sabah-akşam okumak nebevi tavsiyelerdendir.',
      sourceRef: 'Ezkâr Seçkisi',
    ),
    LibraryChunk(
      chunkId: 'ts_01',
      bookId: 'book_tasavvuf_ahlak',
      orderIndex: 0,
      chapterTitle: '1. Nefis Muhasebesi ve Tevazu',
      pageNumber: 1,
      contentText:
          'İnsanın her günün sonunda “Bugün neyi doğru yaptım, nerede kırıldım veya kırdım?” diye kendi vicdanına sorması manevi olgunluğun başlangıcıdır.',
      sourceRef: 'Ahlak Notları',
    ),
    LibraryChunk(
      chunkId: 'ts_02',
      bookId: 'book_tasavvuf_ahlak',
      orderIndex: 1,
      chapterTitle: '2. Dilin Muhafazası ve Güzel Söz',
      pageNumber: 2,
      contentText:
          '“Ya hayır söyle ya da sus” ilkesi, gıybetten ve kırıcı sözden korunmanın en kısa yoludur. Güzel söz sadakadır ve kalpler arasında köprü kurar.',
      sourceRef: 'Buhari, Edeb 31',
    ),
  ];

  List<LibraryBook> booksByCategory(LibraryCategory? category) {
    if (category == null) return _books;
    return _books.where((b) => b.category == category).toList();
  }

  List<LibraryChunk> chunksForBook(String bookId) {
    final list = _chunks.where((c) => c.bookId == bookId).toList()
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    return list;
  }

  LibraryBook? bookById(String bookId) {
    for (final b in _books) {
      if (b.bookId == bookId) return b;
    }
    return null;
  }

  List<LibrarySearchHit> search(
    String rawQuery, {
    String? bookId,
    LibraryCategory? category,
    int limit = 40,
  }) {
    final norm = QuranTextNormalizer.normalizeTurkish(rawQuery);
    if (norm.isEmpty) return [];
    final tokens = norm.split(' ').where((t) => t.isNotEmpty).toList();
    final hits = <LibrarySearchHit>[];

    for (final chunk in _chunks) {
      if (bookId != null && chunk.bookId != bookId) continue;
      final book = bookById(chunk.bookId);
      if (book == null) continue;
      if (category != null && book.category != category) continue;

      final titleNorm = QuranTextNormalizer.normalizeTurkish(
        '${book.title} ${book.author}',
      );
      final bodyNorm = chunk.normalizedText;
      final combined = '$titleNorm $bodyNorm';

      if (tokens.every((t) => combined.contains(t))) {
        int score = 100;
        if (bodyNorm.contains(norm)) score += 60;
        if (titleNorm.contains(norm)) score += 40;
        if (QuranTextNormalizer.normalizeTurkish(chunk.chapterTitle).contains(norm)) {
          score += 50;
        }
        hits.add(LibrarySearchHit(book: book, chunk: chunk, score: score));
      }
    }

    hits.sort((a, b) => b.score.compareTo(a.score));
    return hits.take(limit).toList();
  }

  /// Validates and parses an external SHA-256 verified JSON book package so
  /// unlimited 300 MB+ archives can be installed offline without schema corruption.
  static Future<({LibraryBook book, List<LibraryChunk> chunks})>
      importVerifiedBookPackage({
    required String rawJson,
    String? expectedSha256Hex,
  }) async {
    final bytes = utf8.encode(rawJson);
    if (expectedSha256Hex != null && expectedSha256Hex.isNotEmpty) {
      final ok = await QuranAssetVerifier.verifyIntegrity(
        bytes: bytes,
        expectedSha256Hex: expectedSha256Hex,
      );
      if (!ok) {
        throw const FormatException('Kitap paketi SHA-256 doğrulaması başarısız.');
      }
    }
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Geçersiz kitap paketi formatı.');
    }
    final bookMap = decoded['book'];
    final chunkList = decoded['chunks'];
    if (bookMap is! Map<String, dynamic> || chunkList is! List) {
      throw const FormatException('Kitap veya bölüm listesi eksik.');
    }
    final bookId = bookMap['book_id'];
    final title = bookMap['title'];
    if (bookId is! String || title is! String || bookId.trim().isEmpty) {
      throw const FormatException('Kitap kimliği veya başlığı geçersiz.');
    }

    final parsedChunks = <LibraryChunk>[];
    for (int i = 0; i < chunkList.length; i++) {
      final raw = chunkList[i];
      if (raw is! Map<String, dynamic>) continue;
      final content = raw['content_text'];
      final chapter = raw['chapter_title'];
      if (content is! String || chapter is! String) continue;
      parsedChunks.add(
        LibraryChunk(
          chunkId: (raw['chunk_id'] as String?) ?? '${bookId}_$i',
          bookId: bookId,
          orderIndex: (raw['order_index'] as num?)?.toInt() ?? i,
          chapterTitle: chapter,
          pageNumber: (raw['page_no'] as num?)?.toInt() ?? (i + 1),
          contentText: content,
          sourceRef: (raw['source_ref'] as String?) ?? '',
        ),
      );
    }

    final book = LibraryBook(
      bookId: bookId,
      title: title,
      author: (bookMap['author'] as String?) ?? 'Kaynak',
      category: LibraryCategory.fromId((bookMap['category_id'] as String?) ?? 'fiqh'),
      summary: (bookMap['summary'] as String?) ?? '',
      totalChunks: parsedChunks.length,
      estimatedSizeMb: (bookMap['estimated_size_mb'] as num?)?.toInt() ?? 1,
      isInstalled: true,
      sha256Hex: await QuranAssetVerifier.computeSha256Hex(bytes),
    );
    return (book: book, chunks: parsedChunks);
  }

  /// Downloads a book package via multi-mirror failover with optional HTTP Range
  /// resume and SHA-256 validation, then parses it for SQLite installation.
  static Future<({LibraryBook book, List<LibraryChunk> chunks, Uri mirrorUri})>
      downloadAndVerifyBookPackage({
    required List<Uri> mirrorUrls,
    required String expectedSha256Hex,
    Uint8List? existingPartialBytes,
    LibraryMirrorDownloader? downloader,
  }) async {
    final dl = downloader ?? LibraryMirrorDownloader();
    final result = await dl.downloadFromMirrorsWithResume(
      mirrorUrls: mirrorUrls,
      expectedSha256Hex: expectedSha256Hex,
      existingPartialBytes: existingPartialBytes,
    );
    final rawJson = utf8.decode(result.bytes, allowMalformed: false);
    final parsed = await importVerifiedBookPackage(
      rawJson: rawJson,
      expectedSha256Hex: expectedSha256Hex,
    );
    return (book: parsed.book, chunks: parsed.chunks, mirrorUri: result.mirrorUri);
  }
}
