import 'dart:convert';
import 'dart:math';
import 'package:uuid/uuid.dart';
import '../../core/crypto/e2ee_crypto_service.dart';
import '../../core/logging/structured_logger.dart';
import 'messaging_transport.dart';

enum EncryptedMessageType {
  text('text', 'Mesaj'),
  dua('dua', 'Dua'),
  tesvik('tesvik', 'Teşvik'),
  motivasyon('motivasyon', 'Motivasyon'),
  kandil('kandil', 'Kandil'),
  bayram('bayram', 'Bayram'),
  emoji('emoji', 'Tepki'),
  gameInvite('game_invite', 'Oyun Daveti'),
  ilerlemeKarti('progress_card', 'İlerleme Kartı'),
  gunlukOzet('daily_summary', 'Günlük Özet'),
  deleteTombstone('delete', 'Silindi'),
  receipt('receipt', 'Okundu Bilgisi');

  const EncryptedMessageType(this.id, this.label);
  final String id;
  final String label;

  static EncryptedMessageType fromId(String id) {
    return EncryptedMessageType.values.firstWhere(
      (t) => t.id == id,
      orElse: () => EncryptedMessageType.text,
    );
  }
}

enum DeliveryStatus {
  queued('queued', 'Kuyrukta'),
  sent('sent', 'Gönderildi'),
  delivered('delivered', 'Teslim edildi'),
  read('read', 'Okundu'),
  failed('failed', 'Başarısız'),
  deleted('deleted', 'Silindi');

  const DeliveryStatus(this.id, this.label);
  final String id;
  final String label;
}

class LocalChatMessage {
  const LocalChatMessage({
    required this.msgId,
    required this.pairId,
    required this.senderDeviceId,
    required this.sequenceNumber,
    required this.type,
    required this.text,
    required this.timestampMs,
    required this.isOutgoing,
    required this.status,
    required this.envelopeJson,
  });

  final String msgId;
  final String pairId;
  final String senderDeviceId;
  final int sequenceNumber;
  final EncryptedMessageType type;
  final String text;
  final int timestampMs;
  final bool isOutgoing;
  final DeliveryStatus status;
  final String envelopeJson;

  LocalChatMessage copyWith({
    DeliveryStatus? status,
    String? text,
    EncryptedMessageType? type,
  }) {
    return LocalChatMessage(
      msgId: msgId,
      pairId: pairId,
      senderDeviceId: senderDeviceId,
      sequenceNumber: sequenceNumber,
      type: type ?? this.type,
      text: text ?? this.text,
      timestampMs: timestampMs,
      isOutgoing: isOutgoing,
      status: status ?? this.status,
      envelopeJson: envelopeJson,
    );
  }
}

/// Prevents replay attacks by tracking seen message IDs and highest sequence per pair.
/// Supports serialization so state can be persisted into SQLite `processed_messages`.
class ReplayGuard {
  final Set<String> _seenMsgIds = {};
  final Map<String, int> _highestSeqBySender = {};

  bool canAccept({
    required String pairId,
    required String senderDeviceId,
    required String msgId,
    required int sequenceNumber,
  }) {
    if (sequenceNumber < 0) return false;
    if (_seenMsgIds.contains(msgId)) return false;
    final key = '$pairId|$senderDeviceId';
    final highest = _highestSeqBySender[key] ?? -1;
    if (sequenceNumber <= highest) return false;
    return true;
  }

  void recordAccepted({
    required String pairId,
    required String senderDeviceId,
    required String msgId,
    required int sequenceNumber,
  }) {
    _seenMsgIds.add(msgId);
    final key = '$pairId|$senderDeviceId';
    final highest = _highestSeqBySender[key] ?? -1;
    if (sequenceNumber > highest) {
      _highestSeqBySender[key] = sequenceNumber;
    }
  }

  int highestSequenceFor(String pairId, String senderDeviceId) =>
      _highestSeqBySender['$pairId|$senderDeviceId'] ?? -1;

  Map<String, dynamic> toJson() => {
        'seenMsgIds': _seenMsgIds.toList(),
        'highestSeqBySender': Map<String, int>.from(_highestSeqBySender),
      };

  void loadSnapshot(Map<String, dynamic> json) {
    final seen = json['seenMsgIds'];
    if (seen is List) {
      for (final id in seen) {
        if (id is String && id.isNotEmpty) _seenMsgIds.add(id);
      }
    }
    final high = json['highestSeqBySender'];
    if (high is Map<String, dynamic>) {
      for (final entry in high.entries) {
        if (entry.value is num) {
          final incoming = (entry.value as num).toInt();
          final current = _highestSeqBySender[entry.key] ?? -1;
          if (incoming > current) {
            _highestSeqBySender[entry.key] = incoming;
          }
        }
      }
    }
  }
}

/// Exponential backoff with jitter for offline outbox retries.
class OutboxBackoffPolicy {
  const OutboxBackoffPolicy({
    this.baseDelayMs = 2000,
    this.maxDelayMs = 300000,
    this.maxJitterMs = 1000,
  });

