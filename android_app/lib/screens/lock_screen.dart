import 'package:flutter/material.dart';
import '../state/kaza_controller.dart';

class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.controller});

  final KazaController controller;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final TextEditingController _pinCtrl = TextEditingController();
  String? _error;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.controller.settings.biometricEnabled &&
          widget.controller.canUseBiometrics) {
        _tryBiometric();
      }
    });
  }

  Future<void> _tryBiometric() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    final ok = await widget.controller.unlockWithBiometrics();
    if (!mounted) return;
    setState(() {
      _checking = false;
      if (!ok) _error = 'Biyometrik doğrulama tamamlanamadı.';
    });
  }

  Future<void> _submitPin() async {
    if (_checking) return;
    final pin = _pinCtrl.text.trim();
    if (pin.length < 4) {
      setState(() => _error = 'Lütfen en az 4 haneli PIN girin.');
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    final ok = await widget.controller.unlockWithPin(pin);
    if (!mounted) return;
    if (ok) {
      setState(() => _checking = false);
      return;
    }
    final waitSec = await widget.controller.remainingPinLockoutSeconds();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _error = waitSec > 0
          ? 'Çok fazla hatalı deneme. $waitSec sn sonra tekrar deneyin.'
          : 'PIN hatalı. Tekrar deneyin.';
      _pinCtrl.clear();
    });
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.controller.settings;
    final hideIdentity = settings.hideIdentityInPrivacy;
    final title = hideIdentity ? 'Özel Defter' : settings.customAppTitle;
    final subtitle = hideIdentity
        ? 'Devam etmek için kilidi açın'
        : 'Kişisel kayıtlarınız PIN veya biyometrik ile korunuyor';
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.lock_outline, size: 32, color: primary),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.68),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (settings.pinLockEnabled && widget.controller.hasPinConfigured) ...[
                    TextField(
                      controller: _pinCtrl,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      maxLength: 8,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 20, letterSpacing: 6, fontWeight: FontWeight.w800),
                      decoration: const InputDecoration(
                        labelText: 'PIN',
                        counterText: '',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _submitPin(),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _checking ? null : _submitPin,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: const Text(
                          'Kilidi Aç',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                  if (settings.biometricEnabled && widget.controller.canUseBiometrics) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _tryBiometric,
                        icon: const Icon(Icons.fingerprint),
                        label: const Text('Biyometrik ile Aç'),
                      ),
                    ),
                  ],
                  if (settings.decoyModeEnabled) ...[
                    const SizedBox(height: 10),
                    TextButton.icon(
                      onPressed: widget.controller.enterDecoyScreen,
                      icon: const Icon(Icons.visibility_off_outlined, size: 17),
                      label: const Text('Gizli Ekrana Dön'),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
