import 'dart:convert';
import 'dart:typed_data';

import '../result/result.dart';

/// Encrypted wire envelope stored in Firestore/Outbox.
/// Note: Routing metadata (`pairId`, `senderDeviceId`, `recipientDeviceId`, `timestamp`)
/// is visible to the relay server. Message type, prayer content, dua text, and personal
/// notes MUST remain strictly inside the encrypted [ciphertext] payload.
class EncryptedEnvelope {
  const EncryptedEnvelope({
    required this.protocolVersion,
    required this.envelopeVersion,
    required this.pairId,
    required this.msgId,
    required this.senderDeviceId,
    required this.recipientDeviceId,
    required this.keyVersion,
    required this.sequenceNumber,
    required this.timestampUtcMs,
    required this.nonceBase64,
    required this.ciphertextBase64,
    required this.authenticationTagBase64,
    required this.signatureBase64,
  });

  static const int supportedProtocolVersion = 1;
  static const int supportedEnvelopeVersion = 1;

  final int protocolVersion;
  final int envelopeVersion;
  final String pairId;
  final String msgId;
  final String senderDeviceId;
  final String recipientDeviceId;
  final int keyVersion;
  final int sequenceNumber;
  final int timestampUtcMs;
  final String nonceBase64;
  final String ciphertextBase64;
  final String authenticationTagBase64;
  final String signatureBase64;

  /// Canonical Associated Data (AAD) bound to AES-256-GCM tag verification.
  /// Modifying any routing/version/sequence field invalidates decryption immediately.
  Uint8List buildCanonicalAad() {
    final canonical = [
      'v$protocolVersion',
      'e$envelopeVersion',
      pairId,
      msgId,
      senderDeviceId,
      recipientDeviceId,
      'k$keyVersion',
      's$sequenceNumber',
    ].join('|');
    return Uint8List.fromList(utf8.encode(canonical));
  }

  /// Canonical byte payload signed with Ed25519 to authenticate envelope origin & contents.
  Uint8List buildSignatureInput() {
    final aad = buildCanonicalAad();
    final parts = <int>[
      ...aad,
      0x00,
      ...base64Decode(nonceBase64),
      0x00,
      ...base64Decode(ciphertextBase64),
      0x00,
      ...base64Decode(authenticationTagBase64),
    ];
    return Uint8List.fromList(parts);
  }

  Map<String, dynamic> toJson() => {
        'protocolVersion': protocolVersion,
        'envelopeVersion': envelopeVersion,
        'pairId': pairId,
        'msgId': msgId,
        'senderDeviceId': senderDeviceId,
        'recipientDeviceId': recipientDeviceId,
        'keyVersion': keyVersion,
        'sequenceNumber': sequenceNumber,
        'timestampUtcMs': timestampUtcMs,
        'nonce': nonceBase64,
        'ciphertext': ciphertextBase64,
        'authenticationTag': authenticationTagBase64,
        'signature': signatureBase64,
      };
}

class EnvelopeSerializer {
  const EnvelopeSerializer();

  String serialize(EncryptedEnvelope envelope) => jsonEncode(envelope.toJson());

  Result<EncryptedEnvelope> deserialize(Map<String, dynamic> map) {
    try {
      final protocolVersion = map['protocolVersion'] as int?;
      final envelopeVersion = map['envelopeVersion'] as int?;
      if (protocolVersion != EncryptedEnvelope.supportedProtocolVersion ||
          envelopeVersion != EncryptedEnvelope.supportedEnvelopeVersion) {
        return const Err(ValidationFailure(userMessageKey: 'errUnsupportedProtocol'));
      }

      final requiredStrings = [
        'pairId',
        'msgId',
        'senderDeviceId',
        'recipientDeviceId',
        'nonce',
        'ciphertext',
        'authenticationTag',
        'signature',
      ];
      for (final field in requiredStrings) {
        final v = map[field];
        if (v is! String || v.isEmpty) {
          return Err(ValidationFailure(userMessageKey: 'errInvalidEnvelope', debugCode: 'missing_$field'));
        }
      }

      final seq = map['sequenceNumber'] as int?;
      final keyVer = map['keyVersion'] as int?;
      final ts = map['timestampUtcMs'] as int?;
      if (seq == null || seq < 0 || keyVer == null || keyVer < 1 || ts == null) {
        return const Err(ValidationFailure(userMessageKey: 'errInvalidEnvelope', debugCode: 'invalid_ints'));
      }

      return Success(
        EncryptedEnvelope(
          protocolVersion: protocolVersion!,
          envelopeVersion: envelopeVersion!,
          pairId: map['pairId'] as String,
          msgId: map['msgId'] as String,
          senderDeviceId: map['senderDeviceId'] as String,
          recipientDeviceId: map['recipientDeviceId'] as String,
          keyVersion: keyVer,
          sequenceNumber: seq,
          timestampUtcMs: ts,
          nonceBase64: map['nonce'] as String,
          ciphertextBase64: map['ciphertext'] as String,
          authenticationTagBase64: map['authenticationTag'] as String,
          signatureBase64: map['signature'] as String,
        ),
      );
    } catch (_) {
      return const Err(ValidationFailure(userMessageKey: 'errInvalidEnvelope', debugCode: 'parse_exception'));
    }
  }
}
