import 'dart:convert';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum AuthRole {
  user('user', 'Kullanıcı'),
  admin('admin', 'Yönetici');

  const AuthRole(this.id, this.label);
  final String id;
  final String label;

  static AuthRole fromId(String id) {
    return id == AuthRole.admin.id ? AuthRole.admin : AuthRole.user;
  }
}

class AuthAccessException implements Exception {
  const AuthAccessException(this.message);
  final String message;

  @override
  String toString() => message;
}

class KeyValueAuthStore {
  const KeyValueAuthStore();

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  Future<String?> read(String key) => _storage.read(key: key);

  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  Future<void> delete(String key) => _storage.delete(key: key);
}

class StoredUserAccount {
  const StoredUserAccount({
    required this.username,
    required this.displayName,
    required this.role,
    required this.saltB64,
    required this.passwordHashB64,
    required this.isActive,
    required this.createdAtMs,
    this.lastLoginAtMs,
  });

  final String username;
  final String displayName;
  final AuthRole role;
  final String saltB64;
  final String passwordHashB64;
  final bool isActive;
  final int createdAtMs;
  final int? lastLoginAtMs;

  StoredUserAccount copyWith({
    String? displayName,
    AuthRole? role,
    String? saltB64,
    String? passwordHashB64,
    bool? isActive,
    int? lastLoginAtMs,
  }) {
    return StoredUserAccount(
      username: username,
      displayName: displayName ?? this.displayName,
      role: role ?? this.role,
      saltB64: saltB64 ?? this.saltB64,
      passwordHashB64: passwordHashB64 ?? this.passwordHashB64,
      isActive: isActive ?? this.isActive,
      createdAtMs: createdAtMs,
      lastLoginAtMs: lastLoginAtMs ?? this.lastLoginAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'username': username,
        'displayName': displayName,
        'role': role.id,
        'saltB64': saltB64,
        'passwordHashB64': passwordHashB64,
        'isActive': isActive,
        'createdAtMs': createdAtMs,
        'lastLoginAtMs': lastLoginAtMs,
      };

  static StoredUserAccount fromJson(Map<String, dynamic> json) {
    return StoredUserAccount(
      username: json['username'] as String,
      displayName: (json['displayName'] as String?) ?? (json['username'] as String),
      role: AuthRole.fromId((json['role'] as String?) ?? 'user'),
      saltB64: json['saltB64'] as String,
      passwordHashB64: json['passwordHashB64'] as String,
      isActive: (json['isActive'] as bool?) ?? true,
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      lastLoginAtMs: (json['lastLoginAtMs'] as num?)?.toInt(),
    );
  }
}

/// Public account summary passed to UI; never includes salt or password hash.
class UserAccountSummary {
  const UserAccountSummary({
    required this.username,
    required this.displayName,
    required this.role,
    required this.isActive,
    required this.createdAtMs,
    this.lastLoginAtMs,
  });

  final String username;
  final String displayName;
  final AuthRole role;
  final bool isActive;
  final int createdAtMs;
  final int? lastLoginAtMs;
}

class AuthSession {
  const AuthSession({
    required this.username,
    required this.displayName,
    required this.role,
    required this.loggedInAtMs,
  });

  final String username;
  final String displayName;
  final AuthRole role;
  final int loggedInAtMs;

  bool get isAdmin => role == AuthRole.admin;
}

class AppPermissionsConfig {
  const AppPermissionsConfig({
    this.allowRegistration = true,
    this.allowMessaging = true,
    this.allowProgressSharing = true,
    this.requirePinForMessages = false,
    this.maintenanceMode = false,
    this.adminAnnouncement = '',
  });

  final bool allowRegistration;
  final bool allowMessaging;
  final bool allowProgressSharing;
  final bool requirePinForMessages;
  final bool maintenanceMode;
  final String adminAnnouncement;

  AppPermissionsConfig copyWith({
    bool? allowRegistration,
    bool? allowMessaging,
    bool? allowProgressSharing,
    bool? requirePinForMessages,
    bool? maintenanceMode,
    String? adminAnnouncement,
  }) {
    return AppPermissionsConfig(
      allowRegistration: allowRegistration ?? this.allowRegistration,
      allowMessaging: allowMessaging ?? this.allowMessaging,
      allowProgressSharing: allowProgressSharing ?? this.allowProgressSharing,
      requirePinForMessages: requirePinForMessages ?? this.requirePinForMessages,
      maintenanceMode: maintenanceMode ?? this.maintenanceMode,
      adminAnnouncement: adminAnnouncement ?? this.adminAnnouncement,
    );
  }

