import '../../core/crypto/e2ee_crypto_service.dart';

/// Replaceable relay transport interface.
/// The server/transport only ever observes encrypted envelopes.
abstract class MessagingTransport {
  Future<void> sendEnvelope(EncryptedEnvelope envelope);

  Future<List<EncryptedEnvelope>> fetchEnvelopes({
    required String pairId,
    required String recipientDeviceId,
    required int afterSequenceExclusive,
  });

  Future<void> acknowledgeDelivered({
    required String pairId,
    required String msgId,
    required String recipientDeviceId,
  });
}

/// Offline idempotent in-memory relay used for local verification and
/// pre-Firebase deployment until `google-services.json` is configured.
class LocalMemoryMessagingTransport implements MessagingTransport {
  final Map<String, EncryptedEnvelope> _byMsgId = {};
  final Set<String> _deliveredIds = {};

  @override
  Future<void> sendEnvelope(EncryptedEnvelope envelope) async {
    // Idempotent insert: retransmitting the same msgId never duplicates it.
    _byMsgId.putIfAbsent(envelope.msgId, () => envelope);
  }

  @override
  Future<List<EncryptedEnvelope>> fetchEnvelopes({
    required String pairId,
    required String recipientDeviceId,
    required int afterSequenceExclusive,
  }) async {
    final matched = _byMsgId.values
        .where(
          (e) =>
              e.pairId == pairId &&
              e.recipientDeviceId == recipientDeviceId &&
              e.sequenceNumber > afterSequenceExclusive,
        )
        .toList()
      ..sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
    return matched;
  }

  @override
  Future<void> acknowledgeDelivered({
    required String pairId,
    required String msgId,
    required String recipientDeviceId,
  }) async {
    _deliveredIds.add(msgId);
  }

  bool isDelivered(String msgId) => _deliveredIds.contains(msgId);
  int get storedCount => _byMsgId.length;
}
