import 'package:flutter_test/flutter_test.dart';
import 'package:kaza_namazi_takip/services/auth_admin_service.dart';

class _InMemoryAuthStore extends KeyValueAuthStore {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }
}

void main() {
  group('AuthAdminService & RBAC', () {
    test('One-time initial admin claim locks after first admin is created', () async {
      final store = _InMemoryAuthStore();
      final auth = AuthAdminService(store: store, pbkdf2Iterations: 1000);

      expect(await auth.isAdminClaimed(), isFalse);
      final admin = await auth.claimInitialAdmin(
        username: 'yonetici',
        displayName: 'Yönetici',
        password: 'StrongPassword!42',
      );
      expect(admin.isAdmin, isTrue);
      expect(await auth.isAdminClaimed(), isTrue);

      expect(
        () => auth.claimInitialAdmin(
          username: 'ikinci',
          displayName: 'İkinci',
          password: 'AnotherPassword!99',
        ),
        throwsA(isA<AuthAccessException>()),
      );
    });

    test('Standard user cannot call admin-only actions or change permissions', () async {
      final store = _InMemoryAuthStore();
      final auth = AuthAdminService(store: store, pbkdf2Iterations: 1000);

      await auth.claimInitialAdmin(
        username: 'owner',
        displayName: 'Owner',
        password: 'OwnerPassword!1',
      );
      auth.logout();

      final user = await auth.registerUser(
        username: 'uye1',
        displayName: 'Üye 1',
        password: 'MemberPassword!1',
      );
      expect(user.isAdmin, isFalse);

      expect(() => auth.listUsers(), throwsA(isA<AuthAccessException>()));
      expect(
        () => auth.updatePermissions(const AppPermissionsConfig(allowMessaging: false)),
        throwsA(isA<AuthAccessException>()),
      );
      expect(
        () => auth.deleteUser('owner'),
        throwsA(isA<AuthAccessException>()),
      );
    });

    test('Admin can update permissions, suspend users, and cannot self-delete', () async {
      final store = _InMemoryAuthStore();
      final auth = AuthAdminService(store: store, pbkdf2Iterations: 1000);

      await auth.claimInitialAdmin(
        username: 'owner',
        displayName: 'Owner',
        password: 'OwnerPassword!1',
      );
      auth.logout();
      await auth.registerUser(
        username: 'uye1',
        displayName: 'Üye 1',
        password: 'MemberPassword!1',
      );
      auth.logout();

      final admin = await auth.login(
        username: 'owner',
        password: 'OwnerPassword!1',
      );
      expect(admin.isAdmin, isTrue);

      final listedUsers = await auth.listUsers();
      expect(
        listedUsers.map((u) => u.username).toList(),
        containsAll(<String>['owner', 'uye1']),
      );

      await auth.updatePermissions(
        const AppPermissionsConfig(
          allowRegistration: false,
          allowMessaging: false,
          adminAnnouncement: 'Kısa bakım',
        ),
      );
      expect(auth.permissions.allowRegistration, isFalse);
      expect(auth.permissions.allowMessaging, isFalse);
      expect(auth.permissions.adminAnnouncement, equals('Kısa bakım'));

      await auth.setUserActive(username: 'uye1', isActive: false);
      expect(() => auth.deleteUser('owner'), throwsA(isA<AuthAccessException>()));

      auth.logout();
      expect(
        () => auth.login(username: 'uye1', password: 'MemberPassword!1'),
        throwsA(isA<AuthAccessException>()),
      );
    });

    test('Exponential lockout engages after 5 failed login attempts', () async {
      final store = _InMemoryAuthStore();
      final auth = AuthAdminService(store: store, pbkdf2Iterations: 1000);

      await auth.claimInitialAdmin(
        username: 'owner',
        displayName: 'Owner',
        password: 'OwnerPassword!1',
      );
      auth.logout();

      for (var i = 0; i < 5; i += 1) {
        await expectLater(
          () => auth.login(username: 'owner', password: 'wrong'),
          throwsA(isA<AuthAccessException>()),
        );
      }
      expect(await auth.remainingLockoutSeconds(), greaterThan(0));
      await expectLater(
        () => auth.login(username: 'owner', password: 'OwnerPassword!1'),
        throwsA(isA<AuthAccessException>()),
      );
    });
  });
}
