import 'dart:convert';
import 'dart:math';
import 'package:cryptography/cryptography.dart';

class E2eeVerificationException implements Exception {
  const E2eeVerificationException(this.message);
  final String message;

  @override
  String toString() => 'E2eeVerificationException: $message';
}

class DevicePublicBundle {
  const DevicePublicBundle({
    required this.deviceId,
    required this.deviceName,
    required this.x25519PublicKeyB64,
    required this.ed25519PublicKeyB64,
  });

  final String deviceId;
  final String deviceName;
  final String x25519PublicKeyB64;
  final String ed25519PublicKeyB64;

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'x25519PublicKeyB64': x25519PublicKeyB64,
        'ed25519PublicKeyB64': ed25519PublicKeyB64,
      };

  static DevicePublicBundle fromJson(Map<String, dynamic> json) {
    final deviceId = json['deviceId'];
    final deviceName = json['deviceName'];
    final xPub = json['x25519PublicKeyB64'];
    final ePub = json['ed25519PublicKeyB64'];
    if (deviceId is! String ||
        deviceId.trim().isEmpty ||
        deviceName is! String ||
        xPub is! String ||
        ePub is! String) {
      throw const E2eeVerificationException('Cihaz açık anahtar paketi geçersiz.');
    }
    return DevicePublicBundle(
      deviceId: deviceId,
      deviceName: deviceName,
      x25519PublicKeyB64: xPub,
      ed25519PublicKeyB64: ePub,
    );
  }
}

class DeviceIdentity {
  const DeviceIdentity({
    required this.deviceId,
    required this.deviceName,
    required this.x25519KeyPair,
    required this.ed25519KeyPair,
    required this.publicBundle,
  });

  final String deviceId;
  final String deviceName;
  final SimpleKeyPair x25519KeyPair;
  final SimpleKeyPair ed25519KeyPair;
  final DevicePublicBundle publicBundle;
}

/// Transport-level encrypted envelope. Contains no plaintext message body
/// or message type; only routing metadata and authenticated ciphertext.
/// Supports protocol version 1 (legacy read) and version 2 (`kaza-e2ee-v2`).
class EncryptedEnvelope {
  const EncryptedEnvelope({
    required this.msgId,
    required this.pairId,
    required this.senderDeviceId,
    required this.recipientDeviceId,
    required this.sequenceNumber,
    required this.keyVersion,
    required this.ciphertext,
    required this.nonce,
    required this.tag,
    required this.signature,
    required this.ts,
    this.protocolVersion = currentProtocolVersion,
  });

  static const int legacyProtocolVersion = 1;
  static const int currentProtocolVersion = 2;

  final String msgId;
  final String pairId;
  final String senderDeviceId;
  final String recipientDeviceId;
  final int sequenceNumber;
  final int keyVersion;
  final String ciphertext;
  final String nonce;
  final String tag;
  final String signature;
  final int ts;
  final int protocolVersion;

  String canonicalAad() {
    return 'v$protocolVersion|$pairId|$senderDeviceId|$recipientDeviceId|'
        '$msgId|$sequenceNumber|$keyVersion|$ts';
  }

  String canonicalSigningText() {
    return '${canonicalAad()}|$nonce|$ciphertext|$tag';
  }

  void validateSchema() {
    if (protocolVersion != legacyProtocolVersion &&
        protocolVersion != currentProtocolVersion) {
      throw E2eeVerificationException(
        'Desteklenmeyen zarf protokol sürümü: v$protocolVersion',
      );
    }
    if (msgId.trim().isEmpty ||
        pairId.trim().isEmpty ||
        senderDeviceId.trim().isEmpty ||
        recipientDeviceId.trim().isEmpty) {
      throw const E2eeVerificationException(
        'Zarf kimlik/yönlendirme alanları eksik.',
      );
    }
    if (sequenceNumber < 0 || keyVersion < 1 || ts <= 0) {
      throw const E2eeVerificationException(
        'Zarf sıra numarası, anahtar sürümü veya zaman damgası geçersiz.',
      );
    }
    try {
      final nonceBytes = base64Decode(nonce);
      final tagBytes = base64Decode(tag);
      final sigBytes = base64Decode(signature);
      base64Decode(ciphertext);
      if (nonceBytes.length < 12 || tagBytes.length != 16 || sigBytes.length != 64) {
        throw const E2eeVerificationException(
          'Zarf kriptografik alan uzunlukları geçersiz.',
        );
      }
    } on E2eeVerificationException {
      rethrow;
    } catch (_) {
      throw const E2eeVerificationException(
        'Zarf base64 kodlaması bozulmuş.',
      );
    }
  }

