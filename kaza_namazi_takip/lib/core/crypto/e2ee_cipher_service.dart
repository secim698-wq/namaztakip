import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../result/result.dart';
import 'device_identity_service.dart';
import 'envelope_serializer.dart';

/// Replay protection tracker for a paired room.
/// Uses message ID deduplication + sliding sequence window rather than trusting wall-clock time.
class ReplayProtectionService {
  ReplayProtectionService({int maxWindowSize = 256}) : _maxWindowSize = maxWindowSize;

  final int _maxWindowSize;
  final Set<String> _seenMsgIds = <String>{};
  int _highestSequence = -1;

  bool isReplayOrDuplicate({required String msgId, required int sequenceNumber}) {
    if (_seenMsgIds.contains(msgId)) return true;
    if (_highestSequence >= 0 && sequenceNumber <= _highestSequence - _maxWindowSize) {
      return true;
    }
    return false;
  }

  void recordAccepted({required String msgId, required int sequenceNumber}) {
    _seenMsgIds.add(msgId);
    if (sequenceNumber > _highestSequence) {
      _highestSequence = sequenceNumber;
    }
    if (_seenMsgIds.length > _maxWindowSize * 4) {
      final excess = _seenMsgIds.length - _maxWindowSize * 2;
      _seenMsgIds.removeAll(_seenMsgIds.take(excess).toList());
    }
  }
}

/// E2EE cipher service (Protocol v1):
/// - Key agreement: X25519 (static identity DH or rotated ephemeral session key)
/// - KDF: HKDF-SHA-256 bound to pairId + keyVersion
/// - AEAD: AES-256-GCM with 96-bit CSPRNG nonce and canonical AAD
/// - Origin authentication: Ed25519 detached signature over AAD + nonce + ciphertext + tag
///
/// SECURITY LIMITATION (explicitly documented):
/// Protocol v1 with static X25519 keys provides authenticated E2EE and key-version rotation,
/// NOT per-message Double Ratchet Perfect Forward Secrecy (PFS) or Post-Compromise Security.
/// For full Signal Double Ratchet PFS, integrate and audit `libsignal_protocol_dart` (`^0.8.2`)
/// instead of rolling a custom ratchet from scratch.
class E2eeCipherService {
  E2eeCipherService({
    required DeviceIdentityService identityService,
    AesGcm? aesGcm,
    X25519? x25519,
    Ed25519? ed25519,
    Hkdf? hkdf,
  })  : _identityService = identityService,
        _aesGcm = aesGcm ?? AesGcm.with256bits(),
        _x25519 = x25519 ?? X25519(),
        _ed25519 = ed25519 ?? Ed25519(),
        _hkdf = hkdf ?? Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  final DeviceIdentityService _identityService;
  final AesGcm _aesGcm;
  final X25519 _x25519;
  final Ed25519 _ed25519;
  final Hkdf _hkdf;
  final Random _csprng = Random.secure();

  Future<SecretKey> _derivePairKey({
    required String peerX25519PubBase64,
    required String pairId,
    required int keyVersion,
  }) async {
    final myXPair = await _identityService.loadX25519KeyPair();
    final peerPub = SimplePublicKey(
      base64Decode(peerX25519PubBase64),
      type: KeyPairType.x25519,
    );
    final sharedSecret = await _x25519.sharedSecretKey(
      keyPair: myXPair,
      remotePublicKey: peerPub,
    );
    final info = utf8.encode('kaza_namazi_takip|e2ee_v1|$pairId|k$keyVersion');
    return _hkdf.deriveKey(
      secretKey: sharedSecret,
      nonce: utf8.encode(pairId),
      info: info,
    );
  }

  Uint8List _randomNonce96() {
    final out = Uint8List(12);
    for (var i = 0; i < out.length; i++) {
      out[i] = _csprng.nextInt(256);
    }
    return out;
  }

