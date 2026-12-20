import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../features/messaging/contacts_directory_service.dart';
import '../features/messaging/pairing_and_outbox_service.dart';
import '../services/auth_admin_service.dart';
import '../state/kaza_controller.dart';
import 'admin_panel_screen.dart';
import 'auth_screen.dart';

enum _MessagesViewTab { chats, contacts, requests, archived }

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key, required this.controller});

  final KazaController controller;

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final TextEditingController _msgCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();

  String? _safetyFingerprint;
  String? _fingerprintConvId;
  String? _quotedMsgText;

  _MessagesViewTab _viewTab = _MessagesViewTab.chats;
  bool _initializing = true;
  bool _syncing = false;
  bool _shareProgress = false;
  EncryptedMessageType _selectedType = EncryptedMessageType.dua;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    _bootstrap();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _bootstrap() async {
    await widget.controller.ensureMessagingInitialized();
    await _loadFingerprintForActive();
    if (!mounted) return;
    setState(() => _initializing = false);
  }

  Future<void> _loadFingerprintForActive() async {
    final conv = _activeConversation();
    if (conv == null) return;
    if (_fingerprintConvId == conv.convId && _safetyFingerprint != null) return;
    final fp = await widget.controller.safetyFingerprintForConv(conv);
    if (!mounted) return;
    setState(() {
      _fingerprintConvId = conv.convId;
      _safetyFingerprint = fp;
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _msgCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  ContactsDirectoryService get _directory => widget.controller.contactsDirectory;
  SecureMessagingSession get _session => widget.controller.messagingSession;

  ConversationThread? _activeConversation() {
    final id = widget.controller.activeMessagingConvId;
    if (id == null) return null;
    for (final c in [
      ..._directory.activeConversations(includeArchived: false),
      ..._directory.activeConversations(includeArchived: true),
      ..._directory.requestConversations(),
    ]) {
      if (c.convId == id) return c;
    }
    return null;
  }

  void _regenerateInvite() {
    widget.controller.regenerateMessagingInvite();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Yeni tek kullanımlık davet kodu üretildi.')),
    );
  }

  Future<void> _copyInvite() async {
    final code = widget.controller.messagingInviteCode;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Davet kodu panoya kopyalandı.')),
    );
  }

  Future<void> _startChatWithUsername(String raw) async {
    try {
      final conv = _directory.openOrCreateDirectConversation(rawUsername: raw);
      await widget.controller.getOrCreatePeerIdentity(conv);
      widget.controller.activeMessagingConvId = conv.convId;
      _viewTab = _MessagesViewTab.chats;
      _searchCtrl.clear();
      await _loadFingerprintForActive();
      if (mounted) setState(() {});
    } on FormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  Future<void> _syncInboxAndOutbox({bool showSnack = true}) async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      final count = await widget.controller.flushAndVerifyMessaging(
        convId: widget.controller.activeMessagingConvId,
      );
      if (!mounted) return;
      if (showSnack) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(
              count > 0
                  ? '$count şifreli mesaj doğrulandı ve teslim edildi.'
                  : 'Tüm mesajlar güncel; bekleyen gönderim yok.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _toggleOnline() async {
    final nextOnline = !widget.controller.messagingOnline;
    widget.controller.setMessagingOnline(nextOnline);
    if (nextOnline) {
      await _syncInboxAndOutbox(showSnack: true);
    }
  }

  Future<void> _sendMessage() async {
    final c = widget.controller;
    final local = c.localMessagingIdentity;
    final conv = _activeConversation();
    if (local == null || conv == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Önce bir kişi veya aktif sohbet seçin.'),
        ),
      );
      return;
    }

    final perms = c.authAdmin.permissions;
    if (perms.maintenanceMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Uygulama bakım modunda. Mesaj gönderimi geçici kapalı.'),
        ),
      );
      return;
    }
    if (!perms.allowMessaging) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mesajlaşma yönetici tarafından geçici olarak kapatıldı.'),
        ),
      );
      return;
    }
    if (perms.requirePinForMessages && !c.settings.pinLockEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Güvenlik politikası gereği önce Ayarlar’dan PIN kilidi açın.'),
        ),
      );
      return;
    }

    String text = _msgCtrl.text.trim();
    if (_selectedType == EncryptedMessageType.ilerlemeKarti) {
      if (!perms.allowProgressSharing) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('İlerleme kartı paylaşımı yönetici tarafından kapatıldı.'),
          ),
        );
        return;
      }
      if (!_shareProgress) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('İlerleme paylaşımı kapalı. Önce paylaşım iznini açın.'),
          ),
        );
        return;
      }
      final s = c.summary;
      if (s != null) {
        text =
            'Günlük Özet: ${s.completedPrayerCount}/${s.totalPrayerDebt} vakit (%${s.completionPercent.round()}) · Seri: ${s.currentStreakDays} gün';
      }
    }
    if (text.isEmpty) return;

    final composedText =
        _quotedMsgText != null ? '↳ "$_quotedMsgText"\n$text' : text;

    try {
      final peerIdentity = await c.getOrCreatePeerIdentity(conv);
      final env = await _session.enqueueMessage(
        pairId: conv.convId,
        localIdentity: local,
        peerBundle: peerIdentity.publicBundle,
        type: _selectedType,
        text: composedText,
        isOnline: c.messagingOnline,
      );
      _directory.touchConversation(conv.convId, env.ts);

      if (c.messagingOnline) {
        await c.verifyPeerDeliveryForConv(conv);
      }

      final savedIdx = _session.messages.indexWhere((m) => m.msgId == env.msgId);
      final savedMsg = savedIdx >= 0 ? _session.messages[savedIdx] : _session.messages.last;

      c.recordEnvelopeMetadata(
        EnvelopeMetadataRecord(
          msgId: env.msgId,
          pairId: env.pairId,
          senderDeviceId: env.senderDeviceId,
          recipientDeviceId: env.recipientDeviceId,
          sequenceNumber: env.sequenceNumber,
          statusLabel: savedMsg.status.label,
          byteSize: savedMsg.envelopeJson.length,
          timestampMs: env.ts,
        ),
      );
      _msgCtrl.clear();
      _quotedMsgText = null;
      if (mounted) setState(() {});
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mesaj şifrelenirken hata oluştu. Tekrar deneyin.'),
        ),
      );
    }
  }

  void _inspectEnvelope(LocalChatMessage msg) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Şifreli Zarf (E2EE)',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: SingleChildScrollView(
          child: SelectableText(
            msg.envelopeJson,
            style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace'),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
  }

  Color _statusColor(DeliveryStatus status, ThemeData theme) {
    return switch (status) {
      DeliveryStatus.delivered || DeliveryStatus.read => const Color(0xFF15803D),
      DeliveryStatus.sent => theme.colorScheme.primary,
      DeliveryStatus.queued => const Color(0xFFD97706),
      DeliveryStatus.failed => theme.colorScheme.error,
      DeliveryStatus.deleted => theme.colorScheme.onSurface.withValues(alpha: 0.45),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    if (_initializing) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final c = widget.controller;
    final perms = c.authAdmin.permissions;
    final session = c.authAdmin.currentSession;
    final activeConv = _activeConversation();
    final requests = _directory.requestConversations();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Güvenli Mesajlar',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: 'Gelen kutusunu yenile ve kuyruğu gönder',
            onPressed: _syncing ? null : () => _syncInboxAndOutbox(showSnack: true),
            icon: _syncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync),
          ),
          IconButton(
            tooltip: session?.isAdmin == true ? 'Yönetici Paneli' : 'Hesap / Giriş',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => session?.isAdmin == true
                      ? AdminPanelScreen(controller: c)
                      : AuthScreen(controller: c),
                ),
              );
            },
            icon: Icon(
              session?.isAdmin == true
                  ? Icons.admin_panel_settings_outlined
                  : Icons.person_outline,
            ),
          ),
          Semantics(
            label: c.messagingOnline ? 'Çevrimiçi mod' : 'Çevrimdışı mod',
            child: IconButton(
              tooltip: c.messagingOnline ? 'Çevrimiçi' : 'Çevrimdışı',
              onPressed: _toggleOnline,
              icon: Icon(
                c.messagingOnline ? Icons.wifi : Icons.wifi_off,
                color: c.messagingOnline ? primary : theme.colorScheme.error,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Sohbetler'),
                  selected: _viewTab == _MessagesViewTab.chats,
                  onSelected: (_) =>
                      setState(() => _viewTab = _MessagesViewTab.chats),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('Kişi Seç (@ad)'),
                  selected: _viewTab == _MessagesViewTab.contacts,
                  onSelected: (_) =>
                      setState(() => _viewTab = _MessagesViewTab.contacts),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text('İstekler (${requests.length})'),
                  selected: _viewTab == _MessagesViewTab.requests,
                  onSelected: (_) =>
                      setState(() => _viewTab = _MessagesViewTab.requests),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('Arşiv'),
                  selected: _viewTab == _MessagesViewTab.archived,
                  onSelected: (_) =>
                      setState(() => _viewTab = _MessagesViewTab.archived),
                ),
              ],
            ),
          ),
          if (perms.adminAnnouncement.trim().isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Duyuru: ${perms.adminAnnouncement}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: primary,
                ),
              ),
            ),
          Expanded(
            child: switch (_viewTab) {
              _MessagesViewTab.contacts => _buildContactsTab(theme, primary),
              _MessagesViewTab.requests => _buildRequestsTab(theme),
              _MessagesViewTab.archived => _buildArchivedTab(theme),
              _MessagesViewTab.chats =>
                _buildActiveChatTab(theme, primary, activeConv, perms),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildContactsTab(ThemeData theme, Color primary) {
    final query = _searchCtrl.text.trim();
    final filtered = _directory.searchContacts(query);
    final normalizedQuery = UsernameValidator.normalize(query);
    final canCreateNew = UsernameValidator.isValid(normalizedQuery);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: '@kullanici_adi ara veya yeni DM başlat',
                    prefixIcon: const Icon(Icons.alternate_email),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: query.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.clear),
                          )
                        : null,
                  ),
                ),
                if (canCreateNew) ...[
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () => _startChatWithUsername(normalizedQuery),
                    icon: const Icon(Icons.chat_bubble_outline, size: 18),
                    label: Text('@$normalizedQuery ile E2EE sohbet başlat'),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  'Yerel E2EE teslim doğrulaması bu cihazda hemen çalışır. İki ayrı fiziksel telefon arasında internetten mesajlaşmak için Firebase (google-services.json) bağlantısı gereklidir.',
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        for (final contact in filtered)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(
                contact.trustStatus == ContactTrustStatus.verified
                    ? Icons.verified_user
                    : Icons.person_outline,
                color: contact.trustStatus == ContactTrustStatus.verified
                    ? primary
                    : null,
              ),
              title: Text(
                '${contact.displayName} (@${contact.username})',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              subtitle: Text(
                '${contact.trustStatus.label}'
                '${contact.isMuted ? ' · Sessizde' : ''}'
                '${contact.fingerprintHex.isNotEmpty ? '\nParmak izi: ${contact.fingerprintHex}' : ''}',
                style: const TextStyle(fontSize: 11.5),
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'chat') _startChatWithUsername(contact.username);
                  if (v == 'mute') {
                    _directory.toggleMute(contact.username);
                    setState(() {});
                  }
                  if (v == 'block') {
                    _directory.blockContact(contact.username);
                    setState(() {});
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'chat', child: Text('Mesaj gönder')),
                  PopupMenuItem(
                    value: 'mute',
                    child: Text(contact.isMuted ? 'Sesi aç' : 'Sessize al'),
                  ),
                  const PopupMenuItem(value: 'block', child: Text('Engelle')),
                ],
              ),
              onTap: () => _startChatWithUsername(contact.username),
            ),
          ),
      ],
    );
  }

  Widget _buildRequestsTab(ThemeData theme) {
    final requests = _directory.requestConversations();
    if (requests.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Bekleyen mesaj isteği yok.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: requests.length,
      itemBuilder: (context, idx) {
        final req = requests[idx];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${req.title} (@${req.peerUsername})',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: () {
                        _directory.acceptRequest(req.peerUsername);
                        widget.controller.activeMessagingConvId = req.convId;
                        _loadFingerprintForActive();
                        setState(() => _viewTab = _MessagesViewTab.chats);
                      },
                      child: const Text('Kabul Et'),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        _directory.rejectRequest(req.peerUsername);
                        setState(() {});
                      },
                      child: const Text('Reddet'),
                    ),
                    TextButton(
                      onPressed: () {
                        _directory.blockContact(req.peerUsername);
                        setState(() {});
                      },
                      child: Text(
                        'Engelle',
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildArchivedTab(ThemeData theme) {
    final archived = _directory.activeConversations(includeArchived: true);
    if (archived.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Arşivlenmiş sohbet yok.'),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: archived.length,
      itemBuilder: (context, idx) {
        final conv = archived[idx];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            title: Text('${conv.title} (@${conv.peerUsername})'),
            trailing: TextButton(
              onPressed: () {
                _directory.toggleArchive(conv.convId);
                setState(() {});
              },
              child: const Text('Geri Al'),
            ),
          ),
        );
      },
    );
  }

  Widget _buildActiveChatTab(
    ThemeData theme,
    Color primary,
    ConversationThread? activeConv,
    AppPermissionsConfig perms,
  ) {
    final convs = _directory.activeConversations();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final activeMessages = activeConv == null
        ? const <LocalChatMessage>[]
        : _session.messages
            .where(
              (m) =>
                  m.pairId == activeConv.convId &&
                  !ContactsDirectoryService.isMessageExpired(
                    sentAtMs: m.timestampMs,
                    ttl: activeConv.disappearingTtl,
                    nowMs: nowMs,
                  ),
            )
            .toList();

    return Column(
      children: [
        if (convs.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Row(
              children: [
                for (final c in convs)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: InputChip(
                      selected: c.convId == widget.controller.activeMessagingConvId,
                      avatar: Icon(
                        c.isPinned ? Icons.push_pin : Icons.lock_outline,
                        size: 16,
                      ),
                      label: Text('@${c.peerUsername}'),
                      onPressed: () {
                        widget.controller.activeMessagingConvId = c.convId;
                        _loadFingerprintForActive();
                        setState(() {});
                      },
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD97706).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Yerel mod: Mesajlar şifrelenip bu cihazda uçtan uca teslim doğrulanır. Başka bir telefona internet üzerinden iletim için Firebase google-services.json bağlantısı gerekir.',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 6),
                    title: const Text(
                      'Mesajlaşma nasıl ayarlanır? (3 adım)',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '1. "Kişi Seç (@ad)" sekmesinden kişi seçin veya yeni @kullanici_adi yazıp başlatın.\n'
                          '2. Davet kodu ve 16 haneli Güvenlik Parmak İzini karşı cihazla doğrulayın.\n'
                          '3. İki farklı fiziksel telefonda canlı mesajlaşma için Firebase google-services.json bağlantısını tamamlayın.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.78),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Icon(Icons.verified_user_outlined, size: 17, color: primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Parmak İzi: ${_safetyFingerprint ?? '—'}',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(
                        onPressed: _regenerateInvite,
                        child: const Text('Kod Yenile'),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Davet Kodu: ${widget.controller.messagingInviteCode ?? '—'}',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                      IconButton(
                        onPressed: _copyInvite,
                        tooltip: 'Kopyala',
                        icon: const Icon(Icons.copy_outlined, size: 18),
                      ),
                      if (activeConv != null) ...[
                        PopupMenuButton<DisappearingTtlOption>(
                          tooltip: 'Kaybolan mesaj süresi',
                          icon: const Icon(Icons.timer_outlined, size: 18),
                          onSelected: (ttl) {
                            _directory.setDisappearingTtl(activeConv.convId, ttl);
                            setState(() {});
                          },
                          itemBuilder: (_) => [
                            for (final opt in DisappearingTtlOption.values)
                              PopupMenuItem(
                                value: opt,
                                child: Text('Kaybolma: ${opt.label}'),
                              ),
                          ],
                        ),
                        IconButton(
                          tooltip: activeConv.isPinned ? 'Sabitlemeyi kaldır' : 'Sabitle',
                          icon: Icon(
                            activeConv.isPinned
                                ? Icons.push_pin
                                : Icons.push_pin_outlined,
                            size: 18,
                          ),
                          onPressed: () {
                            _directory.togglePin(activeConv.convId);
                            setState(() {});
                          },
                        ),
                        IconButton(
                          tooltip: 'Arşivle',
                          icon: const Icon(Icons.archive_outlined, size: 18),
                          onPressed: () {
                            _directory.toggleArchive(activeConv.convId);
                            setState(() {});
                          },
                        ),
                      ],
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Kaza ilerleme paylaşımına izin ver',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Varsayılan kapalıdır; yalnızca siz açtığınızda paylaşılır.',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: _shareProgress,
                    onChanged: (v) => setState(() => _shareProgress = v),
                  ),
                  if (_session.outbox.isNotEmpty)
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.tonalIcon(
                        onPressed: _syncing ? null : () => _syncInboxAndOutbox(showSnack: true),
                        icon: const Icon(Icons.sync, size: 16),
                        label: Text('Kuyruğu Gönder (${_session.outbox.length})'),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: activeMessages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      perms.maintenanceMode || !perms.allowMessaging
                          ? 'Mesaj gönderimi şu an yönetici ayarlarıyla duraklatıldı.'
                          : 'Bu sohbette henüz şifreli mesaj yok. Aşağıdan dua, teşvik veya not gönderebilirsiniz.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  itemCount: activeMessages.length,
                  itemBuilder: (context, idx) {
                    final msg = activeMessages[idx];
                    final reactions = _directory.reactionsFor(msg.msgId);
                    final sColor = _statusColor(msg.status, theme);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    msg.text,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Yanıtla',
                                  icon: const Icon(Icons.reply, size: 17),
                                  onPressed: () =>
                                      setState(() => _quotedMsgText = msg.text),
                                ),
                                IconButton(
                                  tooltip: 'Şifreli zarfı incele',
                                  icon: const Icon(Icons.data_object, size: 17),
                                  onPressed: () => _inspectEnvelope(msg),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Icon(
                                  msg.status == DeliveryStatus.delivered ||
                                          msg.status == DeliveryStatus.read
                                      ? Icons.done_all
                                      : (msg.status == DeliveryStatus.queued
                                          ? Icons.schedule
                                          : Icons.check),
                                  size: 14,
                                  color: sColor,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    '${msg.type.label} · ${msg.status.label} · Sıra #${msg.sequenceNumber}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: sColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              children: [
                                for (final emoji in const ['🤲', '✅', '❤️', '🌿'])
                                  ActionChip(
                                    label: Text(emoji),
                                    visualDensity: VisualDensity.compact,
                                    backgroundColor: reactions.contains(emoji)
                                        ? primary.withValues(alpha: 0.16)
                                        : null,
                                    onPressed: () {
                                      _directory.toggleReaction(
                                        msgId: msg.msgId,
                                        emoji: emoji,
                                      );
                                      setState(() {});
                                    },
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_quotedMsgText != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Alıntı: $_quotedMsgText',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: () => setState(() => _quotedMsgText = null),
                        ),
                      ],
                    ),
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final t in const [
                        EncryptedMessageType.text,
                        EncryptedMessageType.dua,
                        EncryptedMessageType.tesvik,
                        EncryptedMessageType.kandil,
                        EncryptedMessageType.bayram,
                        EncryptedMessageType.gameInvite,
                        EncryptedMessageType.ilerlemeKarti,
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(t.label),
                            selected: _selectedType == t,
                            onSelected: (_) => setState(() => _selectedType = t),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _msgCtrl,
                        enabled: _selectedType != EncryptedMessageType.ilerlemeKarti,
                        decoration: InputDecoration(
                          hintText: _selectedType == EncryptedMessageType.ilerlemeKarti
                              ? 'İlerleme kartı otomatik hazırlanır'
                              : 'Şifreli mesaj yaz…',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _sendMessage(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _sendMessage,
                      icon: const Icon(Icons.lock_outline, size: 18),
                      label: const Text('Gönder'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