  Map<String, dynamic> toJson() => {
        'msgId': msgId,
        'pairId': pairId,
        'senderDeviceId': senderDeviceId,
        'recipientDeviceId': recipientDeviceId,
        'sequenceNumber': sequenceNumber,
        'keyVersion': keyVersion,
        'ciphertext': ciphertext,
        'nonce': nonce,
        'tag': tag,
        'signature': signature,
        'ts': ts,
        'protocolVersion': protocolVersion,
      };

  static EncryptedEnvelope fromJson(Map<String, dynamic> json) {
    final msgId = json['msgId'];
    final pairId = json['pairId'];
    final sender = json['senderDeviceId'];
    final recipient = json['recipientDeviceId'];
    final seq = json['sequenceNumber'];
    final kv = json['keyVersion'];
    final ciphertext = json['ciphertext'];
    final nonce = json['nonce'];
    final tag = json['tag'];
    final signature = json['signature'];
    final ts = json['ts'];
    final proto = json['protocolVersion'];

    if (msgId is! String ||
        pairId is! String ||
        sender is! String ||
        recipient is! String ||
        seq is! num ||
        kv is! num ||
        ciphertext is! String ||
        nonce is! String ||
        tag is! String ||
        signature is! String ||
        ts is! num) {
      throw const E2eeVerificationException('Geçersiz şifreli zarf şeması.');
    }

    final envelope = EncryptedEnvelope(
      msgId: msgId,
      pairId: pairId,
      senderDeviceId: sender,
      recipientDeviceId: recipient,
      sequenceNumber: seq.toInt(),
      keyVersion: kv.toInt(),
      ciphertext: ciphertext,
      nonce: nonce,
      tag: tag,
      signature: signature,
      ts: ts.toInt(),
      protocolVersion: proto is num ? proto.toInt() : legacyProtocolVersion,
    );
    envelope.validateSchema();
    return envelope;
  }
}

/// Real audited E2EE primitives using `package:cryptography`:
/// X25519 key agreement + HKDF-SHA256 + AES-256-GCM AEAD + Ed25519 signatures.
/// Supports `kaza-e2ee-v2` (default) and backward-compatible `kaza-e2ee-v1` decryption.
class E2eeCryptoService {
  E2eeCryptoService();

  static const String _inviteAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  final X25519 _x25519 = X25519();
  final Ed25519 _ed25519 = Ed25519();
  final AesGcm _aesGcm = AesGcm.with256bits();
  final Sha256 _sha256 = Sha256();
  final Random _csprng = Random.secure();

  String generateInviteCode() {
    String chunk(int len) => List<String>.generate(
          len,
          (_) => _inviteAlphabet[_csprng.nextInt(_inviteAlphabet.length)],
        ).join();
    return '${chunk(5)}-${chunk(5)}';
  }

  Future<DeviceIdentity> generateDeviceIdentity({
    required String deviceId,
    required String deviceName,
  }) async {
    final xPair = await _x25519.newKeyPair();
    final ePair = await _ed25519.newKeyPair();
    final xPub = await xPair.extractPublicKey();
    final ePub = await ePair.extractPublicKey();

    return DeviceIdentity(
      deviceId: deviceId,
      deviceName: deviceName,
      x25519KeyPair: xPair,
      ed25519KeyPair: ePair,
      publicBundle: DevicePublicBundle(
        deviceId: deviceId,
        deviceName: deviceName,
        x25519PublicKeyB64: base64Encode(xPub.bytes),
        ed25519PublicKeyB64: base64Encode(ePub.bytes),
      ),
    );
  }

  Future<SecretKey> derivePairKey({
    required SimpleKeyPair localX25519KeyPair,
    required String remoteX25519PublicKeyB64,
    required String pairId,
    required int keyVersion,
    int protocolVersion = EncryptedEnvelope.currentProtocolVersion,
  }) async {
    final List<int> remoteBytes;
    try {
      remoteBytes = base64Decode(remoteX25519PublicKeyB64);
    } catch (_) {
      throw const E2eeVerificationException('Karşı cihaz X25519 anahtarı bozuk.');
    }
    if (remoteBytes.length != 32) {
      throw const E2eeVerificationException('Karşı cihaz X25519 anahtar uzunluğu geçersiz.');
    }

    final remotePub = SimplePublicKey(
      remoteBytes,
      type: KeyPairType.x25519,
    );
    final shared = await _x25519.sharedSecretKey(
      keyPair: localX25519KeyPair,
      remotePublicKey: remotePub,
    );
    final hkdf = Hkdf(
      hmac: Hmac.sha256(),
      outputLength: 32,
    );
    final safeVersion =
        protocolVersion == EncryptedEnvelope.legacyProtocolVersion ? 1 : 2;
    return hkdf.deriveKey(
      secretKey: shared,
      nonce: utf8.encode('kaza-takip-pair-salt-v$safeVersion'),
      info: utf8.encode('kaza-e2ee-v$safeVersion|$pairId|kv$keyVersion'),
    );
  }