  Future<Result<EncryptedEnvelope>> encrypt({
    required String pairId,
    required String msgId,
    required String senderDeviceId,
    required String recipientDeviceId,
    required String recipientX25519PubBase64,
    required int keyVersion,
    required int sequenceNumber,
    required int timestampUtcMs,
    required Map<String, dynamic> innerPayload,
  }) async {
    try {
      final sessionKey = await _derivePairKey(
        peerX25519PubBase64: recipientX25519PubBase64,
        pairId: pairId,
        keyVersion: keyVersion,
      );
      final nonce = _randomNonce96();
      final draft = EncryptedEnvelope(
        protocolVersion: EncryptedEnvelope.supportedProtocolVersion,
        envelopeVersion: EncryptedEnvelope.supportedEnvelopeVersion,
        pairId: pairId,
        msgId: msgId,
        senderDeviceId: senderDeviceId,
        recipientDeviceId: recipientDeviceId,
        keyVersion: keyVersion,
        sequenceNumber: sequenceNumber,
        timestampUtcMs: timestampUtcMs,
        nonceBase64: base64Encode(nonce),
        ciphertextBase64: '',
        authenticationTagBase64: '',
        signatureBase64: '',
      );

      final plaintext = Uint8List.fromList(utf8.encode(jsonEncode(innerPayload)));
      final secretBox = await _aesGcm.encrypt(
        plaintext,
        secretKey: sessionKey,
        nonce: nonce,
        aad: draft.buildCanonicalAad(),
      );
      plaintext.fillRange(0, plaintext.length, 0);

      final unsignedEnvelope = EncryptedEnvelope(
        protocolVersion: draft.protocolVersion,
        envelopeVersion: draft.envelopeVersion,
        pairId: pairId,
        msgId: msgId,
        senderDeviceId: senderDeviceId,
        recipientDeviceId: recipientDeviceId,
        keyVersion: keyVersion,
        sequenceNumber: sequenceNumber,
        timestampUtcMs: timestampUtcMs,
        nonceBase64: base64Encode(secretBox.nonce),
        ciphertextBase64: base64Encode(secretBox.cipherText),
        authenticationTagBase64: base64Encode(secretBox.mac.bytes),
        signatureBase64: '',
      );

      final edPair = await _identityService.loadEd25519KeyPair();
      final signature = await _ed25519.sign(
        unsignedEnvelope.buildSignatureInput(),
        keyPair: edPair,
      );

      return Success(
        EncryptedEnvelope(
          protocolVersion: unsignedEnvelope.protocolVersion,
          envelopeVersion: unsignedEnvelope.envelopeVersion,
          pairId: unsignedEnvelope.pairId,
          msgId: unsignedEnvelope.msgId,
          senderDeviceId: unsignedEnvelope.senderDeviceId,
          recipientDeviceId: unsignedEnvelope.recipientDeviceId,
          keyVersion: unsignedEnvelope.keyVersion,
          sequenceNumber: unsignedEnvelope.sequenceNumber,
          timestampUtcMs: unsignedEnvelope.timestampUtcMs,
          nonceBase64: unsignedEnvelope.nonceBase64,
          ciphertextBase64: unsignedEnvelope.ciphertextBase64,
          authenticationTagBase64: unsignedEnvelope.authenticationTagBase64,
          signatureBase64: base64Encode(signature.bytes),
        ),
      );
    } catch (_) {
      return const Err(EncryptionFailure(debugCode: 'encrypt_failed'));
    }
  }

  /// Strict verification pipeline:
  /// 1. Trusted sender check & revocation check
  /// 2. Protocol version check
  /// 3. Replay / duplicate check
  /// 4. Ed25519 signature verification
  /// 5. AES-256-GCM AAD + MAC + decryption
  Future<Result<Map<String, dynamic>>> decryptAndVerify({
    required EncryptedEnvelope envelope,
    required String expectedSenderX25519PubBase64,
    required String expectedSenderEd25519PubBase64,
    required bool isSenderRevoked,
    required ReplayProtectionService replayGuard,
  }) async {
    if (isSenderRevoked) return const Err(DeviceRevokedFailure());

    if (envelope.protocolVersion != EncryptedEnvelope.supportedProtocolVersion ||
        envelope.envelopeVersion != EncryptedEnvelope.supportedEnvelopeVersion) {
      return const Err(ValidationFailure(userMessageKey: 'errUnsupportedProtocol'));
    }

    if (replayGuard.isReplayOrDuplicate(
      msgId: envelope.msgId,
      sequenceNumber: envelope.sequenceNumber,
    )) {
      return const Err(ReplayDetectedFailure());
    }

    try {
      final senderEdPub = SimplePublicKey(
        base64Decode(expectedSenderEd25519PubBase64),
        type: KeyPairType.ed25519,
      );
      final sigValid = await _ed25519.verify(
        envelope.buildSignatureInput(),
        signature: Signature(
          base64Decode(envelope.signatureBase64),
          publicKey: senderEdPub,
        ),
      );
      if (!sigValid) {
        return const Err(DecryptionFailure(debugCode: 'invalid_signature'));
      }

      final sessionKey = await _derivePairKey(
        peerX25519PubBase64: expectedSenderX25519PubBase64,
        pairId: envelope.pairId,
        keyVersion: envelope.keyVersion,
      );
      final box = SecretBox(
        base64Decode(envelope.ciphertextBase64),
        nonce: base64Decode(envelope.nonceBase64),
        mac: Mac(base64Decode(envelope.authenticationTagBase64)),
      );
      final clearBytes = await _aesGcm.decrypt(
        box,
        secretKey: sessionKey,
        aad: envelope.buildCanonicalAad(),
      );
      final decoded = jsonDecode(utf8.decode(clearBytes)) as Map<String, dynamic>;
      replayGuard.recordAccepted(
        msgId: envelope.msgId,
        sequenceNumber: envelope.sequenceNumber,
      );
      return Success(decoded);
    } on SecretBoxAuthenticationError {
      return const Err(DecryptionFailure(debugCode: 'aead_auth_failed'));
    } catch (_) {
      return const Err(DecryptionFailure(debugCode: 'decrypt_failed'));
    }
  }
}
