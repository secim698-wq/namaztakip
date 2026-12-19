import 'package:flutter_test/flutter_test.dart';
import 'package:kaza_namazi_takip/features/messaging/contacts_directory_service.dart';

void main() {
  group('UsernameValidator & ContactsDirectoryService (v6)', () {
    test('normalizes, validates usernames, and enforces cooldown period', () {
      expect(UsernameValidator.normalize('  @Ayhan_01 '), equals('ayhan_01'));
      expect(UsernameValidator.isValid('@ayhan.kaza'), isTrue);
      expect(UsernameValidator.isValid('ab'), isFalse);
      expect(UsernameValidator.isValid('invalid name!'), isFalse);
      expect(UsernameValidator.formatHandle('Ayhan'), equals('@ayhan'));

      const nowMs = 1700000000000;
      const twoDaysAgoMs = nowMs - (2 * 24 * 60 * 60 * 1000);
      const twentyDaysAgoMs = nowMs - (20 * 24 * 60 * 60 * 1000);
      expect(
        UsernameValidator.canChangeUsername(
          lastChangedAtMs: twoDaysAgoMs,
          nowMs: nowMs,
        ),
        isFalse,
      );
      expect(
        UsernameValidator.canChangeUsername(
          lastChangedAtMs: twentyDaysAgoMs,
          nowMs: nowMs,
        ),
        isTrue,
      );
    });

    test('supports instant @username search, message requests, accept, reject, and block', () {
      final service = ContactsDirectoryService();
      service.addOrUpdateContact(
        rawUsername: 'ayse_dua',
        displayName: 'Ayşe',
        trustStatus: ContactTrustStatus.verified,
      );
      final reqConv = service.openOrCreateDirectConversation(
        rawUsername: 'yeni_kisi',
        displayName: 'Yeni Kişi',
        asRequest: true,
      );
      expect(reqConv.isRequest, isTrue);
      expect(service.requestConversations().length, equals(1));
      expect(service.searchContacts('@ayse').single.username, equals('ayse_dua'));

      service.acceptRequest('yeni_kisi');
      expect(service.requestConversations(), isEmpty);
      expect(
        service.activeConversations().any((c) => c.peerUsername == 'yeni_kisi'),
        isTrue,
      );

      service.blockContact('yeni_kisi');
      expect(service.blockedContacts.length, equals(1));
      expect(service.searchContacts('yeni_kisi'), isEmpty);
      expect(
        service.activeConversations().any((c) => c.peerUsername == 'yeni_kisi'),
        isFalse,
      );

      service.openOrCreateDirectConversation(
        rawUsername: 'spam_user',
        asRequest: true,
      );
      service.rejectRequest('spam_user');
      expect(service.requestConversations(), isEmpty);
    });

    test('handles pin, archive, mute, reactions, and disappearing TTL expiry', () {
      final service = ContactsDirectoryService();
      final c1 = service.openOrCreateDirectConversation(rawUsername: 'birinci');
      final c2 = service.openOrCreateDirectConversation(rawUsername: 'ikinci');

      service.touchConversation(c1.convId, 1000);
      service.touchConversation(c2.convId, 2000);
      expect(service.activeConversations().first.convId, equals(c2.convId));

      service.togglePin(c1.convId);
      expect(service.activeConversations().first.convId, equals(c1.convId));

      service.toggleArchive(c2.convId);
      expect(service.activeConversations(includeArchived: true).length, equals(1));
      expect(service.activeConversations().length, equals(1));

      service.toggleMute('birinci');
      expect(service.searchContacts('birinci').single.isMuted, isTrue);

      final afterAdd = service.toggleReaction(msgId: 'm1', emoji: '🤲');
      expect(afterAdd.contains('🤲'), isTrue);
      final afterRemove = service.toggleReaction(msgId: 'm1', emoji: '🤲');
      expect(afterRemove, isEmpty);

      expect(
        ContactsDirectoryService.isMessageExpired(
          sentAtMs: 0,
          ttl: DisappearingTtlOption.oneHour,
          nowMs: 3600 * 1000,
        ),
        isTrue,
      );
      expect(
        ContactsDirectoryService.isMessageExpired(
          sentAtMs: 0,
          ttl: DisappearingTtlOption.off,
          nowMs: 999999999,
        ),
        isFalse,
      );
    });
  });
}