  /// Order-independent safety fingerprint shown on both devices to prevent MITM.
  Future<String> computeSafetyFingerprint({
    required DevicePublicBundle local,
    required DevicePublicBundle remote,
  }) async {
    final entries = <String>[
      '${local.x25519PublicKeyB64}:${local.ed25519PublicKeyB64}',
      '${remote.x25519PublicKeyB64}:${remote.ed25519PublicKeyB64}',
    ]..sort();
    final digest = await _sha256.hash(utf8.encode(entries.join('|')));
    final hex = digest.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
    return '${hex.substring(0, 4)}-${hex.substring(4, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}';
  }

  Future<String> sha256Hex(String input) async {
    final digest = await _sha256.hash(utf8.encode(input));
    return digest.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
  }

  Future<EncryptedEnvelope> encryptEnvelope({
    required String msgId,
    required String pairId,
    required DeviceIdentity sender,
    required String recipientDeviceId,
    required int sequenceNumber,
    required int keyVersion,
    required SecretKey pairKey,
    required Map<String, dynamic> payload,
    int? timestampMs,
    int protocolVersion = EncryptedEnvelope.currentProtocolVersion,
  }) async {
    final safeVersion =
        protocolVersion == EncryptedEnvelope.legacyProtocolVersion ? 1 : 2;
    final ts = timestampMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    final nonce = _aesGcm.newNonce();
    final aadString =
        'v$safeVersion|$pairId|${sender.deviceId}|$recipientDeviceId|$msgId|$sequenceNumber|$keyVersion|$ts';
    final plainBytes = utf8.encode(jsonEncode(payload));

    final box = await _aesGcm.encrypt(
      plainBytes,
      secretKey: pairKey,
      nonce: nonce,
      aad: utf8.encode(aadString),
    );

    final cipherB64 = base64Encode(box.cipherText);
    final nonceB64 = base64Encode(box.nonce);
    final tagB64 = base64Encode(box.mac.bytes);
    final signingInput = utf8.encode('$aadString|$nonceB64|$cipherB64|$tagB64');
    final sig = await _ed25519.sign(
      signingInput,
      keyPair: sender.ed25519KeyPair,
    );

    final env = EncryptedEnvelope(
      msgId: msgId,
      pairId: pairId,
      senderDeviceId: sender.deviceId,
      recipientDeviceId: recipientDeviceId,
      sequenceNumber: sequenceNumber,
      keyVersion: keyVersion,
      ciphertext: cipherB64,
      nonce: nonceB64,
      tag: tagB64,
      signature: base64Encode(sig.bytes),
      ts: ts,
      protocolVersion: safeVersion,
    );
    env.validateSchema();
    return env;
  }

  Future<Map<String, dynamic>> decryptEnvelope({
    required EncryptedEnvelope envelope,
    required SecretKey pairKey,
    required String senderEd25519PublicKeyB64,
  }) async {
    envelope.validateSchema();

    final List<int> senderKeyBytes;
    try {
      senderKeyBytes = base64Decode(senderEd25519PublicKeyB64);
    } catch (_) {
      throw const E2eeVerificationException('Gönderici Ed25519 anahtarı bozuk.');
    }
    if (senderKeyBytes.length != 32) {
      throw const E2eeVerificationException('Gönderici Ed25519 anahtar uzunluğu geçersiz.');
    }

    final senderPub = SimplePublicKey(
      senderKeyBytes,
      type: KeyPairType.ed25519,
    );
    final sigOk = await _ed25519.verify(
      utf8.encode(envelope.canonicalSigningText()),
      signature: Signature(
        base64Decode(envelope.signature),
        publicKey: senderPub,
      ),
    );
    if (!sigOk) {
      throw const E2eeVerificationException('Gönderici Ed25519 imzası doğrulanamadı.');
    }

    final box = SecretBox(
      base64Decode(envelope.ciphertext),
      nonce: base64Decode(envelope.nonce),
      mac: Mac(base64Decode(envelope.tag)),
    );
    try {
      final clear = await _aesGcm.decrypt(
        box,
        secretKey: pairKey,
        aad: utf8.encode(envelope.canonicalAad()),
      );
      final decoded = jsonDecode(utf8.decode(clear));
      if (decoded is! Map<String, dynamic>) {
        throw const E2eeVerificationException('Çözülen mesaj formatı geçersiz.');
      }
      return decoded;
    } on SecretBoxAuthenticationError {
      throw const E2eeVerificationException('Şifre çözme/bütünlük doğrulaması başarısız.');
    } on FormatException {
      throw const E2eeVerificationException('Çözülen mesaj UTF-8/JSON biçimi bozuk.');
    }
  }
}
