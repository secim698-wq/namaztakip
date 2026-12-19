import 'package:flutter/material.dart';
import '../services/auth_admin_service.dart';
import '../state/kaza_controller.dart';

class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({
    super.key,
    required this.controller,
  });

  final KazaController controller;

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final TextEditingController _announcementCtrl = TextEditingController();

  List<UserAccountSummary> _users = [];
  AppPermissionsConfig _perms = const AppPermissionsConfig();
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _refresh();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _announcementCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final auth = widget.controller.authAdmin;
    try {
      final users = await auth.listUsers();
      final perms = await auth.loadPermissions();
      if (!mounted) return;
      setState(() {
        _users = users;
        _perms = perms;
        _announcementCtrl.text = perms.adminAnnouncement;
        _loading = false;
        _error = null;
      });
    } on AuthAccessException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  Future<void> _savePermissions(AppPermissionsConfig next) async {
    try {
      final saved = await widget.controller.authAdmin.updatePermissions(next);
      widget.controller.notifyAuthChanged();
      if (!mounted) return;
      setState(() => _perms = saved);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Yönetici izin ayarları kaydedildi.')),
      );
    } on AuthAccessException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _toggleUserActive(UserAccountSummary user) async {
    try {
      await widget.controller.authAdmin.setUserActive(
        username: user.username,
        isActive: !user.isActive,
      );
      await _refresh();
    } on AuthAccessException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _toggleUserRole(UserAccountSummary user) async {
    try {
      final nextRole =
          user.role == AuthRole.admin ? AuthRole.user : AuthRole.admin;
      await widget.controller.authAdmin.setUserRole(
        username: user.username,
        role: nextRole,
      );
      await _refresh();
    } on AuthAccessException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _deleteUser(UserAccountSummary user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Hesabı Sil',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: Text(
          '"${user.username}" hesabını silmek istediğinize emin misiniz? Bu işlem geri alınamaz.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.controller.authAdmin.deleteUser(user.username);
      await _refresh();
    } on AuthAccessException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _logout() {
    widget.controller.authAdmin.logout();
    widget.controller.notifyAuthChanged();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = widget.controller.authAdmin.currentSession;

    if (session == null || !session.isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Yönetici Paneli')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _error ?? 'Bu ekrana erişmek için yönetici hesabıyla giriş yapın.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Yönetici Paneli',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: 'Çıkış Yap',
            onPressed: _logout,
            icon: const Icon(Icons.logout),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabs: const [
            Tab(icon: Icon(Icons.dashboard_outlined), text: 'Genel'),
            Tab(icon: Icon(Icons.people_outline), text: 'Kullanıcılar'),
            Tab(icon: Icon(Icons.tune_outlined), text: 'İzinler'),
            Tab(icon: Icon(Icons.shield_outlined), text: 'Mesajlar'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabCtrl,
              children: [
                _buildOverviewTab(theme, session),
                _buildUsersTab(theme, session),
                _buildPermissionsTab(),
                _buildMessagesModerationTab(theme),
              ],
            ),
    );
  }

  Widget _buildOverviewTab(ThemeData theme, AuthSession session) {
    final records = widget.controller.envelopeMetadata;
    final activeUsers = _users.where((u) => u.isActive).length;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: ListTile(
            leading: Icon(
              Icons.admin_panel_settings,
              color: theme.colorScheme.primary,
            ),
            title: Text(
              session.displayName,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text('@${session.username} · Yönetici Oturumu'),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _StatMiniCard(
                label: 'Toplam Hesap',
                value: '${_users.length}',
                sub: '$activeUsers aktif',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _StatMiniCard(
                label: 'Şifreli Zarf',
                value: '${records.length}',
                sub: 'Yalnızca metaveri',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Uygulama İçi Duyuru',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _announcementCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: 'Mesajlar ekranında gösterilecek kısa duyuru...',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bakım modu'),
                  subtitle: const Text('Mesaj gönderimini geçici olarak durdurur'),
                  value: _perms.maintenanceMode,
                  onChanged: (v) =>
                      _savePermissions(_perms.copyWith(maintenanceMode: v)),
                ),
                FilledButton.icon(
                  onPressed: () => _savePermissions(
                    _perms.copyWith(
                      adminAnnouncement: _announcementCtrl.text.trim(),
                    ),
                  ),
                  icon: const Icon(Icons.campaign_outlined),
                  label: const Text('Duyuruyu Kaydet'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildUsersTab(ThemeData theme, AuthSession session) {
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _users.length,
      itemBuilder: (context, index) {
        final u = _users[index];
        final isSelf = u.username == session.username;
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: Icon(
              u.role == AuthRole.admin
                  ? Icons.verified_user
                  : Icons.person_outline,
              color: u.isActive
                  ? theme.colorScheme.primary
                  : theme.colorScheme.error,
            ),
            title: Text(
              '${u.displayName}${isSelf ? ' (Siz)' : ''}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '@${u.username} · ${u.role.label} · ${u.isActive ? 'Aktif' : 'Askıda'}',
            ),
            trailing: isSelf
                ? null
                : PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'toggle_active') _toggleUserActive(u);
                      if (value == 'toggle_role') _toggleUserRole(u);
                      if (value == 'delete') _deleteUser(u);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'toggle_active',
                        child: Text(u.isActive ? 'Askıya al' : 'Aktifleştir'),
                      ),
                      PopupMenuItem(
                        value: 'toggle_role',
                        child: Text(
                          u.role == AuthRole.admin
                              ? 'Standart kullanıcı yap'
                              : 'Yönetici yap',
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('Hesabı sil'),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _buildPermissionsTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Text(
                    'Yönetici İzinleri ve Güvenlik Politikaları',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                ),
                SwitchListTile(
                  title: const Text('Yeni kullanıcı kaydına izin ver'),
                  subtitle: const Text('Kapatılırsa Kayıt Ol sekmesi gizlenir'),
                  value: _perms.allowRegistration,
                  onChanged: (v) =>
                      _savePermissions(_perms.copyWith(allowRegistration: v)),
                ),
                SwitchListTile(
                  title: const Text('Mesajlaşmayı etkinleştir'),
                  subtitle: const Text('Tüm eşleşmelerde yeni gönderimi yönetir'),
                  value: _perms.allowMessaging,
                  onChanged: (v) =>
                      _savePermissions(_perms.copyWith(allowMessaging: v)),
                ),
                SwitchListTile(
                  title: const Text('İlerleme kartı paylaşımına izin ver'),
                  subtitle: const Text('Varsayılan kapalıdır; kullanıcı ayrıca onaylar'),
                  value: _perms.allowProgressSharing,
                  onChanged: (v) =>
                      _savePermissions(_perms.copyWith(allowProgressSharing: v)),
                ),
                SwitchListTile(
                  title: const Text('Mesajlar için PIN kilidi öner/zorla'),
                  subtitle: const Text('PIN kapalıysa kullanıcıyı uyarır'),
                  value: _perms.requirePinForMessages,
                  onChanged: (v) => _savePermissions(
                    _perms.copyWith(requirePinForMessages: v),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMessagesModerationTab(ThemeData theme) {
    final records = widget.controller.envelopeMetadata;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Uçtan uca şifreleme koruması: Yönetici panelinde yalnızca şifreli zarf metaverileri (kimlik, cihaz çifti, sıra, boyut, durum) görünür. Özel mesaj içerikleri ve anahtarlar okunamaz.',
                    style: TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (records.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Henüz denetlenecek şifreli zarf kaydı yok.',
              textAlign: TextAlign.center,
            ),
          )
        else
          for (final rec in records)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(
                  'Sıra #${rec.sequenceNumber} · ${rec.statusLabel}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
                subtitle: Text(
                  '${rec.senderDeviceId} → ${rec.recipientDeviceId}\n'
                  'Çift: ${rec.pairId} · Boyut: ${rec.byteSize} bayt\n'
                  'ID: ${rec.msgId}',
                  style: const TextStyle(fontSize: 11.5),
                ),
                isThreeLine: true,
                trailing: IconButton(
                  tooltip: 'Zarf kaydını kaldır',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () {
                    widget.controller.removeEnvelopeMetadata(rec.msgId);
                    setState(() {});
                  },
                ),
              ),
            ),
      ],
    );
  }
}

class _StatMiniCard extends StatelessWidget {
  const _StatMiniCard({
    required this.label,
    required this.value,
    required this.sub,
  });

  final String label;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
            ),
            Text(sub, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
