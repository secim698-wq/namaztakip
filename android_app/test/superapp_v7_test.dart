import 'dart:convert';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaza_namazi_takip/core/crypto/e2ee_crypto_service.dart';
import 'package:kaza_namazi_takip/core/logging/structured_logger.dart';
import 'package:kaza_namazi_takip/features/games/game_models.dart';
import 'package:kaza_namazi_takip/features/messaging/messaging_transport.dart';
import 'package:kaza_namazi_takip/features/messaging/pairing_and_outbox_service.dart';
import 'package:kaza_namazi_takip/features/prayer/mersin_daily_prayer_refresh_service.dart';
import 'package:kaza_namazi_takip/features/prayer/solar_calculation_service.dart';
import 'package:kaza_namazi_takip/services/mersin_prayer_times_service.dart';

class _MemStore implements PrayerTimesKeyValueStore {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }
}

String _apiJsonFromSolar(DateTime utcDate, {int offsetMaghribMin = 0}) {
  final calc = SolarCalculationService.calculateMersinTimes(
    anyDateInMersin: utcDate,
  );
  String fmt(MersinPrayerSlot slot, {int addMin = 0}) {
    final t = calc[slot]!;
    final total = (t.hour * 60 + t.minute + addMin) % 1440;
    final hh = (total ~/ 60).toString().padLeft(2, '0');
    final mm = (total % 60).toString().padLeft(2, '0');
    return '$hh:$mm (+03)';
  }

  return jsonEncode({
    'code': 200,
    'data': {
      'timings': {
        'Fajr': fmt(MersinPrayerSlot.fajr),
        'Sunrise': fmt(MersinPrayerSlot.sunrise),
        'Dhuhr': fmt(MersinPrayerSlot.dhuhr),
        'Asr': fmt(MersinPrayerSlot.asr),
        'Maghrib': fmt(MersinPrayerSlot.maghrib, addMin: offsetMaghribMin),
        'Isha': fmt(MersinPrayerSlot.isha),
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
        'method': {'name': 'Diyanet İşleri Başkanlığı, Turkey'},
      },
    },
  });
}

