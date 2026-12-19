import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import '../models/kaza_models.dart';

/// Production offline backup cryptography using RFC 2898 PBKDF2-HMAC-SHA256
/// key derivation, domain-separated encryption/MAC subkeys, SHA-256 CTR stream
/// encryption, and constant-time HMAC-SHA256 authentication.
///
/// Backward-compatible with legacy `kaza_encrypted_v1` (sha256-iter2048) and
/// unencrypted plain JSON backups.
class BackupCryptoService {
  const BackupCryptoService._();

  static const String envelopeType = 'kaza_encrypted_v2';
  static const String legacyEnvelopeType = 'kaza_encrypted_v1';
  static const int defaultPbkdf2Iterations = 20000;
  static const int _minAllowedIterations = 1000;
  static const int _maxAllowedIterations = 200000;

  /// Encrypts a UTF-8 JSON (or CSV) backup payload with PBKDF2-HMAC-SHA256 + HMAC-SHA256.
  static String encryptJson({
    required String plainJson,
    required String passphrase,
    int iterations = defaultPbkdf2Iterations,
    String contentKind = 'json',
  }) {
    final trimmedPass = passphrase.trim();
    if (trimmedPass.length < 4) {
      throw const FormatException('Şifre en az 4 karakter olmalıdır.');
    }
    final safeIterations = iterations.clamp(_minAllowedIterations, _maxAllowedIterations);

    final rng = Random.secure();
    final salt = Uint8List.fromList(List<int>.generate(16, (_) => rng.nextInt(256)));
    final iv = Uint8List.fromList(List<int>.generate(12, (_) => rng.nextInt(256)));

    final masterKey = pbkdf2HmacSha256(
      password: utf8.encode(trimmedPass),
      salt: salt,
      iterations: safeIterations,
      keyLength: 64,
    );
    final encKey = masterKey.sublist(0, 32);
    final macKey = masterKey.sublist(32, 64);

    final plainBytes = utf8.encode(plainJson);
    final cipherBytes = _xorKeystream(plainBytes, encKey, iv);
    final payloadSha256 = sha256.convert(plainBytes).toString().toUpperCase();

    final macInput = <int>[
      ...utf8.encode('$envelopeType|$contentKind|$safeIterations|'),
      ...salt,
      ...iv,
      ...cipherBytes,
    ];
    final macBytes = Hmac(sha256, macKey).convert(macInput).bytes;

    final envelope = {
      'type': envelopeType,
      'kdf': 'pbkdf2-hmac-sha256',
      'iterations': safeIterations,
      'content_kind': contentKind,
      'salt': base64Encode(salt),
      'iv': base64Encode(iv),
      'sha256': payloadSha256,
      'mac': base64Encode(macBytes),
      'data': base64Encode(cipherBytes),
      'created_at': DateTime.now().toIso8601String(),
    };
    return const JsonEncoder.withIndent('  ').convert(envelope);
  }

  /// Encrypts a CSV backup export using the same PBKDF2-HMAC-SHA256 authenticated envelope.
  static String encryptCsv({
    required String csvContent,
    required String passphrase,
  }) {
    return encryptJson(
      plainJson: csvContent,
      passphrase: passphrase,
      contentKind: 'csv',
    );
  }

  /// Decrypts a `kaza_encrypted_v2` (PBKDF2) or legacy `kaza_encrypted_v1` envelope,
  /// verifying HMAC-SHA256 in constant time and checking SHA-256 payload integrity.
  /// Returns [rawJson] untouched when input is an unencrypted plain JSON backup.
  static String decryptIfEncrypted({
    required String rawJson,
    String? passphrase,
  }) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException {
      throw const FormatException('Geçersiz veya bozuk JSON yedek dosyası.');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Geçersiz yedek dosyası biçimi.');
    }

    final type = decoded['type'];
    if (type != envelopeType && type != legacyEnvelopeType) {
      return rawJson;
    }

    final trimmedPass = (passphrase ?? '').trim();
    if (trimmedPass.isEmpty) {
      throw const FormatException('Bu yedek şifreli. Lütfen yedek şifresini girin.');
    }

    if (type == legacyEnvelopeType) {
      return _decryptLegacyV1(decoded, trimmedPass);
    }

    final iterations = (decoded['iterations'] as num?)?.toInt() ?? 0;
    if (iterations < _minAllowedIterations || iterations > _maxAllowedIterations) {
      throw const FormatException('Şifreleme parametreleri geçersiz veya değiştirilmiş.');
    }

