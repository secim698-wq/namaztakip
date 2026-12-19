import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaza_namazi_takip/core/crypto/e2ee_crypto_service.dart';
import 'package:kaza_namazi_takip/domain/usecases/kaza_usecases.dart';
import 'package:kaza_namazi_takip/features/messaging/messaging_transport.dart';
import 'package:kaza_namazi_takip/features/messaging/pairing_and_outbox_service.dart';
import 'package:kaza_namazi_takip/services/notification_service.dart';

void main() {
  group('E2EE Cryptography & Replay Protection', () {
    test('X25519 + HKDF + AES-256-GCM + Ed25519 round-trip and safety fingerprint match', () async {
      final crypto = E2eeCryptoService();
      final alice = await crypto.generateDeviceIdentity(
        deviceId: 'alice-dev-1',
        deviceName: 'Alice',
      );
      final bob = await crypto.generateDeviceIdentity(
        deviceId: 'bob-dev-1',
        deviceName: 'Bob',
      );

      final fpAlice = await crypto.computeSafetyFingerprint(
        local: alice.publicBundle,
        remote: bob.publicBundle,
      );
      final fpBob = await crypto.computeSafetyFingerprint(
        local: bob.publicBundle,
        remote: alice.publicBundle,
      );
      expect(fpAlice, equals(fpBob));

      final aliceKey = await crypto.derivePairKey(
        localX25519KeyPair: alice.x25519KeyPair,
        remoteX25519PublicKeyB64: bob.publicBundle.x25519PublicKeyB64,
        pairId: 'pair-1',
        keyVersion: 1,
      );
      final bobKey = await crypto.derivePairKey(
        localX25519KeyPair: bob.x25519KeyPair,
        remoteX25519PublicKeyB64: alice.publicBundle.x25519PublicKeyB64,
        pairId: 'pair-1',
        keyVersion: 1,
      );

      final envelope = await crypto.encryptEnvelope(
        msgId: 'msg-001',
        pairId: 'pair-1',
        sender: alice,
        recipientDeviceId: bob.deviceId,
        sequenceNumber: 0,
        keyVersion: 1,
        pairKey: aliceKey,
        payload: const {'type': 'dua', 'text': 'Allah kabul etsin'},
      );

      final envelopeJson = envelope.toJson();
      expect(envelopeJson.containsKey('body'), isFalse);
      expect(envelopeJson.containsKey('messageType'), isFalse);

      final decrypted = await crypto.decryptEnvelope(
        envelope: envelope,
        pairKey: bobKey,
        senderEd25519PublicKeyB64: alice.publicBundle.ed25519PublicKeyB64,
      );
      expect(decrypted['type'], equals('dua'));
      expect(decrypted['text'], equals('Allah kabul etsin'));

      final tampered = EncryptedEnvelope(
        msgId: envelope.msgId,
        pairId: envelope.pairId,
        senderDeviceId: envelope.senderDeviceId,
        recipientDeviceId: envelope.recipientDeviceId,
        sequenceNumber: envelope.sequenceNumber + 1,
        keyVersion: envelope.keyVersion,
        ciphertext: envelope.ciphertext,
        nonce: envelope.nonce,
        tag: envelope.tag,
        signature: envelope.signature,
        ts: envelope.ts,
      );
      expect(
        () => crypto.decryptEnvelope(
          envelope: tampered,
          pairKey: bobKey,
          senderEd25519PublicKeyB64: alice.publicBundle.ed25519PublicKeyB64,
        ),
        throwsA(isA<E2eeVerificationException>()),
      );
    });

    test('Offline outbox flushes idempotently and ReplayGuard rejects duplicates', () async {
      final crypto = E2eeCryptoService();
      final transport = LocalMemoryMessagingTransport();
      final sessionA = SecureMessagingSession(crypto: crypto, transport: transport);
      final sessionB = SecureMessagingSession(crypto: crypto, transport: transport);

      final alice = await crypto.generateDeviceIdentity(
        deviceId: 'a-1',
        deviceName: 'Device A',
      );
      final bob = await crypto.generateDeviceIdentity(
        deviceId: 'b-1',
        deviceName: 'Device B',
      );

      final env = await sessionA.enqueueMessage(
        pairId: 'pair-sync',
        localIdentity: alice,
        peerBundle: bob.publicBundle,
        type: EncryptedMessageType.tesvik,
        text: 'Bugünkü hedefe devam!',
        isOnline: false,
      );
      expect(sessionA.outbox.length, equals(1));
      expect(transport.storedCount, equals(0));

      final flushed = await sessionA.flushOutbox();
      expect(flushed, equals(1));
      expect(sessionA.outbox, isEmpty);

      // Re-sending same envelope stays idempotent.
      await transport.sendEnvelope(env);
      expect(transport.storedCount, equals(1));

      final received = await sessionB.pullAndDecrypt(
        pairId: 'pair-sync',
        localIdentity: bob,
        peerBundle: alice.publicBundle,
        afterSequenceExclusive: -1,
      );
      expect(received.length, equals(1));
      expect(received.first.text, equals('Bugünkü hedefe devam!'));

      final duplicatePull = await sessionB.pullAndDecrypt(
        pairId: 'pair-sync',
        localIdentity: bob,
        peerBundle: alice.publicBundle,
        afterSequenceExclusive: -1,
      );
      expect(duplicatePull, isEmpty);
    });

    test('OutboxBackoffPolicy grows exponentially and caps at maxDelayMs', () {
      const policy = OutboxBackoffPolicy(
        baseDelayMs: 1000,
        maxDelayMs: 8000,
        maxJitterMs: 0,
      );
      final rng = Random(42);
      expect(policy.nextDelayMs(0, random: rng), equals(1000));
      expect(policy.nextDelayMs(1, random: rng), equals(2000));
      expect(policy.nextDelayMs(2, random: rng), equals(4000));
      expect(policy.nextDelayMs(5, random: rng), equals(8000));
    });
  });

  group('Notifications & DST Safety', () {
    test('Quiet hours handle daytime and overnight windows', () {
      expect(
        NotificationService.isInQuietHours(
          hour: 23,
          quietStartHour: 22,
          quietEndHour: 7,
        ),
        isTrue,
      );
      expect(
        NotificationService.isInQuietHours(
          hour: 3,
          quietStartHour: 22,
          quietEndHour: 7,
        ),
        isTrue,
      );
      expect(
        NotificationService.isInQuietHours(
          hour: 12,
          quietStartHour: 22,
          quietEndHour: 7,
        ),
        isFalse,
      );
    });

    test('CalculateDebtPlanUseCase.fromDateRange computes exact span across DST dates', () {
      const useCase = CalculateDebtPlanUseCase();
      final result = useCase.fromDateRange(
        startDate: DateTime(2023, 3, 28),
        endDate: DateTime(2026, 3, 30),
        dailyTargetSlots: 1,
      );
      expect(result.grossDays, equals(1095));
    });
  });
}
