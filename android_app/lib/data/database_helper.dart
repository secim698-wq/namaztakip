import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/kaza_models.dart';
import '../services/backup_crypto_service.dart';
import '../services/calculation_service.dart';
import '../features/quran/quran_models.dart';
import '../features/quran/quran_seed_data.dart';
import '../features/library/library_models.dart';
import '../features/library/library_catalog_service.dart';
import 'repositories/kaza_repository.dart';

class DatabaseHelper implements KazaRepository {
  DatabaseHelper._();
  static final DatabaseHelper instance = DatabaseHelper._();

  static const String _dbName = 'kaza_namazi_takip.db';
  static const int _dbVersion = 10;

  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, _dbName);
    _database = await openDatabase(
      fullPath,
      version: _dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        try {
          await db.rawQuery('PRAGMA journal_mode = WAL');
        } catch (_) {
          // Fallback silently on filesystems that disallow WAL mode.
        }
      },
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    return _database!;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE settings (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        total_debt_days INTEGER NOT NULL DEFAULT 2000,
        daily_target INTEGER NOT NULL DEFAULT 3,
        phase_goal_days INTEGER NOT NULL DEFAULT 200,
        include_vitir INTEGER NOT NULL DEFAULT 0,
        theme TEXT NOT NULL DEFAULT 'rose',
        large_text_mode INTEGER NOT NULL DEFAULT 0,
        reminder_mode TEXT NOT NULL DEFAULT 'off',
        daily_reminder_hour INTEGER NOT NULL DEFAULT 21,
        daily_reminder_minute INTEGER NOT NULL DEFAULT 0,
        biometric_enabled INTEGER NOT NULL DEFAULT 0,
        pin_lock_enabled INTEGER NOT NULL DEFAULT 0,
        active_pen_color INTEGER NOT NULL DEFAULT 4287107895,
        start_date_iso TEXT NOT NULL DEFAULT '2026-01-01',
        owner_name TEXT NOT NULL DEFAULT 'Nazdar',
        sender_name TEXT NOT NULL DEFAULT '',
        dedication_message TEXT NOT NULL DEFAULT 'Nazdar için hazırlandı. Her adımında yanında olmak dileğiyle, Allah kabul etsin.',
        show_daily_quote INTEGER NOT NULL DEFAULT 1,
        compact_three_col_mobile INTEGER NOT NULL DEFAULT 0,
        custom_app_title TEXT NOT NULL DEFAULT 'Nazdar · Kaza Takip',
        custom_accent_hex INTEGER,
        show_gift_banner INTEGER NOT NULL DEFAULT 1,
        lock_dedication INTEGER NOT NULL DEFAULT 0,
        hide_identity_in_privacy INTEGER NOT NULL DEFAULT 1,
        decoy_mode_enabled INTEGER NOT NULL DEFAULT 0,
        haptic_enabled INTEGER NOT NULL DEFAULT 1,
        sound_enabled INTEGER NOT NULL DEFAULT 0,
        wide_boxes_mode INTEGER NOT NULL DEFAULT 0,
        one_handed_mode INTEGER NOT NULL DEFAULT 0,
        backup_reminder_days INTEGER NOT NULL DEFAULT 7,
        last_backup_epoch_ms INTEGER NOT NULL DEFAULT 0,
        weekly_goal_min_prayers INTEGER NOT NULL DEFAULT 75,
        streak_freeze_allowance INTEGER NOT NULL DEFAULT 2,
        debt_locked INTEGER NOT NULL DEFAULT 0,
        auto_lock_timeout_seconds INTEGER NOT NULL DEFAULT 30,
        secure_screen_enabled INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE prayer_marks (
        day_number INTEGER NOT NULL,
        prayer_id TEXT NOT NULL,
        slot_index INTEGER NOT NULL,
        color_hex INTEGER NOT NULL,
        marked_at INTEGER NOT NULL,
        PRIMARY KEY (day_number, prayer_id, slot_index)
      )
    ''');

    await _createIndexes(db);

    await db.execute('''
      CREATE TABLE day_notes (
        day_number INTEGER PRIMARY KEY,
        note TEXT NOT NULL,
        updated_at INTEGER NOT NULL,
        tags TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE action_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        action_type TEXT NOT NULL,
        summary TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_history_created ON action_history(created_at DESC)',
    );

    await db.execute('''
      CREATE TABLE streak_freezes (
        date_key TEXT PRIMARY KEY,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE saved_simulations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        label TEXT NOT NULL,
        total_debt_days INTEGER NOT NULL,
        daily_target INTEGER NOT NULL,
        extra_prayers_per_day INTEGER NOT NULL DEFAULT 0,
        estimated_finish_iso TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_saved_sim_created ON saved_simulations(created_at DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_day_notes_tags ON day_notes(tags)',
    );

    await _createV5SecureEcosystemTables(db);
    await _createV6SocialAndDirectoryTables(db);
    await _createV7SuperAppTables(db);
    await _createV8QuranFtsTables(db);
    await _createV9LibraryFtsTables(db);
    await _createV10QuranPagesTable(db);
    await db.insert('settings', const DebtSettings().toMap());
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _addColumnIfMissing(
        db,
        'settings',
        'sender_name',
        "TEXT NOT NULL DEFAULT ''",
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'dedication_message',
        "TEXT NOT NULL DEFAULT 'Her adımında yanında olmak dileğiyle. Allah kabul etsin.'",
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'show_daily_quote',
        'INTEGER NOT NULL DEFAULT 1',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'compact_three_col_mobile',
        'INTEGER NOT NULL DEFAULT 0',
      );
    }

    if (oldVersion < 3) {
      await _addColumnIfMissing(
        db,
        'settings',
        'custom_app_title',
        "TEXT NOT NULL DEFAULT 'Nazdar · Kaza Takip'",
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'custom_accent_hex',
        'INTEGER',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'show_gift_banner',
        'INTEGER NOT NULL DEFAULT 1',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'lock_dedication',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'hide_identity_in_privacy',
        'INTEGER NOT NULL DEFAULT 1',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'decoy_mode_enabled',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'haptic_enabled',
        'INTEGER NOT NULL DEFAULT 1',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'sound_enabled',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'wide_boxes_mode',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'one_handed_mode',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'backup_reminder_days',
        'INTEGER NOT NULL DEFAULT 7',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'last_backup_epoch_ms',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'weekly_goal_min_prayers',
        'INTEGER NOT NULL DEFAULT 75',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'streak_freeze_allowance',
        'INTEGER NOT NULL DEFAULT 2',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'debt_locked',
        'INTEGER NOT NULL DEFAULT 0',
      );

      await _createIndexes(db);
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_history_created ON action_history(created_at DESC)',
      );
      await db.execute('''
        CREATE TABLE IF NOT EXISTS streak_freezes (
          date_key TEXT PRIMARY KEY,
          created_at INTEGER NOT NULL
        )
      ''');
    }

    if (oldVersion < 4) {
      await _addColumnIfMissing(
        db,
        'settings',
        'auto_lock_timeout_seconds',
        'INTEGER NOT NULL DEFAULT 30',
      );
      await _addColumnIfMissing(
        db,
        'settings',
        'secure_screen_enabled',
        'INTEGER NOT NULL DEFAULT 1',
      );
      await _addColumnIfMissing(
        db,
        'day_notes',
        'tags',
        "TEXT NOT NULL DEFAULT ''",
      );
      await db.execute('''
        CREATE TABLE IF NOT EXISTS saved_simulations (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          label TEXT NOT NULL,
          total_debt_days INTEGER NOT NULL,
          daily_target INTEGER NOT NULL,
          extra_prayers_per_day INTEGER NOT NULL DEFAULT 0,
          estimated_finish_iso TEXT NOT NULL,
          created_at INTEGER NOT NULL
        )
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_saved_sim_created ON saved_simulations(created_at DESC)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_day_notes_tags ON day_notes(tags)',
      );
    }
    if (oldVersion < 5) {
      await _createV5SecureEcosystemTables(db);
    }
    if (oldVersion < 6) {
      await _createV6SocialAndDirectoryTables(db);
    }
    if (oldVersion < 7) {
      await _createV7SuperAppTables(db);
    }
    if (oldVersion < 8) {
      await _createV8QuranFtsTables(db);
    }
    if (oldVersion < 9) {
      await _createV9LibraryFtsTables(db);
    }
    if (oldVersion < 10) {
      await _createV10QuranPagesTable(db);
    }
  }

  /// Non-destructive v5 tables for E2EE device pairing, encrypted message relay,
  /// offline-first outbox/deduplication, sync cursors, and backup audit metadata.
  Future<void> _createV5SecureEcosystemTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS paired_devices (
        device_id TEXT PRIMARY KEY,
        pair_id TEXT NOT NULL,
        device_name TEXT NOT NULL,
        platform TEXT NOT NULL,
        x25519_pub_b64 TEXT NOT NULL,
        ed25519_pub_b64 TEXT NOT NULL,
        fingerprint_hex TEXT NOT NULL,
        trust_status TEXT NOT NULL,
        key_version INTEGER NOT NULL DEFAULT 1,
        paired_at INTEGER NOT NULL,
        last_seen_at INTEGER,
        revoked_at INTEGER
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pairing_requests (
        invitation_id TEXT PRIMARY KEY,
        pair_id TEXT NOT NULL,
        code_hash_hex TEXT NOT NULL,
        status TEXT NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        expires_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS message_metadata (
        msg_id TEXT PRIMARY KEY,
        pair_id TEXT NOT NULL,
        sender_device_id TEXT NOT NULL,
        recipient_device_id TEXT NOT NULL,
        sequence_number INTEGER NOT NULL,
        key_version INTEGER NOT NULL,
        direction TEXT NOT NULL,
        status TEXT NOT NULL,
        encrypted_envelope_json TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_msg_pair_seq ON message_metadata(pair_id, sequence_number)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS outbox_messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        msg_id TEXT NOT NULL UNIQUE,
        pair_id TEXT NOT NULL,
        recipient_device_id TEXT NOT NULL,
        encrypted_envelope_json TEXT NOT NULL,
        idempotency_key TEXT NOT NULL UNIQUE,
        created_at INTEGER NOT NULL,
        next_retry_at INTEGER NOT NULL,
        retry_count INTEGER NOT NULL DEFAULT 0,
        last_error_code TEXT,
        status TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS processed_messages (
        msg_id TEXT PRIMARY KEY,
        pair_id TEXT NOT NULL,
        sequence_number INTEGER NOT NULL,
        processed_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_state (
        pair_id TEXT PRIMARY KEY,
        last_pull_at INTEGER,
        last_sequence_seen INTEGER NOT NULL DEFAULT -1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS backup_metadata (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        format_version INTEGER NOT NULL,
        kdf_algorithm TEXT NOT NULL,
        cipher_algorithm TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        record_count INTEGER NOT NULL
      )
    ''');
  }

  /// Non-destructive v6 tables for username/contact directory, DM/group conversations,
  /// encrypted reaction metadata, custom reminders, kaza goals, and PII-free audit logs.
  Future<void> _createV6SocialAndDirectoryTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_profiles (
        user_id TEXT PRIMARY KEY,
        username TEXT NOT NULL UNIQUE,
        display_name TEXT NOT NULL,
        avatar_hash TEXT NOT NULL DEFAULT '',
        bio TEXT NOT NULL DEFAULT '',
        pubkey_fingerprint TEXT NOT NULL DEFAULT '',
        is_blocked INTEGER NOT NULL DEFAULT 0,
        is_muted INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_profiles_username ON user_profiles(username)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS contacts_directory (
        contact_id TEXT PRIMARY KEY,
        username TEXT NOT NULL UNIQUE,
        display_name TEXT NOT NULL,
        device_id TEXT NOT NULL DEFAULT '',
        x25519_pub_b64 TEXT NOT NULL DEFAULT '',
        ed25519_pub_b64 TEXT NOT NULL DEFAULT '',
        fingerprint_hex TEXT NOT NULL DEFAULT '',
        trust_status TEXT NOT NULL DEFAULT 'pending',
        is_blocked INTEGER NOT NULL DEFAULT 0,
        is_muted INTEGER NOT NULL DEFAULT 0,
        last_seen_at INTEGER,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_contacts_username ON contacts_directory(username)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS conversations (
        conv_id TEXT PRIMARY KEY,
        peer_username TEXT NOT NULL DEFAULT '',
        title TEXT NOT NULL,
        is_group INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'active',
        unread_count INTEGER NOT NULL DEFAULT 0,
        is_pinned INTEGER NOT NULL DEFAULT 0,
        is_archived INTEGER NOT NULL DEFAULT 0,
        disappearing_ttl_seconds INTEGER NOT NULL DEFAULT 0,
        last_message_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_conversations_last_msg ON conversations(is_pinned DESC, last_message_at DESC)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS message_reactions (
        msg_id TEXT NOT NULL,
        reactor_id TEXT NOT NULL,
        emoji TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        PRIMARY KEY (msg_id, reactor_id, emoji)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS scheduled_reminders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        label TEXT NOT NULL,
        hour INTEGER NOT NULL,
        minute INTEGER NOT NULL,
        prayer_id TEXT NOT NULL DEFAULT '',
        enabled INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS kaza_goals (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        prayer_id TEXT NOT NULL DEFAULT 'all',
        daily_quota INTEGER NOT NULL DEFAULT 1,
        target_days INTEGER NOT NULL DEFAULT 30,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS audit_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        event_type TEXT NOT NULL,
        actor_role TEXT NOT NULL,
        summary TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_audit_logs_created ON audit_logs(created_at DESC)',
    );
  }

  /// Non-destructive v7 tables for Mersin prayer cache (UTC epoch), offline
  /// mini-game high scores, modular feature flags, and lightweight quick todos.
  Future<void> _createV7SuperAppTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS prayer_times_cache (
        date_key TEXT PRIMARY KEY,
        city TEXT NOT NULL DEFAULT 'Mersin',
        method_name TEXT NOT NULL DEFAULT 'Diyanet',
        payload_json TEXT NOT NULL,
        verified INTEGER NOT NULL DEFAULT 1,
        deviation_minutes INTEGER NOT NULL DEFAULT 0,
        fetched_at_utc INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_prayer_cache_fetched ON prayer_times_cache(fetched_at_utc DESC)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS game_high_scores (
        game_id TEXT PRIMARY KEY,
        best_score INTEGER NOT NULL DEFAULT 0,
        best_streak INTEGER NOT NULL DEFAULT 0,
        plays_count INTEGER NOT NULL DEFAULT 0,
        updated_at_utc INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS module_flags (
        module_key TEXT PRIMARY KEY,
        enabled INTEGER NOT NULL DEFAULT 1,
        updated_at_utc INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS quick_todos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        done INTEGER NOT NULL DEFAULT 0,
        created_at_utc INTEGER NOT NULL
      )
    ''');
  }

  /// Non-destructive v8 tables for Quran metadata (114 surahs), verses,
  /// optional FTS5 full-text search index (with graceful fallback), bookmarks,
  /// and hatim / reading progress state.
  Future<void> _createV8QuranFtsTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS quran_surahs (
        surah_no INTEGER PRIMARY KEY,
        name_tr TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        ayah_count INTEGER NOT NULL,
        revelation_type TEXT NOT NULL,
        start_juz INTEGER NOT NULL,
        start_page INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS quran_verses (
        surah_no INTEGER NOT NULL,
        ayah_no INTEGER NOT NULL,
        page_no INTEGER NOT NULL,
        juz_no INTEGER NOT NULL,
        hizb_no INTEGER NOT NULL,
        arabic_uthmani TEXT NOT NULL,
        arabic_plain TEXT NOT NULL,
        turkish_meal TEXT NOT NULL,
        turkish_norm TEXT NOT NULL,
        tefsir_short TEXT NOT NULL DEFAULT '',
        sajdah INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (surah_no, ayah_no)
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_quran_verses_page ON quran_verses(page_no)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_quran_verses_juz ON quran_verses(juz_no)',
    );
    try {
      await db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS quran_fts USING fts5(
          surah_no UNINDEXED,
          ayah_no UNINDEXED,
          arabic_plain,
          turkish_norm,
          tefsir_short
        )
      ''');
    } catch (_) {
      // Older Android SQLite builds may omit FTS5; search falls back cleanly to LIKE.
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS quran_bookmarks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        surah_no INTEGER NOT NULL,
        ayah_no INTEGER NOT NULL,
        color_hex INTEGER NOT NULL DEFAULT 4287315294,
        note TEXT NOT NULL DEFAULT '',
        created_at_utc INTEGER NOT NULL,
        UNIQUE(surah_no, ayah_no)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS quran_reading_state (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        last_surah_no INTEGER NOT NULL DEFAULT 1,
        last_ayah_no INTEGER NOT NULL DEFAULT 1,
        last_page_no INTEGER NOT NULL DEFAULT 1,
        hatim_count INTEGER NOT NULL DEFAULT 0,
        updated_at_utc INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  /// Non-destructive v9 tables for offline Religious Library catalog, chapters,
  /// optional FTS5 search index, bookmarks/notes, and reading progress.
  Future<void> _createV9LibraryFtsTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS library_books (
        book_id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        author TEXT NOT NULL,
        category_id TEXT NOT NULL,
        summary TEXT NOT NULL DEFAULT '',
        total_chunks INTEGER NOT NULL DEFAULT 0,
        estimated_size_mb INTEGER NOT NULL DEFAULT 1,
        is_installed INTEGER NOT NULL DEFAULT 1,
        sha256_hex TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS library_chunks (
        chunk_id TEXT PRIMARY KEY,
        book_id TEXT NOT NULL,
        order_index INTEGER NOT NULL,
        chapter_title TEXT NOT NULL,
        page_no INTEGER NOT NULL DEFAULT 1,
        content_text TEXT NOT NULL,
        content_norm TEXT NOT NULL,
        source_ref TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_library_chunks_book ON library_chunks(book_id, order_index)',
    );
    try {
      await db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS library_fts USING fts5(
          chunk_id UNINDEXED,
          book_id UNINDEXED,
          chapter_title,
          content_norm
        )
      ''');
    } catch (_) {
      // Fallback cleanly to LIKE queries when SQLite ROM omits FTS5.
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS library_bookmarks (
        chunk_id TEXT PRIMARY KEY,
        book_id TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        created_at_utc INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS library_reading_progress (
        book_id TEXT PRIMARY KEY,
        last_chunk_index INTEGER NOT NULL DEFAULT 0,
        updated_at_utc INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  /// Non-destructive v10 table tracking verified Mushaf pages (1..604) fetched
  /// live or imported offline, with SHA-256 checksums and source provenance.
  Future<void> _createV10QuranPagesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS quran_pages (
        page_no INTEGER PRIMARY KEY,
        surah_range TEXT NOT NULL,
        juz_no INTEGER NOT NULL DEFAULT 1,
        verse_count INTEGER NOT NULL DEFAULT 0,
        source_name TEXT NOT NULL DEFAULT '',
        sha256_hex TEXT NOT NULL DEFAULT '',
        verified INTEGER NOT NULL DEFAULT 1,
        updated_at_utc INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_quran_pages_juz ON quran_pages(juz_no)',
    );
  }

  /// Appends a PII-free security audit event to the local v6 audit_logs table.
  Future<void> appendAuditLog({
    required String eventType,
    required String actorRole,
    required String summary,
  }) async {
    final db = await database;
    await db.insert('audit_logs', {
      'event_type': eventType,
      'actor_role': actorRole,
      'summary': summary,
      'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
    });
  }

  Future<void> _createIndexes(Database db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_marks_marked_at ON prayer_marks(marked_at)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_marks_day ON prayer_marks(day_number)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_marks_day_prayer ON prayer_marks(day_number, prayer_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_marks_prayer_day ON prayer_marks(prayer_id, day_number)',
    );
  }

  Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    final cols = await db.rawQuery('PRAGMA table_info($table)');
    final exists = cols.any((row) => row['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  @override
  Future<DebtSettings> loadSettings() async {
    final db = await database;
    final rows = await db.query('settings', where: 'id = ?', whereArgs: [1]);
    if (rows.isEmpty) {
      const defaults = DebtSettings();
      await db.insert('settings', defaults.toMap());
      return defaults;
    }
    return DebtSettings.fromMap(rows.first);
  }

  @override
  Future<void> saveSettings(DebtSettings settings) async {
    final db = await database;
    await db.insert(
      'settings',
      settings.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<Map<String, PrayerMark>> loadAllMarks() async {
    final db = await database;
    final rows = await db.query('prayer_marks');
    final map = <String, PrayerMark>{};
    for (final row in rows) {
      final mark = PrayerMark.fromMap(row);
      map[mark.key] = mark;
    }
    return map;
  }

  /// Indexed aggregation for fast lazy-loading & filtering over 2000+ days (10,000+ prayers).
  @override
  Future<Map<int, int>> loadMarksCountByDay() async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT day_number, COUNT(*) AS cnt FROM prayer_marks GROUP BY day_number',
    );
    final result = <int, int>{};
    for (final row in rows) {
      final day = (row['day_number'] as num).toInt();
      final count = (row['cnt'] as num).toInt();
      result[day] = count;
    }
    return result;
  }

  /// Windowed lazy loader for rendering a specific range of tracking days.
  @override
  Future<Map<String, PrayerMark>> loadMarksForDayRange(int startDay, int endDay) async {
    final db = await database;
    final rows = await db.query(
      'prayer_marks',
      where: 'day_number BETWEEN ? AND ?',
      whereArgs: [startDay, endDay],
    );
    final map = <String, PrayerMark>{};
    for (final row in rows) {
      final mark = PrayerMark.fromMap(row);
      map[mark.key] = mark;
    }
    return map;
  }

  @override
  Future<Map<int, DayNote>> loadAllNotes() async {
    final db = await database;
    final rows = await db.query('day_notes');
    final map = <int, DayNote>{};
    for (final row in rows) {
      final note = DayNote.fromMap(row);
      map[note.dayNumber] = note;
    }
    return map;
  }

  @override
  Future<List<DayNote>> searchNotes({String? query, String? tag}) async {
    final db = await database;
    final clauses = <String>[];
    final args = <Object?>[];
    final trimmedQuery = (query ?? '').trim();
    final trimmedTag = (tag ?? '').trim();

    if (trimmedQuery.isNotEmpty) {
      clauses.add('LOWER(note) LIKE ?');
      args.add('%${trimmedQuery.toLowerCase()}%');
    }
    if (trimmedTag.isNotEmpty) {
      clauses.add('LOWER(tags) LIKE ?');
      args.add('%${trimmedTag.toLowerCase()}%');
    }

    final rows = await db.query(
      'day_notes',
      where: clauses.isEmpty ? null : clauses.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'updated_at DESC',
    );
    return rows.map(DayNote.fromMap).toList();
  }

  @override
  Future<List<SavedSimulation>> loadSavedSimulations() async {
    final db = await database;
    final rows = await db.query(
      'saved_simulations',
      orderBy: 'created_at DESC',
      limit: 50,
    );
    return rows.map(SavedSimulation.fromMap).toList();
  }

  @override
  Future<void> saveSimulation(SavedSimulation simulation) async {
    final db = await database;
    await db.insert(
      'saved_simulations',
      simulation.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteSimulation(int id) async {
    final db = await database;
    await db.delete('saved_simulations', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<bool> verifyIntegrity() async {
    try {
      final db = await database;
      final res = await db.rawQuery('PRAGMA integrity_check');
      if (res.isEmpty) return false;
      final value = res.first.values.first?.toString().toLowerCase();
      return value == 'ok';
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Set<String>> loadStreakFreezes() async {
    final db = await database;
    final rows = await db.query('streak_freezes');
    return rows.map((r) => r['date_key'] as String).toSet();
  }

  @override
  Future<bool> toggleStreakFreeze(String dateKey) async {
    final db = await database;
    final existing = await db.query(
      'streak_freezes',
      where: 'date_key = ?',
      whereArgs: [dateKey],
    );
    if (existing.isNotEmpty) {
      await db.delete('streak_freezes', where: 'date_key = ?', whereArgs: [dateKey]);
      return false;
    }
    await db.insert(
      'streak_freezes',
      {
        'date_key': dateKey,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return true;
  }

  @override
  Future<List<HistoryEntry>> loadHistory({int limit = 100}) async {
    final db = await database;
    final rows = await db.query(
      'action_history',
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.map(HistoryEntry.fromMap).toList();
  }

  /// Toggles a single box and records an undoable snapshot in action_history.
  @override
  Future<void> toggleMark({
    required int dayNumber,
    required PrayerType prayer,
    required int slotIndex,
    required int colorHex,
  }) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;

    await db.transaction((txn) async {
      final existing = await txn.query(
        'prayer_marks',
        where: 'day_number = ? AND prayer_id = ? AND slot_index = ?',
        whereArgs: [dayNumber, prayer.id, slotIndex],
      );

      if (existing.isNotEmpty) {
        final prev = PrayerMark.fromMap(existing.first);
        await txn.delete(
          'prayer_marks',
          where: 'day_number = ? AND prayer_id = ? AND slot_index = ?',
          whereArgs: [dayNumber, prayer.id, slotIndex],
        );
        await txn.insert(
          'action_history',
          HistoryEntry(
            actionType: 'toggle_off',
            summary: 'Gün $dayNumber · ${prayer.label} ${slotIndex + 1}. kutu temizlendi',
            payloadJson: jsonEncode({'previous': [prev.toMap()], 'added': []}),
            createdAtEpochMs: now,
          ).toMap(),
        );
      } else {
        final mark = PrayerMark(
          dayNumber: dayNumber,
          prayer: prayer,
          slotIndex: slotIndex,
          colorHex: colorHex,
          markedAtEpochMs: now,
        );
        await txn.insert(
          'prayer_marks',
          mark.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await txn.insert(
          'action_history',
          HistoryEntry(
            actionType: 'toggle_on',
            summary: 'Gün $dayNumber · ${prayer.label} ${slotIndex + 1}. kutu boyandı',
            payloadJson: jsonEncode({'previous': [], 'added': [mark.toMap()]}),
            createdAtEpochMs: now,
          ).toMap(),
        );
      }
    });
  }

  /// Marks all remaining boxes of a given day (e.g. "3'lü seti tamamla").
  @override
  Future<void> completeDaySet({
    required int dayNumber,
    required List<PrayerType> prayers,
    required int slotCount,
    required int colorHex,
  }) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;

    await db.transaction((txn) async {
      final List<Map<String, dynamic>> added = [];

      for (final prayer in prayers) {
        for (int s = 0; s < slotCount; s += 1) {
          final existing = await txn.query(
            'prayer_marks',
            where: 'day_number = ? AND prayer_id = ? AND slot_index = ?',
            whereArgs: [dayNumber, prayer.id, s],
          );
          if (existing.isEmpty) {
            final mark = PrayerMark(
              dayNumber: dayNumber,
              prayer: prayer,
              slotIndex: s,
              colorHex: colorHex,
              markedAtEpochMs: now,
            );
            await txn.insert('prayer_marks', mark.toMap());
            added.add(mark.toMap());
          }
        }
      }

      if (added.isNotEmpty) {
        await txn.insert(
          'action_history',
          HistoryEntry(
            actionType: 'complete_day',
            summary: 'Gün $dayNumber · ${added.length} vakit toplu tamamlandı',
            payloadJson: jsonEncode({'previous': [], 'added': added}),
            createdAtEpochMs: now,
          ).toMap(),
        );
      }
    });
  }

  /// Transactional bulk deduction across multiple tracking days with conflict/over-deduction guards.
  @override
  Future<BulkDeductionResult> bulkCompleteDays({
    required List<int> dayNumbers,
    required DebtSettings settings,
    required List<PrayerType> prayers,
    required int colorHex,
  }) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final full = settings.totalDebtDays ~/ settings.dailyTarget;
    final rem = settings.totalDebtDays % settings.dailyTarget;
    final maxDay = full + (rem > 0 ? 1 : 0);

    int addedCount = 0;
    int skippedExisting = 0;
    int clampedOverDebt = 0;

    await db.transaction((txn) async {
      final added = <Map<String, dynamic>>[];
      for (final day in dayNumbers) {
        if (day < 1 || day > maxDay) {
          clampedOverDebt += 1;
          continue;
        }
        final slotCount = CalculationService.slotsRequiredForDay(
          dayNumber: day,
          settings: settings,
          fullTrackingDays: full,
          remainderDebtDays: rem,
        );
        for (final prayer in prayers) {
          for (int s = 0; s < slotCount; s += 1) {
            final existing = await txn.query(
              'prayer_marks',
              where: 'day_number = ? AND prayer_id = ? AND slot_index = ?',
              whereArgs: [day, prayer.id, s],
            );
            if (existing.isNotEmpty) {
              skippedExisting += 1;
              continue;
            }
            final mark = PrayerMark(
              dayNumber: day,
              prayer: prayer,
              slotIndex: s,
              colorHex: colorHex,
              markedAtEpochMs: now,
            );
            await txn.insert('prayer_marks', mark.toMap());
            added.add(mark.toMap());
            addedCount += 1;
          }
        }
      }

      if (added.isNotEmpty) {
        await txn.insert(
          'action_history',
          HistoryEntry(
            actionType: 'bulk_days',
            summary: '${dayNumbers.length} gün aralığında $addedCount vakit düşüldü',
            payloadJson: jsonEncode({'previous': [], 'added': added}),
            createdAtEpochMs: now,
          ).toMap(),
        );
      }
    });

    return BulkDeductionResult(
      addedMarksCount: addedCount,
      skippedExistingCount: skippedExisting,
      clampedOverDebtCount: clampedOverDebt,
      summaryMessage:
          '$addedCount yeni vakit düşüldü ($skippedExisting zaten işaretli, $clampedOverDebt borç dışı sınırlandı).',
    );
  }

  /// Transactional single-prayer batch deduction scanning earliest unmarked slots.
  @override
  Future<BulkDeductionResult> bulkCompletePrayerAcrossDays({
    required PrayerType prayer,
    required int count,
    required DebtSettings settings,
    required int colorHex,
  }) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final full = settings.totalDebtDays ~/ settings.dailyTarget;
    final rem = settings.totalDebtDays % settings.dailyTarget;
    final maxDay = full + (rem > 0 ? 1 : 0);
    final safeCount = count.clamp(1, 500);

    int addedCount = 0;
    int clampedOverDebt = 0;

    await db.transaction((txn) async {
      final existingRows = await txn.query(
        'prayer_marks',
        columns: ['day_number', 'slot_index'],
        where: 'prayer_id = ?',
        whereArgs: [prayer.id],
      );
      final markedSet = <String>{
        for (final r in existingRows) '${r['day_number']}:${r['slot_index']}',
      };

      final added = <Map<String, dynamic>>[];
      outer:
      for (int d = 1; d <= maxDay; d += 1) {
        final slotCount = CalculationService.slotsRequiredForDay(
          dayNumber: d,
          settings: settings,
          fullTrackingDays: full,
          remainderDebtDays: rem,
        );
        for (int s = 0; s < slotCount; s += 1) {
          if (markedSet.contains('$d:$s')) continue;
          final mark = PrayerMark(
            dayNumber: d,
            prayer: prayer,
            slotIndex: s,
            colorHex: colorHex,
            markedAtEpochMs: now,
          );
          await txn.insert('prayer_marks', mark.toMap());
          added.add(mark.toMap());
          addedCount += 1;
          if (addedCount >= safeCount) break outer;
        }
      }

      if (addedCount < safeCount) {
        clampedOverDebt = safeCount - addedCount;
      }

      if (added.isNotEmpty) {
        await txn.insert(
          'action_history',
          HistoryEntry(
            actionType: 'bulk_prayer',
            summary: '${prayer.label} · $addedCount vakit toplu düşüldü',
            payloadJson: jsonEncode({'previous': [], 'added': added}),
            createdAtEpochMs: now,
          ).toMap(),
        );
      }
    });

    return BulkDeductionResult(
      addedMarksCount: addedCount,
      skippedExistingCount: 0,
      clampedOverDebtCount: clampedOverDebt,
      summaryMessage:
          '${prayer.label} için $addedCount vakit düşüldü${clampedOverDebt > 0 ? " ($clampedOverDebt adet borç sınırı nedeniyle atlandı)" : ""}.',
    );
  }

  /// Clears all marks of a specific day (undoable).
  @override
  Future<void> clearDayMarks(int dayNumber) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'prayer_marks',
        where: 'day_number = ?',
        whereArgs: [dayNumber],
      );
      if (rows.isEmpty) return;
      await txn.delete('prayer_marks', where: 'day_number = ?', whereArgs: [dayNumber]);
      await txn.insert(
        'action_history',
        HistoryEntry(
          actionType: 'clear_day',
          summary: 'Gün $dayNumber · ${rows.length} kutu sıfırlandı',
          payloadJson: jsonEncode({'previous': rows, 'added': []}),
          createdAtEpochMs: now,
        ).toMap(),
      );
    });
  }

  /// Undoes the latest recorded action atomically. When [maxAge] is provided,
  /// entries older than the window are rejected to prevent accidental history rollback.
  @override
  Future<bool> undoLastAction({Duration? maxAge}) async {
    final db = await database;
    return db.transaction<bool>((txn) async {
      final rows = await txn.query(
        'action_history',
        orderBy: 'id DESC',
        limit: 1,
      );
      if (rows.isEmpty) return false;

      final entry = HistoryEntry.fromMap(rows.first);
      if (maxAge != null) {
        final ageMs = DateTime.now().millisecondsSinceEpoch - entry.createdAtEpochMs;
        if (ageMs > maxAge.inMilliseconds) {
          return false;
        }
      }

      final decoded = jsonDecode(entry.payloadJson) as Map<String, dynamic>;
      final added = (decoded['added'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      final previous = (decoded['previous'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();

      for (final m in added) {
        await txn.delete(
          'prayer_marks',
          where: 'day_number = ? AND prayer_id = ? AND slot_index = ?',
          whereArgs: [m['day_number'], m['prayer_id'], m['slot_index']],
        );
      }

      for (final m in previous) {
        await txn.insert(
          'prayer_marks',
          m,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      await txn.delete(
        'action_history',
        where: 'id = ?',
        whereArgs: [entry.id],
      );
      return true;
    });
  }

  @override
  Future<void> saveNote(
    int dayNumber,
    String noteText, {
    List<String> tags = const [],
  }) async {
    final db = await database;
    final trimmed = noteText.trim();
    if (trimmed.isEmpty && tags.isEmpty) {
      await db.delete('day_notes', where: 'day_number = ?', whereArgs: [dayNumber]);
      return;
    }
    await db.insert(
      'day_notes',
      DayNote(
        dayNumber: dayNumber,
        note: trimmed,
        updatedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
        tags: tags,
      ).toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> recordBackupCompleted() async {
    final current = await loadSettings();
    final now = DateTime.now().millisecondsSinceEpoch;
    await saveSettings(
      current.copyWith(lastBackupEpochMs: now),
    );
    final db = await database;
    final marksCount = await db.rawQuery('SELECT COUNT(*) AS cnt FROM prayer_marks');
    final recordCount = ((marksCount.first['cnt'] as num?)?.toInt()) ?? 0;
    await db.insert('backup_metadata', {
      'format_version': 5,
      'kdf_algorithm': 'pbkdf2-hmac-sha256',
      'cipher_algorithm': 'sha256-ctr-hmac-sha256',
      'created_at': now,
      'record_count': recordCount,
    });
  }

  @override
  Future<String> exportBackupJson() async {
    final settings = await loadSettings();
    final marks = await loadAllMarks();
    final notes = await loadAllNotes();
    final history = await loadHistory(limit: 500);
    final freezes = await loadStreakFreezes();
    final simulations = await loadSavedSimulations();
    final verification = BackupCryptoService.buildVerificationSummary(
      settings: settings,
      marks: marks,
      notes: notes,
    );

    final payload = {
      'schema_version': 6,
      'exported_at': DateTime.now().toIso8601String(),
      'verification_code': verification.shortCode,
      'verification_sha256': verification.fingerprint,
      'settings': settings.toMap(),
      'marks': marks.values.map((m) => m.toMap()).toList(),
      'notes': notes.values.map((n) => n.toMap()).toList(),
      'streak_freezes': freezes.toList()..sort(),
      'saved_simulations': simulations.map((s) => s.toMap()).toList(),
      'history': history.map((h) => h.toMap()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  @override
  Future<String> exportCsvString() async {
    final marks = await loadAllMarks();
    final notes = await loadAllNotes();
    return BackupCryptoService.buildCsv(marks: marks, notes: notes);
  }

  @override
  Future<void> restoreBackupJson(String jsonString) async {
    final decoded = jsonDecode(jsonString) as Map<String, dynamic>;
    final db = await database;

    await db.transaction((txn) async {
      await txn.delete('prayer_marks');
      await txn.delete('day_notes');
      await txn.delete('action_history');
      await txn.delete('streak_freezes');

      if (decoded['settings'] is Map<String, dynamic>) {
        final settings = DebtSettings.fromMap(decoded['settings'] as Map<String, dynamic>);
        await txn.insert(
          'settings',
          settings.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      for (final rawMark in (decoded['marks'] as List<dynamic>? ?? [])) {
        await txn.insert(
          'prayer_marks',
          PrayerMark.fromMap(rawMark as Map<String, dynamic>).toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      for (final rawNote in (decoded['notes'] as List<dynamic>? ?? [])) {
        await txn.insert(
          'day_notes',
          DayNote.fromMap(rawNote as Map<String, dynamic>).toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      for (final rawFreeze in (decoded['streak_freezes'] as List<dynamic>? ?? [])) {
        if (rawFreeze is String && rawFreeze.isNotEmpty) {
          await txn.insert(
            'streak_freezes',
            {'date_key': rawFreeze, 'created_at': now},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }

      for (final rawHist in (decoded['history'] as List<dynamic>? ?? [])) {
        final entry = HistoryEntry.fromMap(rawHist as Map<String, dynamic>);
        await txn.insert(
          'action_history',
          HistoryEntry(
            actionType: entry.actionType,
            summary: entry.summary,
            payloadJson: entry.payloadJson,
            createdAtEpochMs: entry.createdAtEpochMs,
          ).toMap(),
        );
      }

      if (decoded['saved_simulations'] is List<dynamic>) {
        await txn.delete('saved_simulations');
        for (final rawSim in (decoded['saved_simulations'] as List<dynamic>)) {
          if (rawSim is! Map<String, dynamic>) continue;
          final sim = SavedSimulation.fromMap(rawSim);
          await txn.insert(
            'saved_simulations',
            SavedSimulation(
              label: sim.label,
              totalDebtDays: sim.totalDebtDays,
              dailyTarget: sim.dailyTarget,
              extraPrayersPerDay: sim.extraPrayersPerDay,
              estimatedFinishIso: sim.estimatedFinishIso,
              createdAtEpochMs: sim.createdAtEpochMs,
            ).toMap(),
          );
        }
      }
    });
  }

  /// Non-destructive cross-device diff merge: validates records, keeps newer timestamps,
  /// deterministically resolves ties, and unions missing marks/notes/tags/freezes/simulations.
  @override
  Future<MergeResult> mergeBackupJson(String jsonString) async {
    final decodedRaw = jsonDecode(jsonString);
    if (decodedRaw is! Map<String, dynamic>) {
      throw const FormatException('Birleştirilecek yedek dosyası geçerli bir JSON nesnesi değil.');
    }
    final decoded = decodedRaw;
    final db = await database;

    int addedMarks = 0;
    int updatedMarks = 0;
    int keptLocalMarks = 0;
    int mergedNotes = 0;
    int mergedFreezes = 0;

    await db.transaction((txn) async {
      final localMarkRows = await txn.query('prayer_marks');
      final localMarks = <String, PrayerMark>{};
      for (final row in localMarkRows) {
        final m = PrayerMark.fromMap(row);
        localMarks[m.key] = m;
      }

      for (final rawMark in (decoded['marks'] as List<dynamic>? ?? [])) {
        if (rawMark is! Map<String, dynamic>) continue;
        final dayVal = (rawMark['day_number'] as num?)?.toInt();
        final slotVal = (rawMark['slot_index'] as num?)?.toInt();
        if (dayVal == null || dayVal < 1 || slotVal == null || slotVal < 0 || slotVal > 20) {
          continue;
        }
        final incoming = PrayerMark.fromMap(rawMark);
        final existing = localMarks[incoming.key];
        if (existing == null) {
          await txn.insert(
            'prayer_marks',
            incoming.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          addedMarks += 1;
        } else if (incoming.markedAtEpochMs > existing.markedAtEpochMs ||
            (incoming.markedAtEpochMs == existing.markedAtEpochMs &&
                incoming.colorHex != existing.colorHex &&
                incoming.colorHex > existing.colorHex)) {
          await txn.insert(
            'prayer_marks',
            incoming.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          updatedMarks += 1;
        } else {
          keptLocalMarks += 1;
        }
      }

      final localNoteRows = await txn.query('day_notes');
      final localNotes = <int, DayNote>{};
      for (final row in localNoteRows) {
        final n = DayNote.fromMap(row);
        localNotes[n.dayNumber] = n;
      }

      for (final rawNote in (decoded['notes'] as List<dynamic>? ?? [])) {
        if (rawNote is! Map<String, dynamic>) continue;
        final incoming = DayNote.fromMap(rawNote);
        if (incoming.dayNumber < 1) continue;
        final existing = localNotes[incoming.dayNumber];
        if (existing == null) {
          await txn.insert(
            'day_notes',
            incoming.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          mergedNotes += 1;
        } else if (incoming.updatedAtEpochMs > existing.updatedAtEpochMs) {
          final mergedTags = <String>{...existing.tags, ...incoming.tags}.toList();
          await txn.insert(
            'day_notes',
            DayNote(
              dayNumber: incoming.dayNumber,
              note: incoming.note,
              updatedAtEpochMs: incoming.updatedAtEpochMs,
              tags: mergedTags,
            ).toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          mergedNotes += 1;
        }
      }

      final localFreezeRows = await txn.query('streak_freezes');
      final localFreezes = localFreezeRows.map((r) => r['date_key'] as String).toSet();
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final rawFreeze in (decoded['streak_freezes'] as List<dynamic>? ?? [])) {
        if (rawFreeze is String &&
            rawFreeze.length == 10 &&
            !localFreezes.contains(rawFreeze)) {
          await txn.insert(
            'streak_freezes',
            {'date_key': rawFreeze, 'created_at': now},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          mergedFreezes += 1;
        }
      }

      final existingSims = await txn.query('saved_simulations', columns: ['label', 'created_at']);
      final simKeys = existingSims
          .map((r) => '${r['label']}|${r['created_at']}')
          .toSet();
      for (final rawSim in (decoded['saved_simulations'] as List<dynamic>? ?? [])) {
        if (rawSim is! Map<String, dynamic>) continue;
        final sim = SavedSimulation.fromMap(rawSim);
        final key = '${sim.label}|${sim.createdAtEpochMs}';
        if (!simKeys.contains(key)) {
          await txn.insert(
            'saved_simulations',
            SavedSimulation(
              label: sim.label,
              totalDebtDays: sim.totalDebtDays,
              dailyTarget: sim.dailyTarget,
              extraPrayersPerDay: sim.extraPrayersPerDay,
              estimatedFinishIso: sim.estimatedFinishIso,
              createdAtEpochMs: sim.createdAtEpochMs,
            ).toMap(),
          );
          simKeys.add(key);
        }
      }
    });

    return MergeResult(
      addedMarks: addedMarks,
      updatedMarks: updatedMarks,
      keptLocalMarks: keptLocalMarks,
      mergedNotes: mergedNotes,
      mergedFreezes: mergedFreezes,
    );
  }

  Future<void> upsertGameHighScore({
    required String gameId,
    required int score,
    int streak = 0,
  }) async {
    final db = await database;
    final nowUtc = DateTime.now().toUtc().millisecondsSinceEpoch;
    final existing = await db.query(
      'game_high_scores',
      where: 'game_id = ?',
      whereArgs: [gameId],
    );
    if (existing.isEmpty) {
      await db.insert('game_high_scores', {
        'game_id': gameId,
        'best_score': score,
        'best_streak': streak,
        'plays_count': 1,
        'updated_at_utc': nowUtc,
      });
      return;
    }
    final prevBest = (existing.first['best_score'] as num?)?.toInt() ?? 0;
    final prevStreak = (existing.first['best_streak'] as num?)?.toInt() ?? 0;
    final prevPlays = (existing.first['plays_count'] as num?)?.toInt() ?? 0;
    await db.update(
      'game_high_scores',
      {
        'best_score': score > prevBest ? score : prevBest,
        'best_streak': streak > prevStreak ? streak : prevStreak,
        'plays_count': prevPlays + 1,
        'updated_at_utc': nowUtc,
      },
      where: 'game_id = ?',
      whereArgs: [gameId],
    );
  }

  Future<Map<String, int>> loadAllGameHighScores() async {
    final db = await database;
    final rows = await db.query('game_high_scores');
    return {
      for (final row in rows)
        row['game_id'] as String: (row['best_score'] as num?)?.toInt() ?? 0,
    };
  }

  Future<void> savePrayerCacheDay({
    required String dateKey,
    required String payloadJson,
    String city = 'Mersin',
    String methodName = 'Diyanet',
    bool verified = true,
    int deviationMinutes = 0,
  }) async {
    final db = await database;
    await db.insert(
      'prayer_times_cache',
      {
        'date_key': dateKey,
        'city': city,
        'method_name': methodName,
        'payload_json': payloadJson,
        'verified': verified ? 1 : 0,
        'deviation_minutes': deviationMinutes,
        'fetched_at_utc': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, Object?>>> loadQuickTodos() async {
    final db = await database;
    return db.query('quick_todos', orderBy: 'done ASC, created_at_utc DESC');
  }

  Future<void> addQuickTodo(String title) async {
    final clean = title.trim();
    if (clean.isEmpty) return;
    final db = await database;
    await db.insert('quick_todos', {
      'title': clean,
      'done': 0,
      'created_at_utc': DateTime.now().toUtc().millisecondsSinceEpoch,
    });
  }

  Future<void> toggleQuickTodo(int id, bool done) async {
    final db = await database;
    await db.update(
      'quick_todos',
      {'done': done ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteQuickTodo(int id) async {
    final db = await database;
    await db.delete('quick_todos', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> compactDatabase() async {
    final db = await database;
    await db.rawQuery('PRAGMA optimize');
    await db.execute('VACUUM');
  }

  Future<void> seedQuranIfEmpty() async {
    final db = await database;
    final surahCountRes = await db.rawQuery('SELECT COUNT(*) AS c FROM quran_surahs');
    final surahCount = Sqflite.firstIntValue(surahCountRes) ?? 0;
    final verseCountRes = await db.rawQuery('SELECT COUNT(*) AS c FROM quran_verses');
    final verseCount = Sqflite.firstIntValue(verseCountRes) ?? 0;

    if (surahCount == 0) {
      final batch = db.batch();
      for (final s in QuranSeedData.allSurahs) {
        batch.insert(
          'quran_surahs',
          s.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    }

    if (verseCount == 0) {
      await upsertQuranVerses(QuranSeedData.starterVerses);
    }
  }

  Future<void> upsertQuranVerses(List<QuranVerse> verses) async {
    if (verses.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      for (final v in verses) {
        await txn.insert(
          'quran_verses',
          v.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        try {
          await txn.delete(
            'quran_fts',
            where: 'surah_no = ? AND ayah_no = ?',
            whereArgs: [v.surahNumber, v.ayahNumber],
          );
          await txn.insert('quran_fts', {
            'surah_no': v.surahNumber,
            'ayah_no': v.ayahNumber,
            'arabic_plain': v.arabicPlain,
            'turkish_norm': v.turkishNorm,
            'tefsir_short': QuranTextNormalizer.normalizeTurkish(v.tefsirShort),
          });
        } catch (_) {
          // FTS5 optional fallback.
        }
      }
    });
  }

  Future<List<QuranVerse>> loadQuranVersesForSurah(int surahNo) async {
    final db = await database;
    final rows = await db.query(
      'quran_verses',
      where: 'surah_no = ?',
      whereArgs: [surahNo],
      orderBy: 'ayah_no ASC',
    );
    return rows.map(QuranVerse.fromMap).toList();
  }

  Future<List<QuranVerse>> loadAllQuranVerses() async {
    final db = await database;
    final rows = await db.query(
      'quran_verses',
      orderBy: 'surah_no ASC, ayah_no ASC',
    );
    return rows.map(QuranVerse.fromMap).toList();
  }

  Future<List<QuranVerse>> searchQuranFtsOrFallback(
    String rawQuery, {
    int limit = 40,
  }) async {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return [];
    final isArabic = QuranTextNormalizer.containsArabicScript(trimmed);
    final norm = isArabic
        ? QuranTextNormalizer.normalizeArabic(trimmed)
        : QuranTextNormalizer.normalizeTurkish(trimmed);
    if (norm.isEmpty) return [];

    final db = await database;
    final tokens = norm.split(' ').where((t) => t.isNotEmpty).toList();
    final safeFtsQuery = tokens.map((t) {
      final clean = t.replaceAll('"', '');
      return '"$clean"*';
    }).join(' AND ');

    try {
      final col = isArabic ? 'arabic_plain' : 'turkish_norm';
      final ftsRows = await db.rawQuery(
        '''
        SELECT v.* FROM quran_fts f
        JOIN quran_verses v ON v.surah_no = f.surah_no AND v.ayah_no = f.ayah_no
        WHERE f.$col MATCH ?
        LIMIT ?
        ''',
        [safeFtsQuery, limit],
      );
      if (ftsRows.isNotEmpty) {
        return ftsRows.map(QuranVerse.fromMap).toList();
      }
    } catch (_) {
      // Fallback below when FTS5 module is unavailable on device ROM.
    }

    final likePattern = '%$norm%';
    final col = isArabic ? 'arabic_plain' : 'turkish_norm';
    final rows = await db.query(
      'quran_verses',
      where: '$col LIKE ? OR tefsir_short LIKE ?',
      whereArgs: [likePattern, likePattern],
      orderBy: 'surah_no ASC, ayah_no ASC',
      limit: limit,
    );
    return rows.map(QuranVerse.fromMap).toList();
  }

  Future<List<QuranBookmark>> loadQuranBookmarks() async {
    final db = await database;
    final rows = await db.query(
      'quran_bookmarks',
      orderBy: 'created_at_utc DESC',
    );
    return rows.map(QuranBookmark.fromMap).toList();
  }

  Future<void> upsertQuranBookmark(QuranBookmark bookmark) async {
    final db = await database;
    await db.insert(
      'quran_bookmarks',
      {
        'surah_no': bookmark.surahNumber,
        'ayah_no': bookmark.ayahNumber,
        'color_hex': bookmark.colorHex,
        'note': bookmark.note.trim(),
        'created_at_utc': bookmark.createdAtUtcMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteQuranBookmark(int surahNo, int ayahNo) async {
    final db = await database;
    await db.delete(
      'quran_bookmarks',
      where: 'surah_no = ? AND ayah_no = ?',
      whereArgs: [surahNo, ayahNo],
    );
  }

  Future<QuranReadingState> loadQuranReadingState() async {
    final db = await database;
    final rows = await db.query('quran_reading_state', where: 'id = 1');
    if (rows.isEmpty) return QuranReadingState.initial();
    return QuranReadingState.fromMap(rows.first);
  }

  Future<void> saveQuranReadingState(QuranReadingState state) async {
    final db = await database;
    await db.insert(
      'quran_reading_state',
      state.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> seedLibraryIfEmpty() async {
    final db = await database;
    final res = await db.rawQuery('SELECT COUNT(*) AS c FROM library_books');
    final count = Sqflite.firstIntValue(res) ?? 0;
    if (count > 0) return;

    await db.transaction((txn) async {
      for (final b in LibraryCatalogService.starterBooks) {
        await txn.insert(
          'library_books',
          b.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final c in LibraryCatalogService.starterChunks) {
        await txn.insert(
          'library_chunks',
          c.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        try {
          await txn.insert('library_fts', {
            'chunk_id': c.chunkId,
            'book_id': c.bookId,
            'chapter_title': QuranTextNormalizer.normalizeTurkish(c.chapterTitle),
            'content_norm': c.normalizedText,
          });
        } catch (_) {
          // Optional FTS5 fallback.
        }
      }
    });
  }

  Future<void> installLibraryBookPackage({
    required LibraryBook book,
    required List<LibraryChunk> chunks,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert(
        'library_books',
        book.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.delete('library_chunks', where: 'book_id = ?', whereArgs: [book.bookId]);
      try {
        await txn.delete('library_fts', where: 'book_id = ?', whereArgs: [book.bookId]);
      } catch (_) {}
      for (final c in chunks) {
        await txn.insert(
          'library_chunks',
          c.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        try {
          await txn.insert('library_fts', {
            'chunk_id': c.chunkId,
            'book_id': c.bookId,
            'chapter_title': QuranTextNormalizer.normalizeTurkish(c.chapterTitle),
            'content_norm': c.normalizedText,
          });
        } catch (_) {}
      }
    });
  }

  /// Safely removes downloaded chunks and FTS index entries for [bookId]
  /// while keeping its catalog entry so users can repair or re-download it.
  Future<void> uninstallLibraryBookChunks(String bookId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('library_chunks', where: 'book_id = ?', whereArgs: [bookId]);
      try {
        await txn.delete('library_fts', where: 'book_id = ?', whereArgs: [bookId]);
      } catch (_) {}
      await txn.update(
        'library_books',
        {
          'total_chunks': 0,
          'is_installed': 0,
          'sha256_hex': '',
        },
        where: 'book_id = ?',
        whereArgs: [bookId],
      );
    });
  }

  Future<List<LibraryBook>> loadLibraryBooks() async {
    final db = await database;
    final rows = await db.query('library_books', orderBy: 'category_id ASC, title ASC');
    return rows.map(LibraryBook.fromMap).toList();
  }

  Future<List<LibraryChunk>> loadAllLibraryChunks() async {
    final db = await database;
    final rows = await db.query('library_chunks', orderBy: 'book_id ASC, order_index ASC');
    return rows.map(LibraryChunk.fromMap).toList();
  }

  Future<List<LibraryChunk>> searchLibraryFtsOrFallback(
    String rawQuery, {
    String? bookId,
    int limit = 40,
  }) async {
    final norm = QuranTextNormalizer.normalizeTurkish(rawQuery);
    if (norm.isEmpty) return [];
    final db = await database;
    final tokens = norm.split(' ').where((t) => t.isNotEmpty).toList();
    final safeFtsQuery = tokens.map((t) {
      final clean = t.replaceAll('"', '');
      return '"$clean"*';
    }).join(' AND ');

    try {
      final rows = bookId != null
          ? await db.rawQuery(
              '''
              SELECT c.* FROM library_fts f
              JOIN library_chunks c ON c.chunk_id = f.chunk_id
              WHERE f.content_norm MATCH ? AND c.book_id = ?
              LIMIT ?
              ''',
              [safeFtsQuery, bookId, limit],
            )
          : await db.rawQuery(
              '''
              SELECT c.* FROM library_fts f
              JOIN library_chunks c ON c.chunk_id = f.chunk_id
              WHERE f.content_norm MATCH ?
              LIMIT ?
              ''',
              [safeFtsQuery, limit],
            );
      if (rows.isNotEmpty) return rows.map(LibraryChunk.fromMap).toList();
    } catch (_) {}

    final pattern = '%$norm%';
    final rows = bookId != null
        ? await db.query(
            'library_chunks',
            where: 'content_norm LIKE ? AND book_id = ?',
            whereArgs: [pattern, bookId],
            limit: limit,
          )
        : await db.query(
            'library_chunks',
            where: 'content_norm LIKE ?',
            whereArgs: [pattern],
            limit: limit,
          );
    return rows.map(LibraryChunk.fromMap).toList();
  }

  Future<List<LibraryBookmark>> loadLibraryBookmarks(String bookId) async {
    final db = await database;
    final rows = await db.query(
      'library_bookmarks',
      where: 'book_id = ?',
      whereArgs: [bookId],
      orderBy: 'created_at_utc DESC',
    );
    return rows.map(LibraryBookmark.fromMap).toList();
  }

  Future<void> upsertLibraryBookmark(LibraryBookmark bookmark) async {
    final db = await database;
    await db.insert(
      'library_bookmarks',
      bookmark.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteLibraryBookmark(String chunkId) async {
    final db = await database;
    await db.delete(
      'library_bookmarks',
      where: 'chunk_id = ?',
      whereArgs: [chunkId],
    );
  }

  Future<Map<String, LibraryReadingProgress>> loadAllLibraryProgress() async {
    final db = await database;
    final rows = await db.query('library_reading_progress');
    return {
      for (final row in rows)
        row['book_id'] as String: LibraryReadingProgress.fromMap(row),
    };
  }

  Future<void> saveLibraryProgress(LibraryReadingProgress progress) async {
    final db = await database;
    await db.insert(
      'library_reading_progress',
      progress.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<QuranVerse>> loadQuranVersesForPage(int pageNo) async {
    final db = await database;
    final rows = await db.query(
      'quran_verses',
      where: 'page_no = ?',
      whereArgs: [pageNo],
      orderBy: 'surah_no ASC, ayah_no ASC',
    );
    return rows.map(QuranVerse.fromMap).toList();
  }

  Future<Map<String, Object?>?> loadQuranPageRecord(int pageNo) async {
    final db = await database;
    final rows = await db.query(
      'quran_pages',
      where: 'page_no = ?',
      whereArgs: [pageNo],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> saveVerifiedQuranPage({
    required int pageNo,
    required String surahRange,
    required int juzNo,
    required int verseCount,
    required String sourceName,
    required String sha256Hex,
  }) async {
    final db = await database;
    await db.insert(
      'quran_pages',
      {
        'page_no': pageNo,
        'surah_range': surahRange,
        'juz_no': juzNo,
        'verse_count': verseCount,
        'source_name': sourceName,
        'sha256_hex': sha256Hex,
        'verified': 1,
        'updated_at_utc': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> countCachedQuranPages() async {
    final db = await database;
    final res = await db.rawQuery('SELECT COUNT(*) AS c FROM quran_pages WHERE verified = 1');
    return Sqflite.firstIntValue(res) ?? 0;
  }

  Future<int> countCachedQuranVerses() async {
    final db = await database;
    final res = await db.rawQuery('SELECT COUNT(*) AS c FROM quran_verses');
    return Sqflite.firstIntValue(res) ?? 0;
  }
}