    final contentKind = (decoded['content_kind'] as String?) ?? 'json';
    final Uint8List salt;
    final Uint8List iv;
    final Uint8List macExpected;
    final Uint8List cipherBytes;
    try {
      salt = base64Decode(decoded['salt'] as String);
      iv = base64Decode(decoded['iv'] as String);
      macExpected = base64Decode(decoded['mac'] as String);
      cipherBytes = base64Decode(decoded['data'] as String);
    } catch (_) {
      throw const FormatException('Şifreli yedek verisi bozulmuş.');
    }

    if (salt.length < 16 || iv.length < 12 || macExpected.length != 32) {
      throw const FormatException('Yedek dosyası bütünlük alanları geçersiz.');
    }

    final masterKey = pbkdf2HmacSha256(
      password: utf8.encode(trimmedPass),
      salt: salt,
      iterations: iterations,
      keyLength: 64,
    );
    final encKey = masterKey.sublist(0, 32);
    final macKey = masterKey.sublist(32, 64);

    final macInput = <int>[
      ...utf8.encode('$envelopeType|$contentKind|$iterations|'),
      ...salt,
      ...iv,
      ...cipherBytes,
    ];
    final macActual = Hmac(sha256, macKey).convert(macInput).bytes;

    if (!_constantTimeEquals(macExpected, macActual)) {
      throw const FormatException(
        'Şifre hatalı veya yedek dosyası üzerinde oynanmış (HMAC doğrulaması başarısız).',
      );
    }

    final plainBytes = _xorKeystream(cipherBytes, encKey, iv);
    final expectedSha = ((decoded['sha256'] as String?) ?? '').toUpperCase();
    if (expectedSha.isNotEmpty) {
      final actualSha = sha256.convert(plainBytes).toString().toUpperCase();
      if (!_constantTimeEquals(utf8.encode(expectedSha), utf8.encode(actualSha))) {
        throw const FormatException(
          'Yedek bütünlük özeti (SHA-256) uyuşmuyor; dosya reddedildi.',
        );
      }
    }

