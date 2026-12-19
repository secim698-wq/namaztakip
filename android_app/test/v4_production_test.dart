import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaza_namazi_takip/domain/usecases/kaza_usecases.dart';
import 'package:kaza_namazi_takip/models/kaza_models.dart';
import 'package:kaza_namazi_takip/services/backup_crypto_service.dart';
import 'package:kaza_namazi_takip/services/notification_service.dart';

void main() {
  group('BackupCryptoService v2 (PBKDF2-HMAC-SHA256)', () {
    test('round-trips JSON payload with PBKDF2 envelope', () {
      const sample = '{"schema_version":4,"marks":[{"day_number":1}]}';
      final encrypted = BackupCryptoService.encryptJson(
        plainJson: sample,
        passphrase: 'nazdar-secret-pass',
        iterations: 1500,
      );
      final map = jsonDecode(encrypted) as Map<String, dynamic>;
      expect(map['type'], equals('kaza_encrypted_v2'));
      expect(map['kdf'], equals('pbkdf2-hmac-sha256'));

      final decrypted = BackupCryptoService.decryptIfEncrypted(
        rawJson: encrypted,
        passphrase: 'nazdar-secret-pass',
      );
      expect(decrypted, equals(sample));
    });

    test('round-trips encrypted CSV payload', () {
      const csv = 'gun,vakit,kutu,renk_hex,tarih_iso,not,etiketler\n1,sabah,1,881337,2026-01-01,test,dua';
      final encrypted = BackupCryptoService.encryptCsv(
        csvContent: csv,
        passphrase: 'csv-pass-2026',
      );
      final decrypted = BackupCryptoService.decryptIfEncrypted(
        rawJson: encrypted,
        passphrase: 'csv-pass-2026',
      );
      expect(decrypted, equals(csv));
    });

    test('rejects wrong passphrase and tampered ciphertext', () {
      const sample = '{"schema_version":4,"marks":[]}';
      final encrypted = BackupCryptoService.encryptJson(
        plainJson: sample,
        passphrase: 'correct-password',
        iterations: 1000,
      );

      expect(
        () => BackupCryptoService.decryptIfEncrypted(
          rawJson: encrypted,
          passphrase: 'wrong-password',
        ),
        throwsFormatException,
      );

      final tamperedMap = jsonDecode(encrypted) as Map<String, dynamic>;
      final cipherBytes = base64Decode(tamperedMap['data'] as String);
      cipherBytes[0] = cipherBytes[0] ^ 0xFF;
      tamperedMap['data'] = base64Encode(cipherBytes);

      expect(
        () => BackupCryptoService.decryptIfEncrypted(
          rawJson: jsonEncode(tamperedMap),
          passphrase: 'correct-password',
        ),
        throwsFormatException,
      );
    });

    test('rejects SHA-256 mismatch even if HMAC passes', () {
      const sample = '{"schema_version":4,"marks":[]}';
      final encrypted = BackupCryptoService.encryptJson(
        plainJson: sample,
        passphrase: 'hash-check-pass',
        iterations: 1000,
      );
      final tamperedMap = jsonDecode(encrypted) as Map<String, dynamic>;
      tamperedMap['sha256'] = '0' * 64;

      expect(
        () => BackupCryptoService.decryptIfEncrypted(
          rawJson: jsonEncode(tamperedMap),
          passphrase: 'hash-check-pass',
        ),
        throwsFormatException,
      );
    });

    test('remains backward compatible with legacy kaza_encrypted_v1 backups', () {
      const sample = '{"schema_version":3,"marks":[]}';
      const pass = 'legacy-pass';
      final salt = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));

      List<int> deriveLegacy(String purpose) {
        List<int> block = sha256
            .convert(<int>[...utf8.encode('$purpose|'), ...utf8.encode(pass), ...salt])
            .bytes;
        for (int i = 0; i < 2048; i += 1) {
          block = sha256
              .convert(<int>[...block, ...salt, i & 0xFF, (i >> 8) & 0xFF])
              .bytes;
        }
        return block;
      }

      final encKey = deriveLegacy('enc');
      final macKey = deriveLegacy('mac');

      final plainBytes = utf8.encode(sample);
      final cipher = Uint8List(plainBytes.length);
      int offset = 0;
      int counter = 0;
      while (offset < plainBytes.length) {
        final block = sha256
            .convert(<int>[
              ...encKey,
              ...salt,
              (counter >> 24) & 0xFF,
              (counter >> 16) & 0xFF,
              (counter >> 8) & 0xFF,
              counter & 0xFF,
            ])
            .bytes;
        for (int i = 0; i < block.length && offset < plainBytes.length; i += 1) {
          cipher[offset] = plainBytes[offset] ^ block[i];
          offset += 1;
        }
        counter += 1;
      }
      final mac = Hmac(sha256, macKey).convert(<int>[...salt, ...cipher]).bytes;
      final legacyEnvelope = jsonEncode({
        'type': 'kaza_encrypted_v1',
        'salt': base64Encode(salt),
        'mac': base64Encode(mac),
        'data': base64Encode(cipher),
      });

      final decrypted = BackupCryptoService.decryptIfEncrypted(
        rawJson: legacyEnvelope,
        passphrase: pass,
      );
      expect(decrypted, equals(sample));
    });
  });

  group('NotificationService timezone fallback', () {
    test('falls back to Europe/Istanbul for invalid zone identifier', () {
      final resolved = NotificationService.resolveSafeTimezone(
        preferredTimezone: 'Invalid/NonExistent_Zone',
      );
      expect(resolved, equals('Europe/Istanbul'));
    });
  });

  group('Domain Use Cases & v4 Models', () {
    test('CalculateDebtPlanUseCase.fromDateRange deducts travel and excused days', () {
      const useCase = CalculateDebtPlanUseCase();
      final result = useCase.fromDateRange(
        startDate: DateTime(2020, 1, 1),
        endDate: DateTime(2022, 1, 1),
        travelDays: 30,
        excusedDays: 20,
        dailyTargetSlots: 3,
        includeVitir: true,
        now: DateTime(2026, 1, 1),
      );
      expect(result.grossDays, greaterThan(0));
      expect(result.deductedDays, equals(50));
      expect(result.netDebtDays, equals(result.grossDays - 50));
      expect(result.totalPrayers, equals(result.netDebtDays * 6));
      expect(result.simulations.length, greaterThanOrEqualTo(3));
    });

    test('ResolveIslamicProfileUseCase detects special Islamic days and Friday', () {
      const useCase = ResolveIslamicProfileUseCase();
      // 2026-03-16 is Kadir Gecesi / Ramazan in IslamicCalendarService
      final kadir = useCase(date: DateTime(2026, 3, 16));
      expect(kadir, isNotNull);

      // 2026-03-20 is Friday and Ramazan Bayramı
      final bayram = useCase(date: DateTime(2026, 3, 20));
      expect(bayram, isNotNull);

      // Regular Friday (2026-05-01 is Friday)
      final friday = useCase(date: DateTime(2026, 5, 1));
      expect(friday, isNotNull);
      expect(friday!.kind, equals('cuma'));
    });

    test('DayNote tags CSV serialization and SavedSimulation mapping work cleanly', () {
      final note = DayNote.fromMap({
        'day_number': 42,
        'note': 'Sabah kaza tamamlandı',
        'updated_at': 1700000000000,
        'tags': 'ramazan, dua, ,sefer',
      });
      expect(note.tags, equals(['ramazan', 'dua', 'sefer']));
      expect(note.tagsCsv, equals('ramazan,dua,sefer'));
      expect(note.toMap()['tags'], equals('ramazan,dua,sefer'));

      const sim = SavedSimulation(
        id: 7,
        label: '2000 Günlük Plan',
        totalDebtDays: 2000,
        dailyTarget: 3,
        extraPrayersPerDay: 2,
        estimatedFinishIso: '2027-06-15T00:00:00.000',
        createdAtEpochMs: 1700000000000,
      );
      final restored = SavedSimulation.fromMap(sim.toMap());
      expect(restored.id, equals(7));
      expect(restored.label, equals('2000 Günlük Plan'));
      expect(restored.extraPrayersPerDay, equals(2));
    });

    test('DebtSettings applies v4 defaults when legacy v3 map lacks new columns', () {
      final settings = DebtSettings.fromMap({
        'total_debt_days': 1883,
        'daily_target': 3,
      });
      expect(settings.totalDebtDays, equals(1883));
      expect(settings.autoLockTimeoutSeconds, equals(30));
      expect(settings.secureScreenEnabled, isTrue);
    });
  });
}
