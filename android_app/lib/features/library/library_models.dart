import '../quran/quran_models.dart';

enum LibraryCategory {
  quranTefsir('quran_tefsir', 'Kur’an & Tefsir'),
  hadith('hadith', 'Hadis Külliyatı'),
  fiqh('fiqh', 'Fıkıh & İlmihal'),
  akaid('akaid', 'Akaid & Kelam'),
  siyer('siyer', 'Siyer & Tarih'),
  duaZikir('dua_zikir', 'Dua & Zikir'),
  tasavvuf('tasavvuf', 'Tasavvuf & Ahlak');

  const LibraryCategory(this.id, this.label);

  final String id;
  final String label;

  static LibraryCategory fromId(String id) {
    for (final c in LibraryCategory.values) {
      if (c.id == id) return c;
    }
    return LibraryCategory.fiqh;
  }
}

class LibraryBook {
  const LibraryBook({
    required this.bookId,
    required this.title,
    required this.author,
    required this.category,
    required this.summary,
    required this.totalChunks,
    required this.estimatedSizeMb,
    this.isInstalled = true,
    this.sha256Hex = '',
  });

  final String bookId;
  final String title;
  final String author;
  final LibraryCategory category;
  final String summary;
  final int totalChunks;
  final int estimatedSizeMb;
  final bool isInstalled;
  final String sha256Hex;

  Map<String, Object?> toMap() => {
        'book_id': bookId,
        'title': title,
        'author': author,
        'category_id': category.id,
        'summary': summary,
        'total_chunks': totalChunks,
        'estimated_size_mb': estimatedSizeMb,
        'is_installed': isInstalled ? 1 : 0,
        'sha256_hex': sha256Hex,
      };

  static LibraryBook fromMap(Map<String, Object?> row) => LibraryBook(
        bookId: row['book_id'] as String,
        title: row['title'] as String,
        author: row['author'] as String,
        category: LibraryCategory.fromId(row['category_id'] as String),
        summary: (row['summary'] as String?) ?? '',
        totalChunks: (row['total_chunks'] as num?)?.toInt() ?? 1,
        estimatedSizeMb: (row['estimated_size_mb'] as num?)?.toInt() ?? 1,
        isInstalled: ((row['is_installed'] as num?)?.toInt() ?? 1) == 1,
        sha256Hex: (row['sha256_hex'] as String?) ?? '',
      );
}

class LibraryChunk {
  const LibraryChunk({
    required this.chunkId,
    required this.bookId,
    required this.orderIndex,
    required this.chapterTitle,
    required this.pageNumber,
    required this.contentText,
    this.sourceRef = '',
  });

  final String chunkId;
  final String bookId;
  final int orderIndex;
  final String chapterTitle;
  final int pageNumber;
  final String contentText;
  final String sourceRef;

  String get normalizedText =>
      QuranTextNormalizer.normalizeTurkish('$chapterTitle $contentText $sourceRef');

  Map<String, Object?> toMap() => {
        'chunk_id': chunkId,
        'book_id': bookId,
        'order_index': orderIndex,
        'chapter_title': chapterTitle,
        'page_no': pageNumber,
        'content_text': contentText,
        'content_norm': normalizedText,
        'source_ref': sourceRef,
      };

  static LibraryChunk fromMap(Map<String, Object?> row) => LibraryChunk(
        chunkId: row['chunk_id'] as String,
        bookId: row['book_id'] as String,
        orderIndex: (row['order_index'] as num?)?.toInt() ?? 0,
        chapterTitle: row['chapter_title'] as String,
        pageNumber: (row['page_no'] as num?)?.toInt() ?? 1,
        contentText: row['content_text'] as String,
        sourceRef: (row['source_ref'] as String?) ?? '',
      );
}

class LibraryBookmark {
  const LibraryBookmark({
    required this.chunkId,
    required this.bookId,
    required this.note,
    required this.createdAtUtcMs,
  });

  final String chunkId;
  final String bookId;
  final String note;
  final int createdAtUtcMs;

  Map<String, Object?> toMap() => {
        'chunk_id': chunkId,
        'book_id': bookId,
        'note': note.trim(),
        'created_at_utc': createdAtUtcMs,
      };

  static LibraryBookmark fromMap(Map<String, Object?> row) => LibraryBookmark(
        chunkId: row['chunk_id'] as String,
        bookId: row['book_id'] as String,
        note: (row['note'] as String?) ?? '',
        createdAtUtcMs: (row['created_at_utc'] as num?)?.toInt() ?? 0,
      );
}

class LibraryReadingProgress {
  const LibraryReadingProgress({
    required this.bookId,
    required this.lastChunkIndex,
    required this.updatedAtUtcMs,
  });

  final String bookId;
  final int lastChunkIndex;
  final int updatedAtUtcMs;

  Map<String, Object?> toMap() => {
        'book_id': bookId,
        'last_chunk_index': lastChunkIndex,
        'updated_at_utc': updatedAtUtcMs,
      };

  static LibraryReadingProgress fromMap(Map<String, Object?> row) =>
      LibraryReadingProgress(
        bookId: row['book_id'] as String,
        lastChunkIndex: (row['last_chunk_index'] as num?)?.toInt() ?? 0,
        updatedAtUtcMs: (row['updated_at_utc'] as num?)?.toInt() ?? 0,
      );
}

class LibrarySearchHit {
  const LibrarySearchHit({
    required this.book,
    required this.chunk,
    required this.score,
  });

  final LibraryBook book;
  final LibraryChunk chunk;
  final int score;
}