    try {
      return utf8.decode(plainBytes);
    } on FormatException {
      throw const FormatException('Çözülen yedek metni geçerli UTF-8 değil.');
    }
  }

  static String _decryptLegacyV1(Map<String, dynamic> decoded, String trimmedPass) {
    final List<int> salt;
    final List<int> macExpected;
    final List<int> cipherBytes;
    try {
      salt = base64Decode(decoded['salt'] as String);
      macExpected = base64Decode(decoded['mac'] as String);
      cipherBytes = base64Decode(decoded['data'] as String);
    } catch (_) {
      throw const FormatException('Eski sürüm yedek verisi bozulmuş.');
    }

    final encKey = _deriveLegacyKey(trimmedPass, salt, 'enc');
    final macKey = _deriveLegacyKey(trimmedPass, salt, 'mac');
    final macActual = Hmac(sha256, macKey).convert([...salt, ...cipherBytes]).bytes;

    if (!_constantTimeEquals(macExpected, macActual)) {
      throw const FormatException('Şifre hatalı veya eski yedek dosyası bozulmuş.');
    }

    final plainBytes = _xorKeystream(cipherBytes, encKey, salt);
    return utf8.decode(plainBytes);
  }

  static bool isEncryptedEnvelope(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return false;
      return decoded['type'] == envelopeType || decoded['type'] == legacyEnvelopeType;
    } catch (_) {
      return false;
    }
  }

  static String computeSha256Hex(String content) {
    return sha256.convert(utf8.encode(content)).toString().toUpperCase();
  }

  /// Standard RFC 2898 PBKDF2-HMAC-SHA256 implementation using `package:crypto`.
  static Uint8List pbkdf2HmacSha256({
    required List<int> password,
    required List<int> salt,
    required int iterations,
    required int keyLength,
  }) {
    final hmac = Hmac(sha256, password);
    const hashLen = 32;
    final numBlocks = (keyLength / hashLen).ceil();
    final derived = BytesBuilder(copy: false);

    for (int blockIndex = 1; blockIndex <= numBlocks; blockIndex += 1) {
      final blockSalt = <int>[
        ...salt,
        (blockIndex >> 24) & 0xFF,
        (blockIndex >> 16) & 0xFF,
        (blockIndex >> 8) & 0xFF,
        blockIndex & 0xFF,
      ];
      var u = hmac.convert(blockSalt).bytes;
      final t = Uint8List.fromList(u);

      for (int i = 1; i < iterations; i += 1) {
        u = hmac.convert(u).bytes;
        for (int j = 0; j < hashLen; j += 1) {
          t[j] ^= u[j];
        }
      }
      derived.add(t);
    }

    return Uint8List.sublistView(derived.toBytes(), 0, keyLength);
  }

  /// Deterministic verification summary fingerprint for offline backup checks.
  static VerificationSummary buildVerificationSummary({
    required DebtSettings settings,
    required Map<String, PrayerMark> marks,
    required Map<int, DayNote> notes,
  }) {
    final sortedKeys = marks.keys.toList()..sort();
    final canonicalBuffer = StringBuffer()
      ..write(settings.totalDebtDays)
      ..write('|')
      ..write(settings.dailyTarget)
      ..write('|')
      ..write(settings.includeVitir ? 1 : 0)
      ..write('|');
    for (final k in sortedKeys) {
      final m = marks[k]!;
      canonicalBuffer
        ..write(k)
        ..write('@')
        ..write(m.markedAtEpochMs)
        ..write(';');
    }
    final noteKeys = notes.keys.toList()..sort();
    for (final nk in noteKeys) {
      final n = notes[nk]!;
      canonicalBuffer
        ..write('N')
        ..write(nk)
        ..write(':')
        ..write(n.note.length)
        ..write('#')
        ..write(n.tagsCsv)
        ..write(';');
    }

    final digest = sha256.convert(utf8.encode(canonicalBuffer.toString())).toString().toUpperCase();
    final shortCode = '${digest.substring(0, 4)}-${digest.substring(4, 8)}-${digest.substring(8, 12)}';

    return VerificationSummary(
      fingerprint: digest,
      shortCode: shortCode,
      totalMarks: marks.length,
      totalNotes: notes.length,
      generatedAtIso: DateTime.now().toIso8601String(),
    );
  }

  static String buildCsv({
    required Map<String, PrayerMark> marks,
    required Map<int, DayNote> notes,
  }) {
    final lines = <String>['gun,vakit,kutu,renk_hex,isaretlenme_iso,etiketler,not'];
    final sorted = marks.values.toList()
      ..sort((a, b) {
        final d = a.dayNumber.compareTo(b.dayNumber);
        if (d != 0) return d;
        final p = a.prayer.index.compareTo(b.prayer.index);
        if (p != 0) return p;
        return a.slotIndex.compareTo(b.slotIndex);
      });

    for (final m in sorted) {
      final iso = DateTime.fromMillisecondsSinceEpoch(m.markedAtEpochMs).toIso8601String();
      final hex = '#${(m.colorHex & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
      final note = notes[m.dayNumber];
      final noteText = (note?.note ?? '').replaceAll('"', '""');
      final tagsText = (note?.tagsCsv ?? '').replaceAll('"', '""');
      lines.add('${m.dayNumber},${m.prayer.label},${m.slotIndex + 1},$hex,$iso,"$tagsText","$noteText"');
    }
    return lines.join('\n');
  }

  static bool isBackupOverdue(DebtSettings settings, {DateTime? now}) {
    if (settings.backupReminderDays <= 0) return false;
    if (settings.lastBackupEpochMs <= 0) return true;
    final ref = now ?? DateTime.now();
    final last = DateTime.fromMillisecondsSinceEpoch(settings.lastBackupEpochMs);
    return ref.difference(last).inDays >= settings.backupReminderDays;
  }

  static List<int> _deriveLegacyKey(String passphrase, List<int> salt, String purpose) {
    List<int> block = sha256
        .convert([...utf8.encode('$purpose|'), ...utf8.encode(passphrase), ...salt])
        .bytes;
    for (int i = 0; i < 2048; i += 1) {
      block = sha256.convert([...block, ...salt, i & 0xFF, (i >> 8) & 0xFF]).bytes;
    }
    return block;
  }

  static Uint8List _xorKeystream(List<int> input, List<int> key, List<int> nonce) {
    final output = Uint8List(input.length);
    int offset = 0;
    int counter = 0;
    while (offset < input.length) {
      final counterBytes = [
        (counter >> 24) & 0xFF,
        (counter >> 16) & 0xFF,
        (counter >> 8) & 0xFF,
        counter & 0xFF,
      ];
      final block = sha256.convert([...key, ...nonce, ...counterBytes]).bytes;
      for (int i = 0; i < block.length && offset < input.length; i += 1, offset += 1) {
        output[offset] = input[offset] ^ block[i];
      }
      counter += 1;
    }
    return output;
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i += 1) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
