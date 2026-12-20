import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../data/database_helper.dart';
import 'library_catalog_service.dart';
import 'library_models.dart';

class ReligiousLibraryScreen extends StatefulWidget {
  const ReligiousLibraryScreen({super.key});

  @override
  State<ReligiousLibraryScreen> createState() => _ReligiousLibraryScreenState();
}

class _ReligiousLibraryScreenState extends State<ReligiousLibraryScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  LibraryCatalogService _catalog = LibraryCatalogService();
  LibraryCategory? _selectedCategory;
  bool _loading = true;
  Map<String, LibraryReadingProgress> _progress = {};

  @override
  void initState() {
    super.initState();
    _initLibrary();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initLibrary() async {
    try {
      await DatabaseHelper.instance.seedLibraryIfEmpty();
      final books = await DatabaseHelper.instance.loadLibraryBooks();
      final chunks = await DatabaseHelper.instance.loadAllLibraryChunks();
      final prog = await DatabaseHelper.instance.loadAllLibraryProgress();
      if (!mounted) return;
      if (books.isNotEmpty && chunks.isNotEmpty) {
        _catalog = LibraryCatalogService(books: books, chunks: chunks);
      }
      setState(() {
        _progress = prog;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _openBook(LibraryBook book, {int? jumpToIndex}) {
    if (!book.isInstalled) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(book.title),
          content: Text(
            'Bu harici paket (~${book.estimatedSizeMb} MB) telif ve boyut nedeniyle başlangıç APK’sına sahte dosya olarak gömülmemiştir. Çoklu HTTPS ayna + HTTP Range kaldığı yerden devam + SHA-256 doğrulamalı `LibraryCatalogService.downloadAndVerifyBookPackage` veya `importVerifiedBookPackage` ile içe aktarıldığında çevrimdışı açılacaktır.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Tamam'),
            ),
          ],
        ),
      );
      return;
    }

    final chunks = _catalog.chunksForBook(book.bookId);
    final initialIdx = jumpToIndex ?? (_progress[book.bookId]?.lastChunkIndex ?? 0);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _BookReaderScreen(
          book: book,
          chunks: chunks,
          initialIndex: initialIdx.clamp(0, chunks.isEmpty ? 0 : chunks.length - 1),
          onProgressChanged: (idx) async {
            final entry = LibraryReadingProgress(
              bookId: book.bookId,
              lastChunkIndex: idx,
              updatedAtUtcMs: DateTime.now().toUtc().millisecondsSinceEpoch,
            );
            setState(() => _progress[book.bookId] = entry);
            try {
              await DatabaseHelper.instance.saveLibraryProgress(entry);
            } catch (_) {}
          },
        ),
      ),
    );
  }

  Future<void> _openGlobalSearch() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final q = _searchCtrl.text;
          final hits = q.trim().isEmpty
              ? const <LibrarySearchHit>[]
              : _catalog.search(q, category: _selectedCategory);
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.78,
            maxChildSize: 0.94,
            builder: (_, scrollCtrl) => Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                MediaQuery.of(ctx).viewInsets.bottom + 12,
              ),
              child: Column(
                children: [
                  TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    onChanged: (_) => setModalState(() {}),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Hadis, niyet, kaza, kerahat, Veda Hutbesi…',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: hits.isEmpty
                        ? const Center(
                            child: Text(
                              'Tüm dini kitaplarda konu, bölüm veya metin arayın.',
                              textAlign: TextAlign.center,
                            ),
                          )
                        : ListView.separated(
                            controller: scrollCtrl,
                            itemCount: hits.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final h = hits[i];
                              return ListTile(
                                title: Text(
                                  '${h.book.title} · ${h.chunk.chapterTitle}',
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                                ),
                                subtitle: Text(
                                  h.chunk.contentText,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  _openBook(h.book, jumpToIndex: h.chunk.orderIndex);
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

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final books = _catalog.booksByCategory(_selectedCategory);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Dini Kitaplar Kütüphanesi',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: 'Kütüphanede Ara',
            icon: const Icon(Icons.search),
            onPressed: _openGlobalSearch,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: const Text('Tümü'),
                        selected: _selectedCategory == null,
                        onSelected: (_) => setState(() => _selectedCategory = null),
                      ),
                      const SizedBox(width: 6),
                      for (final cat in LibraryCategory.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(cat.label),
                            selected: _selectedCategory == cat,
                            onSelected: (_) => setState(() => _selectedCategory = cat),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: books.length,
                    itemBuilder: (_, idx) {
                      final book = books[idx];
                      final saved = _progress[book.bookId];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: primary.withValues(alpha: 0.14),
                            child: Icon(
                              book.isInstalled
                                  ? Icons.auto_stories_outlined
                                  : Icons.download_for_offline_outlined,
                              color: primary,
                            ),
                          ),
                          title: Text(
                            book.title,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${book.author} · ${book.category.label}',
                                  style: const TextStyle(fontSize: 11.5)),
                              const SizedBox(height: 2),
                              Text(book.summary,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12)),
                              if (saved != null && book.isInstalled)
                                Text(
                                  'Kaldığın yer: Bölüm ${saved.lastChunkIndex + 1}/${book.totalChunks}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: primary,
                                  ),
                                ),
                            ],
                          ),
                          trailing: book.isInstalled
                              ? const Icon(Icons.chevron_right)
                              : Text(
                                  '~${book.estimatedSizeMb} MB',
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                ),
                          onTap: () => _openBook(book),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

class _BookReaderScreen extends StatefulWidget {
  const _BookReaderScreen({
    required this.book,
    required this.chunks,
    required this.initialIndex,
    required this.onProgressChanged,
  });

  final LibraryBook book;
  final List<LibraryChunk> chunks;
  final int initialIndex;
  final Future<void> Function(int index) onProgressChanged;

  @override
  State<_BookReaderScreen> createState() => _BookReaderScreenState();
}

class _BookReaderScreenState extends State<_BookReaderScreen> {
  late int _index;
  double _fontSize = 16;
  Map<String, LibraryBookmark> _bookmarks = {};

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _loadBookmarks();
  }

  Future<void> _loadBookmarks() async {
    try {
      final list = await DatabaseHelper.instance.loadLibraryBookmarks(widget.book.bookId);
      if (!mounted) return;
      setState(() => _bookmarks = {for (final b in list) b.chunkId: b});
    } catch (_) {}
  }

  void _goTo(int nextIdx) {
    if (widget.chunks.isEmpty) return;
    final safe = nextIdx.clamp(0, widget.chunks.length - 1);
    setState(() => _index = safe);
    widget.onProgressChanged(safe);
  }

  Future<void> _toggleBookmark(LibraryChunk chunk) async {
    final existing = _bookmarks[chunk.chunkId];
    if (existing != null) {
      setState(() => _bookmarks.remove(chunk.chunkId));
      try {
        await DatabaseHelper.instance.deleteLibraryBookmark(chunk.chunkId);
      } catch (_) {}
      return;
    }
    final bm = LibraryBookmark(
      chunkId: chunk.chunkId,
      bookId: widget.book.bookId,
      note: '',
      createdAtUtcMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    setState(() => _bookmarks[chunk.chunkId] = bm);
    try {
      await DatabaseHelper.instance.upsertLibraryBookmark(bm);
    } catch (_) {}
  }

  Future<void> _editNote(LibraryChunk chunk) async {
    final existing = _bookmarks[chunk.chunkId];
    final ctrl = TextEditingController(text: existing?.note ?? '');
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${chunk.chapterTitle} · Not'),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Kişisel not veya özet yazın…',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('İptal')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(ctrl.text), child: const Text('Kaydet')),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null) return;
    final bm = LibraryBookmark(
      chunkId: chunk.chunkId,
      bookId: widget.book.bookId,
      note: saved.trim(),
      createdAtUtcMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    setState(() => _bookmarks[chunk.chunkId] = bm);
    try {
      await DatabaseHelper.instance.upsertLibraryBookmark(bm);
    } catch (_) {}
  }

  void _openToc() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: widget.chunks.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final c = widget.chunks[i];
            return ListTile(
              title: Text(c.chapterTitle, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('Sayfa ${c.pageNumber}'),
              selected: i == _index,
              onTap: () {
                Navigator.of(ctx).pop();
                _goTo(i);
              },
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.chunks.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.book.title)),
        body: const Center(child: Text('Bu kitapta henüz yüklü bölüm yok.')),
      );
    }
    final chunk = widget.chunks[_index];
    final bm = _bookmarks[chunk.chunkId];
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.book.title,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        actions: [
          IconButton(
            tooltip: 'İçindekiler',
            icon: const Icon(Icons.toc),
            onPressed: _openToc,
          ),
          IconButton(
            tooltip: 'Yazı Küçült',
            icon: const Icon(Icons.text_decrease),
            onPressed: _fontSize > 12 ? () => setState(() => _fontSize -= 2) : null,
          ),
          IconButton(
            tooltip: 'Yazı Büyüt',
            icon: const Icon(Icons.text_increase),
            onPressed: _fontSize < 28 ? () => setState(() => _fontSize += 2) : null,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                chunk.chapterTitle,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: _fontSize + 2,
                                  color: primary,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Alıntı Kopyala',
                              icon: const Icon(Icons.copy, size: 19),
                              onPressed: () async {
                                final quote =
                                    '“${chunk.contentText}”\n— ${widget.book.title} (${chunk.sourceRef})';
                                await Clipboard.setData(ClipboardData(text: quote));
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Alıntı kopyalandı.')),
                                );
                              },
                            ),
                            IconButton(
                              tooltip: 'Not',
                              icon: Icon(
                                bm != null && bm.note.isNotEmpty
                                    ? Icons.note_alt
                                    : Icons.note_alt_outlined,
                                size: 20,
                              ),
                              onPressed: () => _editNote(chunk),
                            ),
                            IconButton(
                              tooltip: 'Yer İmi',
                              icon: Icon(
                                bm != null ? Icons.bookmark : Icons.bookmark_border,
                                color: bm != null ? primary : null,
                                size: 20,
                              ),
                              onPressed: () => _toggleBookmark(chunk),
                            ),
                          ],
                        ),
                        const Divider(),
                        SelectableText(
                          chunk.contentText,
                          style: TextStyle(fontSize: _fontSize, height: 1.65),
                        ),
                        if (chunk.sourceRef.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            'Kaynak: ${chunk.sourceRef} · Sayfa ${chunk.pageNumber}',
                            style: const TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic),
                          ),
                        ],
                        if (bm != null && bm.note.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Notum: ${bm.note}',
                              style: TextStyle(fontSize: 12.5, color: primary, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                OutlinedButton.icon(
                  onPressed: _index > 0 ? () => _goTo(_index - 1) : null,
                  icon: const Icon(Icons.chevron_left),
                  label: const Text('Önceki'),
                ),
                Text(
                  '${_index + 1} / ${widget.chunks.length}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                OutlinedButton.icon(
                  onPressed: _index < widget.chunks.length - 1 ? () => _goTo(_index + 1) : null,
                  icon: const Icon(Icons.chevron_right),
                  label: const Text('Sonraki'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
