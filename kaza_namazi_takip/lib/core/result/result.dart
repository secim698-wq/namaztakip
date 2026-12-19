/// Centralized Result<T> and Failure hierarchy for Kaza Namazi Takip.
///
/// Architectural layer: core/result
/// Never log raw plaintext messages, keys, PINs, or personal notes inside [message] or [cause].

sealed class Failure {
  const Failure({
    required this.code,
    required this.userMessageKey,
    this.debugCode,
  });

  final String code;
  final String userMessageKey;
  final String? debugCode;
}

final class DatabaseFailure extends Failure {
  const DatabaseFailure({String? debugCode})
      : super(code: 'DB_ERROR', userMessageKey: 'errDatabase', debugCode: debugCode);
}

final class MigrationFailure extends Failure {
  const MigrationFailure({String? debugCode})
      : super(code: 'MIGRATION_ERROR', userMessageKey: 'errMigration', debugCode: debugCode);
}

final class NetworkFailure extends Failure {
  const NetworkFailure({this.retryable = true, String? debugCode})
      : super(code: 'NETWORK_ERROR', userMessageKey: 'errNetwork', debugCode: debugCode);

  final bool retryable;
}

final class EncryptionFailure extends Failure {
  const EncryptionFailure({String? debugCode})
      : super(code: 'CRYPTO_ENCRYPT', userMessageKey: 'errEncryption', debugCode: debugCode);
}

final class DecryptionFailure extends Failure {
  const DecryptionFailure({String? debugCode})
      : super(code: 'CRYPTO_DECRYPT', userMessageKey: 'errDecryption', debugCode: debugCode);
}

final class InvalidKeyFailure extends Failure {
  const InvalidKeyFailure({String? debugCode})
      : super(code: 'INVALID_KEY', userMessageKey: 'errInvalidKey', debugCode: debugCode);
}

final class ReplayDetectedFailure extends Failure {
  const ReplayDetectedFailure()
      : super(code: 'REPLAY_DETECTED', userMessageKey: 'errReplayDetected');
}

final class PairingFailure extends Failure {
  const PairingFailure({String? debugCode})
      : super(code: 'PAIRING_ERROR', userMessageKey: 'errPairing', debugCode: debugCode);
}

final class DeviceRevokedFailure extends Failure {
  const DeviceRevokedFailure()
      : super(code: 'DEVICE_REVOKED', userMessageKey: 'errDeviceRevoked');
}

final class BackupIntegrityFailure extends Failure {
  const BackupIntegrityFailure({String? debugCode})
      : super(code: 'BACKUP_INTEGRITY', userMessageKey: 'errBackupIntegrity', debugCode: debugCode);
}

final class ValidationFailure extends Failure {
  const ValidationFailure({required super.userMessageKey, String? debugCode})
      : super(code: 'VALIDATION', debugCode: debugCode);
}

final class UnknownFailure extends Failure {
  const UnknownFailure({String? debugCode})
      : super(code: 'UNKNOWN', userMessageKey: 'errUnknown', debugCode: debugCode);
}

sealed class Result<T> {
  const Result();

  bool get isSuccess => this is Success<T>;
  bool get isFailure => this is Err<T>;

  R fold<R>(R Function(Failure failure) onFailure, R Function(T value) onSuccess) {
    return switch (this) {
      Success<T>(:final value) => onSuccess(value),
      Err<T>(:final failure) => onFailure(failure),
    };
  }
}

final class Success<T> extends Result<T> {
  const Success(this.value);
  final T value;
}

final class Err<T> extends Result<T> {
  const Err(this.failure);
  final Failure failure;
}
