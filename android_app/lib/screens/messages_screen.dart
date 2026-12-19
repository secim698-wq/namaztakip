import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/crypto/e2ee_crypto_service.dart';
import '../features/messaging/messaging_transport.dart';
import '../features/messaging/pairing_and_outbox_service.dart';
import '../services/auth_admin_service.dart';
import '../state/kaza_controller.dart';
import 'admin_panel_screen.dart';
import 'auth_screen.dart';

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key, required this.controller});

  final KazaController controller;

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final E2eeCryptoService _crypto = E2eeCryptoService();
  final LocalMemoryMessagingTransport _transport = LocalMemoryMessagingTransport();
  late final SecureMessagingSession _session;
  final TextEditingController _msgCtrl = TextEditingController();

  DeviceIdentity? _localIdentity;
  DevicePublicBundle? _peerBundle;
  String? _pairId;
  String? _inviteCode;
  String? _safetyFingerprint;
  bool _initializing = true;
  bool _isOnline = true;
  bool _shareProgress = false;
  EncryptedMessageType _selectedType = EncryptedMessageType.dua;

  @override
  void initState() {
    super.initState();
    _session = SecureMessagingSession(
      crypto: _crypto,
      transport: _transport,
    );
    _bootstrapPair();
  }

  Future<void> _bootstrapPair() async {
    final local = await _crypto.generateDeviceIdentity(
      deviceId: 'device-a-local',
      deviceName: 'Bu Cihaz',
    );
    final peer = await _crypto.generateDeviceIdentity(
      deviceId: 'device-b-preview',
      deviceName: 'Eşleştirilecek Cihaz',
    );
    final fp = await _crypto.computeSafetyFingerprint(
      local: local.publicBundle,
      remote: peer.publicBundle,
    );
    if (!mounted) return;
    setState(() {
      _localIdentity = local;
      _peerBundle = peer.publicBundle;
      _pairId = 'pair-local-v1';
      _inviteCode = _session.createInvitationCode();
      _safetyFingerprint = fp;
      _initializing = false;
    });
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  void _regenerateInvite() {
    setState(() {
      _inviteCode = _session.createInvitationCode();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Yeni tek kullanımlık davet kodu üretildi.')),
    );
  }

  Future<void> _copyInvite() async {
    final code = _inviteCode;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Davet kodu panoya kopyalandı.')),
    );
  }

  Future<void> _sendMessage() async {
    final local = _localIdentity;
    final peer = _peerBundle;
    final pairId = _pairId;
    if (local == null || peer == null || pairId == null) return;

    final perms = widget.controller.authAdmin.permissions;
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
    if (perms.requirePinForMessages && !widget.controller.settings.pinLockEnabled) {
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
      final s = widget.controller.summary;
      if (s != null) {
        text =
            'Günlük Özet: ${s.completedPrayerCount}/${s.totalPrayerDebt} vakit (%${s.completionPercent.round()}) · Seri: ${s.currentStreakDays} gün';
      }
    }
    if (text.isEmpty) return;

    final env = await _session.enqueueMessage(
      pairId: pairId,
      localIdentity: local,
      peerBundle: peer,
      type: _selectedType,
      text: text,
      isOnline: _isOnline,
    );
    final savedMsg = _session.messages.last;
    widget.controller.recordEnvelopeMetadata(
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
    if (mounted) setState(() {});
  }

  Future<void> _flushQueue() async {
    final sent = await _session.flushOutbox();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          sent > 0
              ? '$sent şifreli mesaj kuyruktan teslim edildi.'
              : 'Gönderilmeyi bekleyen mesaj yok.',
        ),
      ),
    );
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    if (_initializing) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final perms = widget.controller.authAdmin.permissions;
    final session = widget.controller.authAdmin.currentSession;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Güvenli Mesajlar',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: session?.isAdmin == true ? 'Yönetici Paneli' : 'Hesap / Giriş',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => session?.isAdmin == true
                      ? AdminPanelScreen(controller: widget.controller)
                      : AuthScreen(controller: widget.controller),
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
            label: _isOnline ? 'Çevrimiçi mod' : 'Çevrimdışı mod',
            child: IconButton(
              tooltip: _isOnline ? 'Çevrimiçi' : 'Çevrimdışı',
              onPressed: () => setState(() => _isOnline = !_isOnline),
              icon: Icon(
                _isOnline ? Icons.wifi : Icons.wifi_off,
                color: _isOnline ? primary : theme.colorScheme.error,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (perms.adminAnnouncement.trim().isNotEmpty) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 10),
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
                    ],
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(bottom: 8),
                      title: const Text(
                        'Mesajlaşma nasıl ayarlanır? (3 adım)',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                      ),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '1. Aşağıdaki tek kullanımlık davet kodunu kopyalayıp karşı cihaza iletin.\n'
                            '2. İki cihazdaki 16 haneli Güvenlik Parmak İzinin birebir aynı olduğunu doğrulayın.\n'
                            '3. Farklı iki telefonda internet üzerinden eşleşme için Firebase google-services.json bağlantısını tamamlayın (şu an yerel test modunda şifrelenir).',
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
                        Icon(Icons.verified_user_outlined, size: 18, color: primary),
                        const SizedBox(width: 6),
                        const Expanded(
                          child: Text(
                            'X25519 · Ed25519 · AES-256-GCM',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                        TextButton(
                          onPressed: _regenerateInvite,
                          child: const Text('Yenile'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Davet Kodu: ${_inviteCode ?? '—'}',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          onPressed: _copyInvite,
                          tooltip: 'Kopyala',
                          icon: const Icon(Icons.copy_outlined, size: 18),
                        ),
                      ],
                    ),
                    Text(
                      'Güvenlik Parmak İzi: ${_safetyFingerprint ?? '—'}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      perms.maintenanceMode || !perms.allowMessaging
                          ? 'Mesaj gönderimi şu an yönetici ayarlarıyla duraklatıldı.'
                          : 'Uzak sunucu bağlantısı henüz yapılandırılmadı (google-services.json bekleniyor). Mesajlar bu cihazda gerçek E2EE zarfıyla şifrelenip doğrulanır.',
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text(
                        'Kaza ilerleme paylaşımına izin ver',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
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
                        child: TextButton.icon(
                          onPressed: _flushQueue,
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
            child: _session.messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Henüz şifreli mesaj yok. Aşağıdan dua, teşvik veya not gönderebilirsiniz.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    itemCount: _session.messages.length,
                    itemBuilder: (context, idx) {
                      final msg = _session.messages[idx];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(
                            msg.text,
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${msg.type.label} · ${msg.status.label} · Sıra #${msg.sequenceNumber}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: IconButton(
                            tooltip: 'Şifreli zarfı incele',
                            icon: const Icon(Icons.data_object, size: 18),
                            onPressed: () => _inspectEnvelope(msg),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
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
      ),
    );
  }
}
