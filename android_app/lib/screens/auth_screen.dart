import 'package:flutter/material.dart';
import '../services/auth_admin_service.dart';
import '../state/kaza_controller.dart';
import 'admin_panel_screen.dart';

enum _AuthMode { login, register, claimAdmin }

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.controller,
  });

  final KazaController controller;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final TextEditingController _usernameCtrl = TextEditingController();
  final TextEditingController _displayNameCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _confirmPasswordCtrl = TextEditingController();

  _AuthMode _mode = _AuthMode.login;
  bool _adminClaimed = true;
  bool _loading = true;
  bool _submitting = false;
  bool _obscurePassword = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    final claimed = await widget.controller.authAdmin.isAdminClaimed();
    await widget.controller.authAdmin.loadPermissions();
    if (!mounted) return;
    setState(() {
      _adminClaimed = claimed;
      _mode = claimed ? _AuthMode.login : _AuthMode.claimAdmin;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _displayNameCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final username = _usernameCtrl.text.trim();
    final displayName = _displayNameCtrl.text.trim();
    final password = _passwordCtrl.text;
    final confirm = _confirmPasswordCtrl.text;

    if (_mode != _AuthMode.login && password != confirm) {
      setState(() => _error = 'Şifre tekrarı eşleşmiyor.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final auth = widget.controller.authAdmin;
      final AuthSession session;
      switch (_mode) {
        case _AuthMode.claimAdmin:
          session = await auth.claimInitialAdmin(
            username: username,
            displayName: displayName,
            password: password,
          );
          break;
        case _AuthMode.register:
          session = await auth.registerUser(
            username: username,
            displayName: displayName,
            password: password,
          );
          break;
        case _AuthMode.login:
          session = await auth.login(
            username: username,
            password: password,
          );
          break;
      }

      widget.controller.notifyAuthChanged();
      if (!mounted) return;

      if (session.isAdmin) {
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => AdminPanelScreen(controller: widget.controller),
          ),
        );
      } else {
        Navigator.of(context).pop(true);
      }
    } on AuthAccessException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _submitting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'İşlem sırasında beklenmeyen bir hata oluştu.';
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final perms = widget.controller.authAdmin.permissions;

    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final title = switch (_mode) {
      _AuthMode.claimAdmin => 'İlk Yönetici Kurulumu',
      _AuthMode.register => 'Yeni Hesap Oluştur',
      _AuthMode.login => 'Hesaba Giriş Yap',
    };

    final subtitle = switch (_mode) {
      _AuthMode.claimAdmin =>
        'Güvenlik için yönetici şifresi kaynak kodda sabit tutulmaz. Kendi kullanıcı adınızı ve en az 8 karakterli güçlü şifrenizi belirleyin.',
      _AuthMode.register =>
        'Bu cihazda yerel ve şifrelenmiş kullanıcı hesabı oluşturun.',
      _AuthMode.login =>
        'Yönetici hesabınızla giriş yaptığınızda doğrudan Yönetici Paneli açılır.',
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Hesap & Giriş',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            color: primary.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _mode == _AuthMode.claimAdmin
                                ? Icons.admin_panel_settings_outlined
                                : Icons.person_outline,
                            size: 28,
                            color: primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('Giriş'),
                            selected: _mode == _AuthMode.login,
                            onSelected: (_) => setState(() {
                              _mode = _AuthMode.login;
                              _error = null;
                            }),
                          ),
                          if (perms.allowRegistration)
                            ChoiceChip(
                              label: const Text('Kayıt Ol'),
                              selected: _mode == _AuthMode.register,
                              onSelected: (_) => setState(() {
                                _mode = _AuthMode.register;
                                _error = null;
                              }),
                            ),
                          if (!_adminClaimed)
                            ChoiceChip(
                              label: const Text('Yönetici Kur'),
                              selected: _mode == _AuthMode.claimAdmin,
                              onSelected: (_) => setState(() {
                                _mode = _AuthMode.claimAdmin;
                                _error = null;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      TextField(
                        controller: _usernameCtrl,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Kullanıcı adı',
                          prefixIcon: Icon(Icons.alternate_email),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      if (_mode != _AuthMode.login) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _displayNameCtrl,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Görünen ad (isteğe bağlı)',
                            prefixIcon: Icon(Icons.badge_outlined),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: _passwordCtrl,
                        obscureText: _obscurePassword,
                        textInputAction: _mode == _AuthMode.login
                            ? TextInputAction.done
                            : TextInputAction.next,
                        onSubmitted:
                            _mode == _AuthMode.login ? (_) => _submit() : null,
                        decoration: InputDecoration(
                          labelText: 'Şifre',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ),
                      if (_mode != _AuthMode.login) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _confirmPasswordCtrl,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _submit(),
                          decoration: const InputDecoration(
                            labelText: 'Şifre tekrar',
                            prefixIcon: Icon(Icons.verified_outlined),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: theme.colorScheme.error,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _submitting ? null : _submit,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: Text(
                          _submitting
                              ? 'Doğrulanıyor…'
                              : switch (_mode) {
                                  _AuthMode.claimAdmin => 'Yönetici Hesabını Oluştur',
                                  _AuthMode.register => 'Kayıt Ol',
                                  _AuthMode.login => 'Giriş Yap',
                                },
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: const Text('Şimdi değil, devam et'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
