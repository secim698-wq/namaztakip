import 'package:flutter/material.dart';
import '../services/auth_admin_service.dart';
import '../state/kaza_controller.dart';

enum _UserFilter { all, admin, user, suspended }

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
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _announcementFocus = FocusNode();

  List<UserAccountSummary> _users = [];
  AppPermissionsConfig _perms = const AppPermissionsConfig();
  _UserFilter _userFilter = _UserFilter.all;
  bool _loading = true;
  bool _refreshing = false;
  bool _announcementDirty = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    widget.controller.addListener(_onControllerChanged);
    _refresh();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _tabCtrl.dispose();
    _announcementCtrl.dispose();
    _searchCtrl.dispose();
    _announcementFocus.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _refresh(silent: true);
  }

  Future<void> _refresh({bool silent = false}) async {
    if (_refreshing) return;
    _refreshing = true;
    final auth = widget.controller.authAdmin;
    try {
      final users = await auth.listUsers();
      final perms = await auth.loadPermissions();
      if (!mounted) return;
      setState(() {
        _users = users;
        _perms = perms;
        if (!_announcementFocus.hasFocus && !_announcementDirty) {
          _announcementCtrl.text = perms.adminAnnouncement;
        }
        _loading = false;
        _error = null;
      });
    } on AuthAccessException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } finally {
      _refreshing = false;
      if (!silent && mounted) setState(() {});
    }
  }

  String _formatTimestamp(int epochMs) {
    if (epochMs <= 0) return '—';
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final yyyy = dt.year.toString();
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$dd.$mm.$yyyy $hh:$min';
  }

  Future<void> _savePermissions(AppPermissionsConfig next, {bool clearDirty = false}) async {
    try {
      final saved = await widget.controller.authAdmin.updatePermissions(next);
      if (clearDirty) _announcementDirty = false;
      widget.controller.notifyAuthChanged();
      if (!mounted) return;
      setState(() => _perms = saved);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text('Yönetici izin ayarları kaydedildi.'),
        ),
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
      widget.controller.notifyAuthChanged();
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
      widget.controller.notifyAuthChanged();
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
      widget.controller.notifyAuthChanged();
      await _refresh();
    } on AuthAccessException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _clearAllEnvelopeRecords() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Zarf Kayıtlarını Temizle',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'Denetim listesindeki tüm şifreli zarf metaveri kayıtları temizlenecek. Onaylıyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Temizle'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      widget.controller.clearEnvelopeMetadata();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Zarf metaveri kayıtları temizlendi.')),
      );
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

  List<UserAccountSummary> _filteredUsers() {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _users.where((u) {
      switch (_userFilter) {
        case _UserFilter.admin:
          if (u.role != AuthRole.admin) return false;
          break;
        case _UserFilter.user:
          if (u.role != AuthRole.user) return false;
          break;
        case _UserFilter.suspended:
          if (u.isActive) return false;
          break;
        case _UserFilter.all:
          break;
      }
      if (q.isEmpty) return true;
      return u.username.toLowerCase().contains(q) ||
          u.displayName.toLowerCase().contains(q);
    }).toList();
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
            tooltip: 'Listeyi Yenile',
            onPressed: _refreshing ? null : () => _refresh(),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Çıkış Yap',
            onPressed: _logout,
            icon: const Icon(Icons.logout),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabs: [
            const Tab(icon: Icon(Icons.dashboard_outlined), text: 'Genel'),
            Tab(
              icon: const Icon(Icons.people_outline),
              text: 'Kullanıcılar (${_users.length})',
            ),
            const Tab(icon: Icon(Icons.tune_outlined), text: 'İzinler'),
            Tab(
              icon: const Icon(Icons.shield_outlined),
              text: 'Mesajlar (${widget.controller.envelopeMetadata.length})',
            ),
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
    final suspendedUsers = _users.length - activeUsers;
    final adminCount = _users.where((u) => u.role == AuthRole.admin).length;

    return RefreshIndicator(
      onRefresh: () => _refresh(),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.14),
                child: Icon(
                  Icons.admin_panel_settings,
                  color: theme.colorScheme.primary,
                ),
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
                  icon: Icons.people_outline,
                  label: 'Toplam Hesap',
                  value: '${_users.length}',
                  sub: '$adminCount yönetici',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatMiniCard(
                  icon: Icons.check_circle_outline,
                  label: 'Aktif Hesap',
                  value: '$activeUsers',
                  sub: 'Girişe açık',
                  accent: const Color(0xFF15803D),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _StatMiniCard(
                  icon: Icons.block_outlined,
                  label: 'Askıda',
                  value: '$suspendedUsers',
                  sub: 'Erişimi kapalı',
                  accent: suspendedUsers > 0 ? theme.colorScheme.error : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatMiniCard(
                  icon: Icons.lock_outline,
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
                    focusNode: _announcementFocus,
                    onChanged: (_) => _announcementDirty = true,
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
                      clearDirty: true,
                    ),
                    icon: const Icon(Icons.campaign_outlined),
                    label: const Text('Duyuruyu Kaydet'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUsersTab(ThemeData theme, AuthSession session) {
    final filtered = _filteredUsers();

    return RefreshIndicator(
      onRefresh: () => _refresh(),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Hesap ara (@kullanici_adi veya ad)',
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
              isDense: true,
              suffixIcon: _searchCtrl.text.isNotEmpty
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
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  label: Text('Tümü (${_users.length})'),
                  selected: _userFilter == _UserFilter.all,
                  onSelected: (_) => setState(() => _userFilter = _UserFilter.all),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text(
                    'Yönetici (${_users.where((u) => u.role == AuthRole.admin).length})',
                  ),
                  selected: _userFilter == _UserFilter.admin,
                  onSelected: (_) => setState(() => _userFilter = _UserFilter.admin),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text(
                    'Kullanıcı (${_users.where((u) => u.role == AuthRole.user).length})',
                  ),
                  selected: _userFilter == _UserFilter.user,
                  onSelected: (_) => setState(() => _userFilter = _UserFilter.user),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: Text(
                    'Askıda (${_users.where((u) => !u.isActive).length})',
                  ),
                  selected: _userFilter == _UserFilter.suspended,
                  onSelected: (_) =>
                      setState(() => _userFilter = _UserFilter.suspended),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (filtered.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Seçilen filtrede kayıtlı hesap bulunamadı. Yeni eklenen hesapları görmek için aşağı çekip yenileyin.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else
            for (final u in filtered)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: (u.isActive
                            ? theme.colorScheme.primary
                            : theme.colorScheme.error)
                        .withValues(alpha: 0.14),
                    child: Icon(
                      u.role == AuthRole.admin
                          ? Icons.verified_user
                          : Icons.person_outline,
                      color: u.isActive
                          ? theme.colorScheme.primary
                          : theme.colorScheme.error,
                    ),
                  ),
                  title: Text(
                    '${u.displayName}${u.username == session.username ? ' (Siz)' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '@${u.username} · ${u.role.label} · ${u.isActive ? 'Aktif' : 'Askıda'}\n'
                    'Kayıt: ${_formatTimestamp(u.createdAtMs)}'
                    '${u.lastLoginAtMs != null ? ' · Son giriş: ${_formatTimestamp(u.lastLoginAtMs!)}' : ''}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  isThreeLine: true,
                  trailing: u.username == session.username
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
              ),
          const SizedBox(height: 6),
          Text(
            'Not: Hesaplar bu cihazdaki şifrelenmiş güvenli depolamadan anlık okunur. Farklı telefonlardaki hesapların tek merkezden görünmesi için Firebase bağlantısı gerekir.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
            ),
          ),
        ],
      ),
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
    return RefreshIndicator(
      onRefresh: () => _refresh(),
      child: ListView(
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
          if (records.isNotEmpty) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: _clearAllEnvelopeRecords,
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text('Tüm Kayıtları Temizle'),
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (records.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Henüz denetlenecek şifreli zarf kaydı yok.',
                  textAlign: TextAlign.center,
                ),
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
                    'Zaman: ${_formatTimestamp(rec.timestampMs)} · ID: ${rec.msgId}',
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
      ),
    );
  }
}

class _StatMiniCard extends StatelessWidget {
  const _StatMiniCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.sub,
    this.accent,
  });

  final IconData icon;
  final String label;
  final String value;
  final String sub;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final color = accent ?? Theme.of(context).colorScheme.primary;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            Text(
              sub,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
