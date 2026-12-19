import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../result/result.dart';

/// Public metadata for a device identity (safe to display and transmit during pairing).
class DevicePublicIdentity {
  const DevicePublicIdentity({
    required this.deviceId,
    required this.x25519PublicKeyBase64,
    required this.ed25519PublicKeyBase64,
    required this.fingerprintHex,
    required this.keyVersion,
    required this.createdAtUtcMs,
  });

  final String deviceId;
  final String x25519PublicKeyBase64;
  final String ed25519PublicKeyBase64;
  final String fingerprintHex;
  final int keyVersion;
  final int createdAtUtcMs;

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'x25519PublicKey': x25519PublicKeyBase64,
        'ed25519PublicKey': ed25519PublicKeyBase64,
        'fingerprintHex': fingerprintHex,
        'keyVersion': keyVersion,
        'createdAtUtcMs': createdAtUtcMs,
      };
}

/// Manages this device's long-term identity keypairs:
/// - X25519 for Diffie-Hellman key agreement
/// - Ed25519 for envelope signatures
///
/// Storage note:
/// `flutter_secure_storage` uses Android Keystore to wrap secrets on supported devices.
/// However, software-backed keystores and rooted devices remain residual risks.
/// Private keys NEVER leave the device and are NEVER logged.
class DeviceIdentityService {
  DeviceIdentityService({
    FlutterSecureStorage? secureStorage,
    X25519? x25519,
    Ed25519? ed25519,
    Sha256? sha256,
  })  : _storage = secureStorage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            ),
        _x25519 = x25519 ?? X25519(),
        _ed25519 = ed25519 ?? Ed25519(),
        _sha256 = sha256 ?? Sha256();

  static const _kDeviceId = 'kaza_device_id_v1';
  static const _kX25519Seed = 'kaza_x25519_seed_v1';
  static const _kEd25519Seed = 'kaza_ed25519_seed_v1';
  static const _kKeyVersion = 'kaza_key_version_v1';
  static const _kCreatedAt = 'kaza_identity_created_v1';

  final FlutterSecureStorage _storage;
  final X25519 _x25519;
  final Ed25519 _ed25519;
  final Sha256 _sha256;

  /// Loads existing identity or generates a fresh CSPRNG-backed identity once.
  Future<Result<DevicePublicIdentity>> getOrCreatePublicIdentity({
    required String Function() generateUuidV4,
    required int nowUtcMs,
  }) async {
    try {
      String? deviceId = await _storage.read(key: _kDeviceId);
      String? xSeedB64 = await _storage.read(key: _kX25519Seed);
      String? eSeedB64 = await _storage.read(key: _kEd25519Seed);
      String? verStr = await _storage.read(key: _kKeyVersion);
      String? createdStr = await _storage.read(key: _kCreatedAt);

      if (deviceId == null || xSeedB64 == null || eSeedB64 == null) {
        final xPair = await _x25519.newKeyPair();
        final ePair = await _ed25519.newKeyPair();
        final xSeed = await xPair.extractPrivateKeyBytes();
        final eSeed = await ePair.extractPrivateKeyBytes();

        deviceId = generateUuidV4();
        xSeedB64 = base64Encode(xSeed);
        eSeedB64 = base64Encode(eSeed);
        verStr = '1';
        createdStr = nowUtcMs.toString();

        await _storage.write(key: _kDeviceId, value: deviceId);
        await _storage.write(key: _kX25519Seed, value: xSeedB64);
        await _storage.write(key: _kEd25519Seed, value: eSeedB64);
        await _storage.write(key: _kKeyVersion, value: verStr);
        await _storage.write(key: _kCreatedAt, value: createdStr);
      }

      final xPair = await _x25519.newKeyPairFromSeed(base64Decode(xSeedB64));
      final ePair = await _ed25519.newKeyPairFromSeed(base64Decode(eSeedB64));
      final xPub = await xPair.extractPublicKey();
      final ePub = await ePair.extractPublicKey();

      final fp = await computeFingerprint(xPub.bytes, ePub.bytes);
      return Success(
        DevicePublicIdentity(
          deviceId: deviceId,
          x25519PublicKeyBase64: base64Encode(xPub.bytes),
          ed25519PublicKeyBase64: base64Encode(ePub.bytes),
          fingerprintHex: fp,
          keyVersion: int.tryParse(verStr ?? '1') ?? 1,
          createdAtUtcMs: int.tryParse(createdStr ?? '') ?? nowUtcMs,
        ),
      );
    } catch (_) {
      return const Err(InvalidKeyFailure(debugCode: 'identity_load_or_create_failed'));
    }
  }

  /// Short-lived extraction for X25519 DH agreement.
  /// Dart does not guarantee deterministic zeroization of GC-managed heap objects;
  /// keep private key references strictly inside the smallest async scope.
  Future<SimpleKeyPair> loadX25519KeyPair() async {
    final seedB64 = await _storage.read(key: _kX25519Seed);
    if (seedB64 == null) {
      throw StateError('Missing X25519 device identity key');
    }
    final bytes = Uint8List.fromList(base64Decode(seedB64));
    try {
      return await _x25519.newKeyPairFromSeed(bytes);
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  Future<SimpleKeyPair> loadEd25519KeyPair() async {
    final seedB64 = await _storage.read(key: _kEd25519Seed);
    if (seedB64 == null) {
      throw StateError('Missing Ed25519 device identity key');
    }
    final bytes = Uint8List.fromList(base64Decode(seedB64));
    try {
      return await _ed25519.newKeyPairFromSeed(bytes);
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  Future<String> computeFingerprint(List<int> xPubBytes, List<int> ePubBytes) async {
    final combined = <int>[...xPubBytes, 0x7C, ...ePubBytes];
    final digest = await _sha256.hash(combined);
    return digest.bytes
        .take(16)
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(':');
  }
}
