import 'package:flutter_test/flutter_test.dart';
import 'package:kaza_namazi_takip/core/crypto/device_identity_service.dart';
import 'package:kaza_namazi_takip/core/crypto/e2ee_cipher_service.dart';
import 'package:kaza_namazi_takip/core/crypto/envelope_serializer.dart';
import 'package:kaza_namazi_takip/core/result/result.dart';
import 'package:kaza_namazi_takip/features/messaging/messaging_transport.dart';
import 'package:kaza_namazi_takip/features/prayer_tracking/kaza_controller.dart';

void main() {
  group('KazaController invariants', () {
    test('clamps over-deduction and supports deterministic undo', () {
      final ctrl = KazaController(
        initialDebt: {PrayerType.sabah: 5, PrayerType.ogle: 5},
      );

      final applied = ctrl.applyDelta({PrayerType.sabah: 10, PrayerType.ogle: 2});
      expect(applied[PrayerType.sabah], 5);
      expect(applied[PrayerType.ogle], 2);
      expect(ctrl.snapshot.remainingFor(PrayerType.sabah), 0);
      expect(ctrl.snapshot.remainingFor(PrayerType.ogle), 3);

      expect(ctrl.undoLastAction(), isTrue);
      expect(ctrl.snapshot.remainingFor(PrayerType.sabah), 5);
      expect(ctrl.snapshot.remainingFor(PrayerType.ogle), 5);
      expect(ctrl.undoLastAction(), isFalse);
    });
  });

  group('ReplayProtectionService & EnvelopeSerializer', () {
    test('rejects duplicate message IDs and out-of-window sequence numbers', () {
      final guard = ReplayProtectionService(maxWindowSize: 4);
      expect(guard.isReplayOrDuplicate(msgId: 'm1', sequenceNumber: 10), isFalse);
      guard.recordAccepted(msgId: 'm1', sequenceNumber: 10);

      expect(guard.isReplayOrDuplicate(msgId: 'm1', sequenceNumber: 11), isTrue);
      expect(guard.isReplayOrDuplicate(msgId: 'm2', sequenceNumber: 5), isTrue);
      expect(guard.isReplayOrDuplicate(msgId: 'm3', sequenceNumber: 9), isFalse);
    });

    test('rejects unsupported protocol versions safely', () {
      const serializer = EnvelopeSerializer();
      final res = serializer.deserialize({
        'protocolVersion': 99,
        'envelopeVersion': 1,
      });
      expect(res.isFailure, isTrue);
      expect((res as Err).failure, isA<ValidationFailure>());
    });
  });

  group('Message status state machine', () {
    test('blocks illegal state transitions', () {
      expect(canTransitionMessageStatus(MessageStatus.queued, MessageStatus.encrypting), isTrue);
      expect(canTransitionMessageStatus(MessageStatus.queued, MessageStatus.read), isFalse);
      expect(canTransitionMessageStatus(MessageStatus.deleted, MessageStatus.sent), isFalse);
    });
  });

  group('RetryPolicy', () {
    test('stops retrying non-retryable failures and caps retry count', () {
      final policy = RetryPolicy(maxRetries: 3);
      expect(policy.shouldRetry(retryCount: 0, isRetryableFailure: false), isFalse);
      expect(policy.shouldRetry(retryCount: 3, isRetryableFailure: true), isFalse);
      expect(policy.shouldRetry(retryCount: 2, isRetryableFailure: true), isTrue);
    });
  });
}