  final int baseDelayMs;
  final int maxDelayMs;
  final int maxJitterMs;

  int nextDelayMs(int retryCount, {Random? random}) {
    final safeRetry = retryCount.clamp(0, 10);
    final exp = (baseDelayMs * (1 << safeRetry)).clamp(baseDelayMs, maxDelayMs);
    final rng = random ?? Random();
    final jitter = rng.nextInt(maxJitterMs + 1);
    return (exp + jitter).clamp(baseDelayMs, maxDelayMs);
  }
}

class OutboxItem {
  const OutboxItem({
    required this.msgId,
    required this.idempotencyKey,
    required this.envelope,
    required this.retryCount,
    required this.nextRetryAtMs,
    this.lastErrorCode,
  });

  final String msgId;
  final String idempotencyKey;
  final EncryptedEnvelope envelope;
  final int retryCount;
  final int nextRetryAtMs;
  final String? lastErrorCode;
}

/// High-level coordinator wrapping pairing, E2EE v1/v2 encryption, persistent replay
/// protection, idempotent outbox queue, key rotation, revocation, and TTL cleanup.
class SecureMessagingSession {
  SecureMessagingSession({
    required this.crypto,
    required this.transport,
    this.backoffPolicy = const OutboxBackoffPolicy(),
    int initialSequence = 0,
    int initialKeyVersion = 1,
  })  : _nextSequence = initialSequence < 0 ? 0 : initialSequence,
        _activeKeyVersion = initialKeyVersion < 1 ? 1 : initialKeyVersion;

  final E2eeCryptoService crypto;
  final MessagingTransport transport;
  final OutboxBackoffPolicy backoffPolicy;
  final ReplayGuard replayGuard = ReplayGuard();
  final Uuid _uuid = const Uuid();

  final List<OutboxItem> outbox = [];
  final List<LocalChatMessage> messages = [];
  final Set<String> _deliveredIdempotencyKeys = {};
  final Set<String> _revokedDeviceIds = {};

  int _nextSequence;
  int _activeKeyVersion;

  int get activeKeyVersion => _activeKeyVersion;
  int get nextSequenceNumber => _nextSequence;

  int rotateKeyVersion() {
    _activeKeyVersion += 1;
    StructuredLogger.info(
      'e2ee.key_rotation',
      'Rotated active pair key version to kv$_activeKeyVersion.',
    );
    return _activeKeyVersion;
  }

  void revokeDevice(String deviceId) {
    if (deviceId.trim().isNotEmpty) {
      _revokedDeviceIds.add(deviceId.trim());
    }
  }

  bool isDeviceRevoked(String deviceId) =>
      _revokedDeviceIds.contains(deviceId.trim());

  void seedSequence(int nextSequence) {
    if (nextSequence > _nextSequence) {
      _nextSequence = nextSequence;
    }
  }

  Map<String, dynamic> exportReplaySnapshot() => replayGuard.toJson();

  void importReplaySnapshot(Map<String, dynamic> json) {
    replayGuard.loadSnapshot(json);
  }

  String createInvitationCode() => crypto.generateInviteCode();

  Future<EncryptedEnvelope> enqueueMessage({
    required String pairId,
    required DeviceIdentity localIdentity,
    required DevicePublicBundle peerBundle,
    required EncryptedMessageType type,
    required String text,
    int? keyVersion,
    int protocolVersion = EncryptedEnvelope.currentProtocolVersion,
    bool isOnline = false,
  }) async {
    if (isDeviceRevoked(peerBundle.deviceId)) {
      throw const E2eeVerificationException(
        'Bu cihaz iptal edildiği (revoked) için mesaj gönderilemez.',
      );
    }

    final effectiveKeyVersion = keyVersion ?? _activeKeyVersion;
    final msgId = _uuid.v4();
    final idempotencyKey = _uuid.v4();
    final seq = _nextSequence++;
    final pairKey = await crypto.derivePairKey(
      localX25519KeyPair: localIdentity.x25519KeyPair,
      remoteX25519PublicKeyB64: peerBundle.x25519PublicKeyB64,
      pairId: pairId,
      keyVersion: effectiveKeyVersion,
      protocolVersion: protocolVersion,
    );
    final payload = <String, dynamic>{
      'type': type.id,
      'text': text,
      'sentAt': DateTime.now().toUtc().toIso8601String(),
    };

    final envelope = await crypto.encryptEnvelope(
      msgId: msgId,
      pairId: pairId,
      sender: localIdentity,
      recipientDeviceId: peerBundle.deviceId,
      sequenceNumber: seq,
      keyVersion: effectiveKeyVersion,
      pairKey: pairKey,
      payload: payload,
      protocolVersion: protocolVersion,
    );

    messages.add(
      LocalChatMessage(
        msgId: msgId,
        pairId: pairId,
        senderDeviceId: localIdentity.deviceId,
        sequenceNumber: seq,
        type: type,
        text: text,
        timestampMs: envelope.ts,
        isOutgoing: true,
        status: DeliveryStatus.queued,
        envelopeJson: jsonEncode(envelope.toJson()),
      ),
    );

    outbox.add(
      OutboxItem(
        msgId: msgId,
        idempotencyKey: idempotencyKey,
        envelope: envelope,
        retryCount: 0,
        nextRetryAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
      ),
    );

    if (isOnline) {
      await flushOutbox();
    }
    return envelope;
  }

