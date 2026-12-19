import 'dart:math';

import '../../core/crypto/envelope_serializer.dart';
import '../../core/result/result.dart';

enum MessageStatus {
  queued,
  encrypting,
  pendingUpload,
  sent,
  delivered,
  read,
  failed,
  expired,
  revoked,
  deleted,
}

/// Finite state machine enforcing legal message status transitions.
const Map<MessageStatus, Set<MessageStatus>> kAllowedMessageTransitions = {
  MessageStatus.queued: {MessageStatus.encrypting, MessageStatus.failed, MessageStatus.deleted},
  MessageStatus.encrypting: {MessageStatus.pendingUpload, MessageStatus.failed},
  MessageStatus.pendingUpload: {MessageStatus.sent, MessageStatus.failed, MessageStatus.expired, MessageStatus.revoked},
  MessageStatus.sent: {MessageStatus.delivered, MessageStatus.read, MessageStatus.deleted},
  MessageStatus.delivered: {MessageStatus.read, MessageStatus.deleted},
  MessageStatus.read: {MessageStatus.deleted},
  MessageStatus.failed: {MessageStatus.pendingUpload, MessageStatus.expired, MessageStatus.deleted},
  MessageStatus.expired: {MessageStatus.deleted},
  MessageStatus.revoked: {MessageStatus.deleted},
  MessageStatus.deleted: {},
};

bool canTransitionMessageStatus(MessageStatus from, MessageStatus to) {
  return kAllowedMessageTransitions[from]?.contains(to) ?? false;
}

/// Exponential backoff with jitter for offline-first Outbox retry policy.
class RetryPolicy {
  RetryPolicy({
    this.maxRetries = 8,
    this.baseDelay = const Duration(seconds: 5),
    this.maxDelay = const Duration(minutes: 30),
    Random? random,
  }) : _random = random ?? Random.secure();

  final int maxRetries;
  final Duration baseDelay;
  final Duration maxDelay;
  final Random _random;

  bool shouldRetry({required int retryCount, required bool isRetryableFailure}) {
    return isRetryableFailure && retryCount < maxRetries;
  }

  Duration computeNextDelay(int retryCount) {
    final expMs = baseDelay.inMilliseconds * (1 << retryCount.clamp(0, 12));
    final cappedMs = expMs.clamp(baseDelay.inMilliseconds, maxDelay.inMilliseconds);
    final jitterFactor = 0.75 + (_random.nextDouble() * 0.5);
    return Duration(milliseconds: (cappedMs * jitterFactor).round());
  }
}

/// Abstract relay transport. Firebase/Firestore is one implementation;
/// domain/messaging NEVER imports Firestore directly.
abstract interface class MessagingTransport {
  Future<Result<void>> uploadEnvelope({
    required EncryptedEnvelope envelope,
    required String idempotencyKey,
  });

  Future<Result<List<EncryptedEnvelope>>> fetchPendingEnvelopes({
    required String recipientDeviceId,
    int limit = 50,
  });

  Future<Result<void>> acknowledgeEnvelopePersisted({
    required String recipientDeviceId,
    required String msgId,
  });
}