void main() {
  group('Mersin Europe/Istanbul Timezone Lock & 00:01 Refresh', () {
    test('dateKey and next 00:01 duration ignore foreign UTC offsets', () {
      // 2026-12-19 22:30 UTC == 2026-12-20 01:30 in Mersin (UTC+3)
      final utc = DateTime.utc(2026, 12, 19, 22, 30);
      expect(SolarCalculationService.mersinDateKey(utc), equals('2026-12-20'));

      // 2026-12-19 20:59 UTC == 2026-12-19 23:59 in Mersin -> 2 min until 00:01
      final beforeMidnightUtc = DateTime.utc(2026, 12, 19, 20, 59);
      final wait = SolarCalculationService.durationUntilNextRefresh(
        beforeMidnightUtc,
      );
      expect(wait.inMinutes, equals(2));
    });

    test('deduplicates same-day requests and rejects >2 min solar deviation', () async {
      final store = _MemStore();
      final dayUtc = DateTime.utc(2026, 12, 20, 9, 0);
      int calls = 0;
      int maghribOffset = 0;
      DateTime? serverDate;

      final service = MersinDailyPrayerRefreshService(
        store: store,
        nowProvider: () => dayUtc,
        httpFetcher: (_) async {
          calls += 1;
          return (
            body: _apiJsonFromSolar(dayUtc, offsetMaghribMin: maghribOffset),
            serverDateUtc: serverDate,
          );
        },
      );

      final first = await service.checkAndRefreshIfNeeded();
      expect(first.hasData, isTrue);
      expect(first.hasDeviationWarning, isFalse);
      expect(calls, equals(1));

      // Duplicate same-day call must hit cache/memory lock.
      final second = await service.checkAndRefreshIfNeeded();
      expect(second.hasData, isTrue);
      expect(calls, equals(1));

      // Forced call with corrupted 12-min deviation must NOT overwrite verified cache.
      maghribOffset = 12;
      serverDate = dayUtc.add(const Duration(minutes: 5));
      final bad = await service.checkAndRefreshIfNeeded(force: true);
      expect(bad.hasDeviationWarning, isTrue);
      expect(bad.isFromCache, isTrue);
      expect(bad.hasClockSkewWarning, isTrue);
      expect(
        bad.timings?[MersinPrayerSlot.maghrib]?.formatted,
        equals(first.timings?[MersinPrayerSlot.maghrib]?.formatted),
      );
    });

    test('calculates valid Qibla bearing for Mersin (~160-170 degrees)', () {
      final bearing = SolarCalculationService.calculateQiblaBearing();
      expect(bearing, greaterThan(155.0));
      expect(bearing, lessThan(170.0));
    });
  });

  group('E2EE v2 Hardening, Replay Persistence & Key Rotation', () {
    test('supports v2 roundtrip, rejects tampered schema, and persists replay guard', () async {
      final crypto = E2eeCryptoService();
      final transport = LocalMemoryMessagingTransport();
      final alice = await crypto.generateDeviceIdentity(
        deviceId: 'alice-dev',
        deviceName: 'Alice',
      );
      final bob = await crypto.generateDeviceIdentity(
        deviceId: 'bob-dev',
        deviceName: 'Bob',
      );

      final aliceSession = SecureMessagingSession(
        crypto: crypto,
        transport: transport,
      );
      final bobSession = SecureMessagingSession(
        crypto: crypto,
        transport: transport,
      );

      final env = await aliceSession.enqueueMessage(
        pairId: 'pair-1',
        localIdentity: alice,
        peerBundle: bob.publicBundle,
        type: EncryptedMessageType.gameInvite,
        text: 'XOX davet',
        isOnline: true,
      );
      expect(env.protocolVersion, equals(2));

      final delivered = await bobSession.pullAndDecrypt(
        pairId: 'pair-1',
        localIdentity: bob,
        peerBundle: alice.publicBundle,
        afterSequenceExclusive: -1,
      );
      expect(delivered.length, equals(1));
      expect(delivered.first.type, equals(EncryptedMessageType.gameInvite));

      // Export & import ReplayGuard into a fresh session (simulating app restart).
      final snapshot = bobSession.exportReplaySnapshot();
      final bobRestarted = SecureMessagingSession(
        crypto: crypto,
        transport: transport,
      )..importReplaySnapshot(snapshot);

      final replayed = await bobRestarted.pullAndDecrypt(
        pairId: 'pair-1',
        localIdentity: bob,
        peerBundle: alice.publicBundle,
        afterSequenceExclusive: -1,
      );
      expect(replayed, isEmpty);

      // Corrupt schema throws E2eeVerificationException.
      final badJson = env.toJson()..['protocolVersion'] = 99;
      expect(
        () => EncryptedEnvelope.fromJson(badJson),
        throwsA(isA<E2eeVerificationException>()),
      );

      // Key rotation increments version; revocation blocks sending.
      expect(aliceSession.rotateKeyVersion(), equals(2));
      aliceSession.revokeDevice(bob.deviceId);
      await expectLater(
        () => aliceSession.enqueueMessage(
          pairId: 'pair-1',
          localIdentity: alice,
          peerBundle: bob.publicBundle,
          type: EncryptedMessageType.text,
          text: 'blocked',
        ),
        throwsA(isA<E2eeVerificationException>()),
      );
    });
  });

  group('StructuredLogger PII Masking & Mini-Games Engines', () {
    test('redacts email, password, pin, and base64 blobs', () {
      final redacted = StructuredLogger.redact(
        'user=ayhan@example.com password=SecretPass!99 pin=1234 '
        'blob=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
      );
      expect(redacted, isNot(contains('ayhan@example.com')));
      expect(redacted, isNot(contains('SecretPass!99')));
      expect(redacted, isNot(contains('1234')));
      expect(redacted, contains('[EMAIL_MASKED]'));
      expect(redacted, contains('password=[MASKED]'));
      expect(redacted, contains('pin=[MASKED]'));
      expect(redacted, contains('[KEY_OR_BLOB_MASKED]'));
    });

    test('2048 merges adjacent equal tiles and TicTacToe AI blocks loss', () {
      final g = Game2048Engine(random: Random(7));
      g.board = [
        2, 2, 0, 0,
        0, 0, 0, 0,
        0, 0, 0, 0,
        0, 0, 0, 0,
      ];
      g.score = 0;
      final moved = g.move(SwipeDir.left);
      expect(moved, isTrue);
      expect(g.board[0], equals(4));
      expect(g.score, equals(4));

      final xox = TicTacToeEngine();
      xox.playPlayer(0);
      expect(xox.cells[0], equals('X'));
      expect(xox.cells.contains('O'), isTrue);
    });
  });
}
