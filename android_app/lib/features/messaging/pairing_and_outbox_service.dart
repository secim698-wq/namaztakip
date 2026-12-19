import 'dart:convert';
import 'dart:math';
import 'package:uuid/uuid.dart';
import '../../core/crypto/e2ee_crypto_service.dart';
import 'messaging_transport.dart';

enum EncryptedMessageType {
  text('text', 'Mesaj'),
  dua('dua', 'Dua'),
  tesvik('tesvik', 'Teşvik'),
  motivasyon('motivasyon', 'Motivasyon'),
  kandil('kandil', 'Kandil'),
  bayram('bayram', 'Bayram'),
  emoji('emoji', 'Tepki'),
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
class ReplayGuard {
  final Set<String> _seenMsgIds = {};
  final Map<String, int> _highestSeqBySender = {};

  bool canAccept({
    required String pairId,
    required String senderDeviceId,
    required String msgId,
    required int sequenceNumber,
  }) {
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

/// High-level coordinator wrapping pairing, E2EE encryption, replay protection,
/// offline outbox queue, and privacy-safe progress sharing (off by default).
class SecureMessagingSession {
  SecureMessagingSession({
    required this.crypto,
    required this.transport,
    this.backoffPolicy = const OutboxBackoffPolicy(),
  });

  final E2eeCryptoService crypto;
  final MessagingTransport transport;
  final OutboxBackoffPolicy backoffPolicy;
  final ReplayGuard replayGuard = ReplayGuard();
  final Uuid _uuid = const Uuid();

  final List<OutboxItem> outbox = [];
  final List<LocalChatMessage> messages = [];

  int _nextSequence = 0;

  String createInvitationCode() => crypto.generateInviteCode();

  Future<EncryptedEnvelope> enqueueMessage({
    required String pairId,
    required DeviceIdentity localIdentity,
    required DevicePublicBundle peerBundle,
    required EncryptedMessageType type,
    required String text,
    int keyVersion = 1,
    bool isOnline = false,
  }) async {
    final msgId = _uuid.v4();
    final idempotencyKey = _uuid.v4();
    final seq = _nextSequence++;
    final pairKey = await crypto.derivePairKey(
      localX25519KeyPair: localIdentity.x25519KeyPair,
      remoteX25519PublicKeyB64: peerBundle.x25519PublicKeyB64,
      pairId: pairId,
      keyVersion: keyVersion,
    );
    final payload = <String, dynamic>{
      'type': type.id,
      'text': text,
      'sentAt': DateTime.now().toIso8601String(),
    };

    final envelope = await crypto.encryptEnvelope(
      msgId: msgId,
      pairId: pairId,
      sender: localIdentity,
      recipientDeviceId: peerBundle.deviceId,
      sequenceNumber: seq,
      keyVersion: keyVersion,
      pairKey: pairKey,
      payload: payload,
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
        nextRetryAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );

    if (isOnline) {
      await flushOutbox();
    }
    return envelope;
  }

  Future<int> flushOutbox() async {
    int deliveredCount = 0;
    final remaining = <OutboxItem>[];
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    for (final item in outbox) {
      if (item.nextRetryAtMs > nowMs) {
        remaining.add(item);
        continue;
      }
      try {
        await transport.sendEnvelope(item.envelope);
        final idx = messages.indexWhere((m) => m.msgId == item.msgId);
        if (idx >= 0) {
          messages[idx] = messages[idx].copyWith(status: DeliveryStatus.delivered);
        }
        deliveredCount += 1;
      } catch (e) {
        final nextRetry = item.retryCount + 1;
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

  Future<List<LocalChatMessage>> pullAndDecrypt({
    required String pairId,
    required DeviceIdentity localIdentity,
    required DevicePublicBundle peerBundle,
    required int afterSequenceExclusive,
  }) async {
    final envelopes = await transport.fetchEnvelopes(
      pairId: pairId,
      recipientDeviceId: localIdentity.deviceId,
      afterSequenceExclusive: afterSequenceExclusive,
    );
    final accepted = <LocalChatMessage>[];

    for (final envelope in envelopes) {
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