  Map<String, dynamic> toJson() => {
        'allowRegistration': allowRegistration,
        'allowMessaging': allowMessaging,
        'allowProgressSharing': allowProgressSharing,
        'requirePinForMessages': requirePinForMessages,
        'maintenanceMode': maintenanceMode,
        'adminAnnouncement': adminAnnouncement,
      };

  static AppPermissionsConfig fromJson(Map<String, dynamic> json) {
    return AppPermissionsConfig(
      allowRegistration: (json['allowRegistration'] as bool?) ?? true,
      allowMessaging: (json['allowMessaging'] as bool?) ?? true,
      allowProgressSharing: (json['allowProgressSharing'] as bool?) ?? false,
      requirePinForMessages: (json['requirePinForMessages'] as bool?) ?? false,
      maintenanceMode: (json['maintenanceMode'] as bool?) ?? false,
      adminAnnouncement: (json['adminAnnouncement'] as String?) ?? '',
    );
  }
}

/// Encrypted envelope metadata item exposed to the Admin panel.
/// Contains zero plaintext content or private keys.
class EnvelopeMetadataRecord {
  const EnvelopeMetadataRecord({
    required this.msgId,
    required this.pairId,
    required this.senderDeviceId,
    required this.recipientDeviceId,
    required this.sequenceNumber,
    required this.statusLabel,
    required this.byteSize,
    required this.timestampMs,
  });

  final String msgId;
  final String pairId;
  final String senderDeviceId;
  final String recipientDeviceId;
  final int sequenceNumber;
  final String statusLabel;
  final int byteSize;
  final int timestampMs;
}

/// Local-first authentication, RBAC, and app-permissions service.
/// Uses salted PBKDF2-HMAC-SHA256 password hashing with zero hardcoded secrets
/// and enforces role checks on every privileged mutation.
class AuthAdminService {
  AuthAdminService({
    KeyValueAuthStore? store,
    int pbkdf2Iterations = 100000,
  })  : _store = store ?? const KeyValueAuthStore(),
        _pbkdf2Iterations = pbkdf2Iterations;

  static final AuthAdminService instance = AuthAdminService();

  static const String _usersKey = 'kaza_auth_users_v1';
  static const String _permissionsKey = 'kaza_admin_permissions_v1';
  static const String _failedAttemptsKey = 'kaza_auth_failed_attempts_v1';
  static const String _lockedUntilKey = 'kaza_auth_locked_until_ms_v1';
  static const int maxAttemptsBeforeLockout = 5;

  final KeyValueAuthStore _store;
  final int _pbkdf2Iterations;
  final Random _csprng = Random.secure();

  AuthSession? _currentSession;
  AppPermissionsConfig _cachedPermissions = const AppPermissionsConfig();

  AuthSession? get currentSession => _currentSession;
  AppPermissionsConfig get permissions => _cachedPermissions;

  String _normalizeUsername(String raw) => raw.trim().toLowerCase();

  bool _isValidUsername(String username) {
    final normalized = _normalizeUsername(username);
    return RegExp(r'^[a-z0-9._-]{3,32}$').hasMatch(normalized);
  }

  List<int> _generateSalt() =>
      List<int>.generate(16, (_) => _csprng.nextInt(256));

  Future<List<int>> _deriveHash(String password, List<int> salt) async {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: _pbkdf2Iterations,
      bits: 256,
    );
    final key = await pbkdf2.deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
    return key.extractBytes();
  }

  bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i += 1) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  Future<Map<String, StoredUserAccount>> _loadUsers() async {
    final raw = await _store.read(_usersKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final map = <String, StoredUserAccount>{};
      for (final entry in decoded.entries) {
        if (entry.value is Map<String, dynamic>) {
          map[entry.key] =
              StoredUserAccount.fromJson(entry.value as Map<String, dynamic>);
        }
      }
      return map;
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveUsers(Map<String, StoredUserAccount> users) async {
    final encoded = jsonEncode(
      users.map((key, value) => MapEntry(key, value.toJson())),
    );
    await _store.write(_usersKey, encoded);
  }

  Future<AppPermissionsConfig> loadPermissions() async {
    final raw = await _store.read(_permissionsKey);
    if (raw == null || raw.isEmpty) {
      _cachedPermissions = const AppPermissionsConfig();
      return _cachedPermissions;
    }
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _cachedPermissions = AppPermissionsConfig.fromJson(decoded);
    } catch (_) {
      _cachedPermissions = const AppPermissionsConfig();
    }
    return _cachedPermissions;
  }

  Future<bool> isAdminClaimed() async {
    final users = await _loadUsers();
    return users.values.any((u) => u.role == AuthRole.admin);
  }

  Future<int> remainingLockoutSeconds() async {
    final raw = await _store.read(_lockedUntilKey);
    final lockedUntilMs = int.tryParse(raw ?? '') ?? 0;
    final diffMs = lockedUntilMs - DateTime.now().millisecondsSinceEpoch;
    return diffMs > 0 ? (diffMs / 1000).ceil() : 0;
  }

  /// One-time bootstrap that lets the owner pick their own admin username & password
  /// on first run. Locks permanently once an admin account exists.
  Future<AuthSession> claimInitialAdmin({
    required String username,
    required String displayName,
    required String password,
  }) async {
    final users = await _loadUsers();
    if (users.values.any((u) => u.role == AuthRole.admin)) {
      throw const AuthAccessException(
        'Yönetici hesabı zaten oluşturulmuş. Giriş yapın.',
      );
    }
    final normalized = _normalizeUsername(username);
    if (!_isValidUsername(normalized)) {
      throw const AuthAccessException(
        'Kullanıcı adı 3-32 karakter (harf, rakam, ., _, -) olmalıdır.',
      );
    }
    if (password.length < 8) {
      throw const AuthAccessException(
        'Yönetici şifresi en az 8 karakter olmalıdır.',
      );
    }
    final salt = _generateSalt();
    final hash = await _deriveHash(password, salt);
    final now = DateTime.now().millisecondsSinceEpoch;
    final cleanDisplay = displayName.trim().isEmpty ? normalized : displayName.trim();

    users[normalized] = StoredUserAccount(
      username: normalized,
      displayName: cleanDisplay,
      role: AuthRole.admin,
      saltB64: base64Encode(salt),
      passwordHashB64: base64Encode(hash),
      isActive: true,
      createdAtMs: now,
      lastLoginAtMs: now,
    );
    await _saveUsers(users);
    await loadPermissions();

    final session = AuthSession(
      username: normalized,
      displayName: cleanDisplay,
      role: AuthRole.admin,
      loggedInAtMs: now,
    );
    _currentSession = session;
    return session;
  }

  Future<AuthSession> registerUser({
    required String username,
    required String displayName,
    required String password,
  }) async {
    final perms = await loadPermissions();
    if (!perms.allowRegistration) {
      throw const AuthAccessException(
        'Yeni kullanıcı kaydı yönetici tarafından geçici olarak kapatıldı.',
      );
    }
    final normalized = _normalizeUsername(username);
    if (!_isValidUsername(normalized)) {
      throw const AuthAccessException(
        'Kullanıcı adı 3-32 karakter (harf, rakam, ., _, -) olmalıdır.',
      );
    }
    if (password.length < 8) {
      throw const AuthAccessException('Şifre en az 8 karakter olmalıdır.');
    }
    final users = await _loadUsers();
    if (users.containsKey(normalized)) {
      throw const AuthAccessException('Bu kullanıcı adı zaten kayıtlı.');
    }

    final salt = _generateSalt();
    final hash = await _deriveHash(password, salt);
    final now = DateTime.now().millisecondsSinceEpoch;
    final cleanDisplay = displayName.trim().isEmpty ? normalized : displayName.trim();

    users[normalized] = StoredUserAccount(
      username: normalized,
      displayName: cleanDisplay,
      role: AuthRole.user,
      saltB64: base64Encode(salt),
      passwordHashB64: base64Encode(hash),
      isActive: true,
      createdAtMs: now,
      lastLoginAtMs: now,
    );
    await _saveUsers(users);

    final session = AuthSession(
      username: normalized,
      displayName: cleanDisplay,
      role: AuthRole.user,
      loggedInAtMs: now,
    );
    _currentSession = session;
    return session;
  }

  Future<AuthSession> login({
    required String username,
    required String password,
  }) async {
    final lockSec = await remainingLockoutSeconds();
    if (lockSec > 0) {
      throw AuthAccessException(
        'Çok fazla hatalı deneme. $lockSec sn sonra tekrar deneyin.',
      );
    }

    final normalized = _normalizeUsername(username);
    final users = await _loadUsers();
    final account = users[normalized];

    if (account == null) {
      await _recordFailedAttempt();
      throw const AuthAccessException('Kullanıcı adı veya şifre hatalı.');
    }
    if (!account.isActive) {
      throw const AuthAccessException(
        'Bu hesap yönetici tarafından askıya alınmış.',
      );
    }

    final salt = base64Decode(account.saltB64);
    final expectedHash = base64Decode(account.passwordHashB64);
    final actualHash = await _deriveHash(password, salt);

    if (!_constantTimeEquals(actualHash, expectedHash)) {
      await _recordFailedAttempt();
      throw const AuthAccessException('Kullanıcı adı veya şifre hatalı.');
    }

    await _store.delete(_failedAttemptsKey);
    await _store.delete(_lockedUntilKey);

    final now = DateTime.now().millisecondsSinceEpoch;
    users[normalized] = account.copyWith(lastLoginAtMs: now);
    await _saveUsers(users);
    await loadPermissions();

    final session = AuthSession(
      username: account.username,
      displayName: account.displayName,
      role: account.role,
      loggedInAtMs: now,
    );
    _currentSession = session;
    return session;
  }

  Future<void> _recordFailedAttempt() async {
    final raw = await _store.read(_failedAttemptsKey);
    final next = (int.tryParse(raw ?? '') ?? 0) + 1;
    await _store.write(_failedAttemptsKey, '$next');
    if (next >= maxAttemptsBeforeLockout) {
      final exp = (next - maxAttemptsBeforeLockout).clamp(0, 6);
      final durationMs = 30000 * (1 << exp);
      final untilMs = DateTime.now().millisecondsSinceEpoch + durationMs;
      await _store.write(_lockedUntilKey, '$untilMs');
    }
  }

  void logout() {
    _currentSession = null;
  }

  void _requireAdmin() {
    final session = _currentSession;
    if (session == null || !session.isAdmin) {
      throw const AuthAccessException(
        'Bu işlem için yönetici yetkisi gereklidir.',
      );
    }
  }

  Future<List<UserAccountSummary>> listUsers() async {
    _requireAdmin();
    final users = await _loadUsers();
    final list = users.values
        .map(
          (u) => UserAccountSummary(
            username: u.username,
            displayName: u.displayName,
            role: u.role,
            isActive: u.isActive,
            createdAtMs: u.createdAtMs,
            lastLoginAtMs: u.lastLoginAtMs,
          ),
        )
        .toList()
      ..sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));
    return list;
  }

  Future<void> setUserActive({
    required String username,
    required bool isActive,
  }) async {
    _requireAdmin();
    final normalized = _normalizeUsername(username);
    if (normalized == _currentSession?.username && !isActive) {
      throw const AuthAccessException(
        'Kendi aktif yönetici hesabınızı askıya alamazsınız.',
      );
    }
    final users = await _loadUsers();
    final existing = users[normalized];
    if (existing == null) return;
    users[normalized] = existing.copyWith(isActive: isActive);
    await _saveUsers(users);
  }

  Future<void> setUserRole({
    required String username,
    required AuthRole role,
  }) async {
    _requireAdmin();
    final normalized = _normalizeUsername(username);
    if (normalized == _currentSession?.username && role != AuthRole.admin) {
      throw const AuthAccessException(
        'Kendi yönetici yetkinizi kaldıramazsınız.',
      );
    }
    final users = await _loadUsers();
    final existing = users[normalized];
    if (existing == null) return;
    users[normalized] = existing.copyWith(role: role);
    await _saveUsers(users);
  }

  Future<void> deleteUser(String username) async {
    _requireAdmin();
    final normalized = _normalizeUsername(username);
    if (normalized == _currentSession?.username) {
      throw const AuthAccessException('Kendi yönetici hesabınızı silemezsiniz.');
    }
    final users = await _loadUsers();
    users.remove(normalized);
    await _saveUsers(users);
  }

  Future<AppPermissionsConfig> updatePermissions(
    AppPermissionsConfig next,
  ) async {
    _requireAdmin();
    _cachedPermissions = next;
    await _store.write(_permissionsKey, jsonEncode(next.toJson()));
    return next;
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final session = _currentSession;
    if (session == null) {
      throw const AuthAccessException('Önce giriş yapmalısınız.');
    }
    if (newPassword.length < 8) {
      throw const AuthAccessException('Yeni şifre en az 8 karakter olmalıdır.');
    }
    final users = await _loadUsers();
    final account = users[session.username];
    if (account == null) {
      throw const AuthAccessException('Hesap bulunamadı.');
    }
    final oldSalt = base64Decode(account.saltB64);
    final oldExpected = base64Decode(account.passwordHashB64);
    final oldActual = await _deriveHash(currentPassword, oldSalt);
    if (!_constantTimeEquals(oldActual, oldExpected)) {
      throw const AuthAccessException('Mevcut şifre hatalı.');
    }
    final newSalt = _generateSalt();
    final newHash = await _deriveHash(newPassword, newSalt);
    users[session.username] = account.copyWith(
      saltB64: base64Encode(newSalt),
      passwordHashB64: base64Encode(newHash),
    );
    await _saveUsers(users);
  }
}
