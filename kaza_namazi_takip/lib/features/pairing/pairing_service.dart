import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import '../../core/crypto/device_identity_service.dart';
import '../../core/result/result.dart';

enum PairingStatus {
  created,
  pending,
  accepted,
  keyExchange,
  verificationRequired,
  paired,
  rejected,
  expired,
  revoked,
  failed,
}

/// Safe QR payload for device pairing: contains NO private keys or long-term secrets.
class PairingQrPayload {
  const PairingQrPayload({
    required this.protocolVersion,
    required this.invitationId,
    required this.pairId,
    required this.expiresAtUtcMs,
    required this.inviterIdentity,
  });

  final int protocolVersion;
  final String invitationId;
  final String pairId;
  final int expiresAtUtcMs;
  final DevicePublicIdentity inviterIdentity;

  String encode() => jsonEncode({
        'v': protocolVersion,
        'inv': invitationId,
        'pair': pairId,
        'exp': expiresAtUtcMs,
        'id': inviterIdentity.toJson(),
      });
}

class GeneratedInvitation {
  const GeneratedInvitation({
    required this.invitationId,
    required this.pairId,
    required this.oneTimeCodeDisplay,
    required this.oneTimeCodeSha256Hex,
    required this.expiresAtUtcMs,
    required this.qrPayload,
  });

  final String invitationId;
  final String pairId;

  /// Shown once to the user. NEVER send plaintext code to Firestore; store only [oneTimeCodeSha256Hex].
  final String oneTimeCodeDisplay;
  final String oneTimeCodeSha256Hex;
  final int expiresAtUtcMs;
  final PairingQrPayload qrPayload;
}

class PairingService {
  PairingService({Sha256? sha256}) : _sha256 = sha256 ?? Sha256();

  static const _alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  static const int maxCodeAttempts = 5;
  final Sha256 _sha256;
  final Random _csprng = Random.secure();

  Future<GeneratedInvitation> createInvitation({
    required String invitationId,
    required String pairId,
    required DevicePublicIdentity inviter,
    required int nowUtcMs,
    Duration ttl = const Duration(minutes: 10),
  }) async {
    final code = _generateCode(10);
    final codeHash = await hashInviteCode(code, invitationId);
    final expiresAt = nowUtcMs + ttl.inMilliseconds;

    return GeneratedInvitation(
      invitationId: invitationId,
      pairId: pairId,
      oneTimeCodeDisplay: '${code.substring(0, 5)}-${code.substring(5)}',
      oneTimeCodeSha256Hex: codeHash,
      expiresAtUtcMs: expiresAt,
      qrPayload: PairingQrPayload(
        protocolVersion: 1,
        invitationId: invitationId,
        pairId: pairId,
        expiresAtUtcMs: expiresAt,
        inviterIdentity: inviter,
      ),
    );
  }

  Future<String> hashInviteCode(String rawCode, String invitationId) async {
    final normalized = rawCode.replaceAll('-', '').trim().toUpperCase();
    final digest = await _sha256.hash(utf8.encode('kaza_inv_v1|$invitationId|$normalized'));
    return digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<Result<PairingStatus>> verifyInviteAttempt({
    required String submittedCode,
    required String invitationId,
    required String expectedHashHex,
    required int expiresAtUtcMs,
    required int nowUtcMs,
    required int currentAttempts,
  }) async {
    if (nowUtcMs > expiresAtUtcMs) return const Success(PairingStatus.expired);
    if (currentAttempts >= maxCodeAttempts) {
      return const Err(PairingFailure(debugCode: 'max_attempts_exceeded'));
    }

    final actualHash = await hashInviteCode(submittedCode, invitationId);
    if (!_constantTimeEquals(actualHash, expectedHashHex)) {
      return const Err(PairingFailure(debugCode: 'invalid_invite_code'));
    }
    return const Success(PairingStatus.verificationRequired);
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  String _generateCode(int length) {
    return List.generate(length, (_) => _alphabet[_csprng.nextInt(_alphabet.length)]).join();
  }
}