  Future<int> flushOutbox({bool ignoreBackoff = false}) async {
    int deliveredCount = 0;
    final remaining = <OutboxItem>[];
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    for (final item in outbox) {
      if (_deliveredIdempotencyKeys.contains(item.idempotencyKey)) {
        continue;
      }
      if (!ignoreBackoff && item.nextRetryAtMs > nowMs) {
        remaining.add(item);
        continue;
      }
      try {
        item.envelope.validateSchema();
        await transport.sendEnvelope(item.envelope);
        _deliveredIdempotencyKeys.add(item.idempotencyKey);
        final idx = messages.indexWhere((m) => m.msgId == item.msgId);
        if (idx >= 0) {
          messages[idx] = messages[idx].copyWith(status: DeliveryStatus.delivered);
        }
        deliveredCount += 1;
      } catch (e) {
        final nextRetry = item.retryCount + 1;
        StructuredLogger.warn(
          'e2ee.outbox_retry',
          'Deferred envelope retry #$nextRetry (${e.runtimeType}).',
        );
        remaining.add(
          OutboxItem(
            msgId: item.msgId,
            idempotencyKey: item.idempotencyKey,
            envelope: item.envelope,
            retryCount: nextRetry,
            nextRetryAtMs: nowMs + backoffPolicy.nextDelayMs(nextRetry),
            lastErrorCode: e.runtimeType.toString(),
          ),
        );
      }
    }

    outbox
      ..clear()
      ..addAll(remaining);
    return deliveredCount;
  }

  int purgeExpiredMessages({
    required String pairId,
    required int ttlSeconds,
    int? nowMs,
  }) {
    if (ttlSeconds <= 0) return 0;
    final refNow = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    final thresholdMs = ttlSeconds * 1000;
    final before = messages.length;
    messages.removeWhere(
      (m) => m.pairId == pairId && (refNow - m.timestampMs) >= thresholdMs,
    );
    return before - messages.length;
  }

  Future<List<LocalChatMessage>> pullAndDecrypt({
    required String pairId,
    required DeviceIdentity localIdentity,
    required DevicePublicBundle peerBundle,
    required int afterSequenceExclusive,
  }) async {
    if (isDeviceRevoked(peerBundle.deviceId)) {
      return const <LocalChatMessage>[];
    }

    final envelopes = await transport.fetchEnvelopes(
      pairId: pairId,
      recipientDeviceId: localIdentity.deviceId,
      afterSequenceExclusive: afterSequenceExclusive,
    );
    final accepted = <LocalChatMessage>[];

    for (final envelope in envelopes) {
      try {
        envelope.validateSchema();
      } on E2eeVerificationException catch (e) {
        StructuredLogger.warn('e2ee.invalid_envelope', e.message);
        continue;
      }

      if (envelope.senderDeviceId != peerBundle.deviceId) {
        StructuredLogger.warn(
          'e2ee.sender_mismatch',
          'Rejected envelope from unexpected sender device.',
        );
        continue;
      }

      final allowed = replayGuard.canAccept(
        pairId: envelope.pairId,
        senderDeviceId: envelope.senderDeviceId,
        msgId: envelope.msgId,
        sequenceNumber: envelope.sequenceNumber,
      );
      if (!allowed) continue;

      final pairKey = await crypto.derivePairKey(
        localX25519KeyPair: localIdentity.x25519KeyPair,
        remoteX25519PublicKeyB64: peerBundle.x25519PublicKeyB64,
        pairId: envelope.pairId,
        keyVersion: envelope.keyVersion,
        protocolVersion: envelope.protocolVersion,
      );
      final payload = await crypto.decryptEnvelope(
        envelope: envelope,
        pairKey: pairKey,
        senderEd25519PublicKeyB64: peerBundle.ed25519PublicKeyB64,
      );

      replayGuard.recordAccepted(
        pairId: envelope.pairId,
        senderDeviceId: envelope.senderDeviceId,
        msgId: envelope.msgId,
        sequenceNumber: envelope.sequenceNumber,
      );
      await transport.acknowledgeDelivered(
        pairId: envelope.pairId,
        msgId: envelope.msgId,
        recipientDeviceId: localIdentity.deviceId,
      );

      final msg = LocalChatMessage(
        msgId: envelope.msgId,
        pairId: envelope.pairId,
        senderDeviceId: envelope.senderDeviceId,
        sequenceNumber: envelope.sequenceNumber,
        type: EncryptedMessageType.fromId((payload['type'] as String?) ?? 'text'),
        text: (payload['text'] as String?) ?? '',
        timestampMs: envelope.ts,
        isOutgoing: false,
        status: DeliveryStatus.delivered,
        envelopeJson: jsonEncode(envelope.toJson()),
      );
      messages.add(msg);
      accepted.add(msg);
    }
    return accepted;
  }
}
