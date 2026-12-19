enum ContactTrustStatus {
  verified('verified', 'Doğrulanmış'),
  pending('pending', 'Doğrulama bekliyor'),
  request('request', 'İstek'),
  blocked('blocked', 'Engelli');

  const ContactTrustStatus(this.id, this.label);
  final String id;
  final String label;

  static ContactTrustStatus fromId(String id) {
    return ContactTrustStatus.values.firstWhere(
      (s) => s.id == id,
      orElse: () => ContactTrustStatus.pending,
    );
  }
}

enum DisappearingTtlOption {
  off(0, 'Kapalı'),
  oneHour(3600, '1 sa'),
  oneDay(86400, '24 sa'),
  sevenDays(604800, '7 gün');

  const DisappearingTtlOption(this.seconds, this.label);
  final int seconds;
  final String label;
}

class UsernameValidator {
  const UsernameValidator._();

  static final RegExp _pattern = RegExp(r'^[a-z0-9._-]{3,32}$');

  static String normalize(String raw) {
    return raw.trim().toLowerCase().replaceFirst(RegExp(r'^@+'), '');
  }

  static bool isValid(String raw) => _pattern.hasMatch(normalize(raw));

  static String formatHandle(String raw) => '@${normalize(raw)}';

  static bool canChangeUsername({
    required int? lastChangedAtMs,
    required int nowMs,
    int cooldownDays = 14,
  }) {
    if (lastChangedAtMs == null || lastChangedAtMs <= 0) return true;
    final cooldownMs = cooldownDays * 24 * 60 * 60 * 1000;
    return (nowMs - lastChangedAtMs) >= cooldownMs;
  }
}

class ContactEntry {
  const ContactEntry({
    required this.contactId,
    required this.username,
    required this.displayName,
    required this.deviceId,
    required this.fingerprintHex,
    required this.trustStatus,
    this.isMuted = false,
    this.lastSeenAtMs,
  });

  final String contactId;
  final String username;
  final String displayName;
  final String deviceId;
  final String fingerprintHex;
  final ContactTrustStatus trustStatus;
  final bool isMuted;
  final int? lastSeenAtMs;

  bool get isBlocked => trustStatus == ContactTrustStatus.blocked;
  bool get isRequest => trustStatus == ContactTrustStatus.request;

  ContactEntry copyWith({
    String? displayName,
    String? fingerprintHex,
    ContactTrustStatus? trustStatus,
    bool? isMuted,
    int? lastSeenAtMs,
  }) {
    return ContactEntry(
      contactId: contactId,
      username: username,
      displayName: displayName ?? this.displayName,
      deviceId: deviceId,
      fingerprintHex: fingerprintHex ?? this.fingerprintHex,
      trustStatus: trustStatus ?? this.trustStatus,
      isMuted: isMuted ?? this.isMuted,
      lastSeenAtMs: lastSeenAtMs ?? this.lastSeenAtMs,
    );
  }
}

class ConversationThread {
  const ConversationThread({
    required this.convId,
    required this.peerUsername,
    required this.title,
    this.isGroup = false,
    this.isRequest = false,
    this.isPinned = false,
    this.isArchived = false,
    this.unreadCount = 0,
    this.disappearingTtl = DisappearingTtlOption.off,
    required this.lastMessageAtMs,
  });

  final String convId;
  final String peerUsername;
  final String title;
  final bool isGroup;
  final bool isRequest;
  final bool isPinned;
  final bool isArchived;
  final int unreadCount;
  final DisappearingTtlOption disappearingTtl;
  final int lastMessageAtMs;

  ConversationThread copyWith({
    bool? isRequest,
    bool? isPinned,
    bool? isArchived,
    int? unreadCount,
    DisappearingTtlOption? disappearingTtl,
    int? lastMessageAtMs,
  }) {
    return ConversationThread(
      convId: convId,
      peerUsername: peerUsername,
      title: title,
      isGroup: isGroup,
      isRequest: isRequest ?? this.isRequest,
      isPinned: isPinned ?? this.isPinned,
      isArchived: isArchived ?? this.isArchived,
      unreadCount: unreadCount ?? this.unreadCount,
      disappearingTtl: disappearingTtl ?? this.disappearingTtl,
      lastMessageAtMs: lastMessageAtMs ?? this.lastMessageAtMs,
    );
  }
}

/// Manages username/contact discovery, message requests (accept/reject/block),
/// conversation pinning/archiving, disappearing message TTL checks, and reactions.
class ContactsDirectoryService {
  ContactsDirectoryService();

  final Map<String, ContactEntry> _contactsByUsername = {};
  final Map<String, ConversationThread> _conversations = {};
  final Map<String, Set<String>> _reactionsByMsgId = {};

  List<ContactEntry> get allContacts =>
      _contactsByUsername.values.toList()
        ..sort((a, b) => a.username.compareTo(b.username));

  List<ContactEntry> searchContacts(String rawQuery) {
    final query = UsernameValidator.normalize(rawQuery);
    final items = allContacts.where((c) => !c.isBlocked);
    if (query.isEmpty) return items.toList();
    return items
        .where(
          (c) =>
              c.username.contains(query) ||
              c.displayName.toLowerCase().contains(query),
        )
        .toList();
  }

  List<ContactEntry> get messageRequests =>
      allContacts.where((c) => c.isRequest).toList();

  List<ContactEntry> get blockedContacts =>
      allContacts.where((c) => c.isBlocked).toList();

