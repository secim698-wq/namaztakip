import 'package:sqflite/sqflite.dart';

/// Sequential, transactional, idempotent SQLite migration manager using PRAGMA user_version.
///
/// [VARSAYIM] Existing v1 tables (`prayer_marks`, `streak_freezes`, `day_notes`) are
/// preserved untouched! Never DROP or recreate user data tables during upgrades.
class DatabaseMigrationManager {
  static const int targetVersion = 6;

  static Future<void> migrate(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
    final versionRows = await db.rawQuery('PRAGMA user_version');
    final currentVersion = (versionRows.first['user_version'] as int?) ?? 0;

    if (currentVersion >= targetVersion) return;

    await db.transaction((txn) async {
      // v1 baseline (only creates if missing on fresh installs; existing tables preserved)
      if (currentVersion < 1) {
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS prayer_marks (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            date_key TEXT NOT NULL,
            prayer_type TEXT NOT NULL,
            count INTEGER NOT NULL DEFAULT 1,
            created_at_utc INTEGER NOT NULL,
            UNIQUE(date_key, prayer_type)
          )
        ''');
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS streak_freezes (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            date_key TEXT NOT NULL UNIQUE,
            reason TEXT,
            created_at_utc INTEGER NOT NULL
          )
        ''');
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS day_notes (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            date_key TEXT NOT NULL,
            body TEXT NOT NULL,
            tags TEXT,
            is_favorite INTEGER NOT NULL DEFAULT 0,
            include_in_pdf INTEGER NOT NULL DEFAULT 0,
            updated_at_utc INTEGER NOT NULL
          )
        ''');
      }

      // v2: Pairing & trusted device metadata
      if (currentVersion < 2) {
        await txn.execute('''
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
            paired_at_utc INTEGER NOT NULL,
            last_seen_at_utc INTEGER,
            revoked_at_utc INTEGER
          )
        ''');
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS pairing_requests (
            invitation_id TEXT PRIMARY KEY,
            pair_id TEXT NOT NULL,
            code_hash_hex TEXT NOT NULL,
            status TEXT NOT NULL,
            attempts INTEGER NOT NULL DEFAULT 0,
            expires_at_utc INTEGER NOT NULL,
            created_at_utc INTEGER NOT NULL
          )
        ''');
      }

      // v3: Encrypted messaging metadata & local decrypted mirror
      if (currentVersion < 3) {
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS message_metadata (
            msg_id TEXT PRIMARY KEY,
            pair_id TEXT NOT NULL,
            sender_device_id TEXT NOT NULL,
            recipient_device_id TEXT NOT NULL,
            sequence_number INTEGER NOT NULL,
            key_version INTEGER NOT NULL,
            direction TEXT NOT NULL,
            status TEXT NOT NULL,
            encrypted_payload_json TEXT NOT NULL,
            created_at_utc INTEGER NOT NULL,
            FOREIGN KEY (pair_id) REFERENCES paired_devices(pair_id) ON DELETE NO ACTION
          )
        ''');
        await txn.execute('''
          CREATE INDEX IF NOT EXISTS idx_msg_pair_seq
          ON message_metadata (pair_id, sequence_number)
        ''');
      }

      // v4: Offline-first Outbox & Inbox + deduplication
      if (currentVersion < 4) {
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS outbox_messages (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            msg_id TEXT NOT NULL UNIQUE,
            pair_id TEXT NOT NULL,
            recipient_device_id TEXT NOT NULL,
            encrypted_envelope TEXT NOT NULL,
            idempotency_key TEXT NOT NULL UNIQUE,
            created_at_utc INTEGER NOT NULL,
            next_retry_at_utc INTEGER NOT NULL,
            retry_count INTEGER NOT NULL DEFAULT 0,
            last_error_code TEXT,
            status TEXT NOT NULL
          )
        ''');
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS processed_messages (
            msg_id TEXT PRIMARY KEY,
            pair_id TEXT NOT NULL,
            sequence_number INTEGER NOT NULL,
            processed_at_utc INTEGER NOT NULL
          )
        ''');
      }

      // v5: Sync state & Undo action history
      if (currentVersion < 5) {
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS sync_state (
            pair_id TEXT PRIMARY KEY,
            last_pull_utc INTEGER,
            last_sequence_seen INTEGER NOT NULL DEFAULT -1
          )
        ''');
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS action_history (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            action_type TEXT NOT NULL,
            delta_json TEXT NOT NULL,
            created_at_utc INTEGER NOT NULL,
            undone INTEGER NOT NULL DEFAULT 0
          )
        ''');
      }

      // v6: Backup metadata & idempotent column check example
      if (currentVersion < 6) {
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS backup_metadata (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            format_version INTEGER NOT NULL,
            kdf_algorithm TEXT NOT NULL,
            cipher_algorithm TEXT NOT NULL,
            created_at_utc INTEGER NOT NULL,
            record_count INTEGER NOT NULL
          )
        ''');
        await _ensureColumnExists(txn, 'day_notes', 'tags', 'TEXT');
      }

      await txn.execute('PRAGMA user_version = $targetVersion');
    });
  }

  /// SQLite lacks ALTER TABLE ... ADD COLUMN IF NOT EXISTS; inspect PRAGMA table_info first.
  static Future<void> _ensureColumnExists(
    DatabaseExecutor db,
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
}