  List<ConversationThread> activeConversations({bool includeArchived = false}) {
    final list = _conversations.values
        .where(
          (c) =>
              !c.isRequest &&
              (includeArchived ? c.isArchived : !c.isArchived),
        )
        .toList()
      ..sort((a, b) {
        if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
        return b.lastMessageAtMs.compareTo(a.lastMessageAtMs);
      });
    return list;
  }

  List<ConversationThread> requestConversations() {
    return _conversations.values.where((c) => c.isRequest).toList()
      ..sort((a, b) => b.lastMessageAtMs.compareTo(a.lastMessageAtMs));
  }

  ContactEntry addOrUpdateContact({
    required String rawUsername,
    required String displayName,
    String deviceId = '',
    String fingerprintHex = '',
    ContactTrustStatus trustStatus = ContactTrustStatus.pending,
  }) {
    final normalized = UsernameValidator.normalize(rawUsername);
    if (!UsernameValidator.isValid(normalized)) {
      throw const FormatException(
        'Kullanıcı adı 3-32 karakter (a-z, 0-9, ., _, -) olmalıdır.',
      );
    }
    final cleanDisplay =
        displayName.trim().isEmpty ? normalized : displayName.trim();
    final entry = ContactEntry(
      contactId: 'contact-$normalized',
      username: normalized,
      displayName: cleanDisplay,
      deviceId: deviceId.isEmpty ? 'device-$normalized' : deviceId,
      fingerprintHex: fingerprintHex,
      trustStatus: trustStatus,
      lastSeenAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _contactsByUsername[normalized] = entry;
    return entry;
  }

  ConversationThread openOrCreateDirectConversation({
    required String rawUsername,
    String? displayName,
    bool asRequest = false,
  }) {
    final normalized = UsernameValidator.normalize(rawUsername);
    if (!UsernameValidator.isValid(normalized)) {
      throw const FormatException(
        'Geçerli bir @kullanici_adi girin (3-32 karakter).',
      );
    }
    final contact = _contactsByUsername[normalized] ??
        addOrUpdateContact(
          rawUsername: normalized,
          displayName: displayName ?? normalized,
          trustStatus: asRequest
              ? ContactTrustStatus.request
              : ContactTrustStatus.pending,
        );
    final convId = 'dm-$normalized';
    final existing = _conversations[convId];
    if (existing != null) return existing;

    final created = ConversationThread(
      convId: convId,
      peerUsername: normalized,
      title: contact.displayName,
      isRequest: asRequest || contact.isRequest,
      lastMessageAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _conversations[convId] = created;
    return created;
  }

  void acceptRequest(String rawUsername) {
    final normalized = UsernameValidator.normalize(rawUsername);
    final contact = _contactsByUsername[normalized];
    if (contact != null) {
      _contactsByUsername[normalized] =
          contact.copyWith(trustStatus: ContactTrustStatus.verified);
    }
    final conv = _conversations['dm-$normalized'];
    if (conv != null) {
      _conversations['dm-$normalized'] = conv.copyWith(isRequest: false);
    }
  }

  void rejectRequest(String rawUsername) {
    final normalized = UsernameValidator.normalize(rawUsername);
    _conversations.remove('dm-$normalized');
    _contactsByUsername.remove(normalized);
  }

  void blockContact(String rawUsername) {
    final normalized = UsernameValidator.normalize(rawUsername);
    final contact = _contactsByUsername[normalized];
    if (contact != null) {
      _contactsByUsername[normalized] =
          contact.copyWith(trustStatus: ContactTrustStatus.blocked);
    }
    _conversations.remove('dm-$normalized');
  }

  void toggleMute(String rawUsername) {
    final normalized = UsernameValidator.normalize(rawUsername);
    final contact = _contactsByUsername[normalized];
    if (contact != null) {
      _contactsByUsername[normalized] =
          contact.copyWith(isMuted: !contact.isMuted);
    }
  }

  void togglePin(String convId) {
    final conv = _conversations[convId];
    if (conv != null) {
      _conversations[convId] = conv.copyWith(isPinned: !conv.isPinned);
    }
  }

  void toggleArchive(String convId) {
    final conv = _conversations[convId];
    if (conv != null) {
      _conversations[convId] = conv.copyWith(isArchived: !conv.isArchived);
    }
  }

  void setDisappearingTtl(String convId, DisappearingTtlOption ttl) {
    final conv = _conversations[convId];
    if (conv != null) {
      _conversations[convId] = conv.copyWith(disappearingTtl: ttl);
    }
  }

  void touchConversation(String convId, int timestampMs) {
    final conv = _conversations[convId];
    if (conv != null) {
      _conversations[convId] = conv.copyWith(lastMessageAtMs: timestampMs);
    }
  }

  Set<String> toggleReaction({
    required String msgId,
    required String emoji,
  }) {
    final set = _reactionsByMsgId.putIfAbsent(msgId, () => <String>{});
    if (!set.add(emoji)) {
      set.remove(emoji);
    }
    return Set<String>.unmodifiable(set);
  }

  Set<String> reactionsFor(String msgId) =>
      Set<String>.unmodifiable(_reactionsByMsgId[msgId] ?? const <String>{});

  static bool isMessageExpired({
    required int sentAtMs,
    required DisappearingTtlOption ttl,
    required int nowMs,
  }) {
    if (ttl.seconds <= 0) return false;
    return (nowMs - sentAtMs) >= ttl.seconds * 1000;
  }
}
