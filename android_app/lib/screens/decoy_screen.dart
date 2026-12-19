import 'package:flutter/material.dart';

/// Harmless stealth/decoy notes screen shown when privacy decoy mode is enabled.
/// Triple-tapping the header or pressing the discreet lock icon reveals the real PIN/biometric screen.
class DecoyScreen extends StatefulWidget {
  const DecoyScreen({
    super.key,
    required this.onRevealRealLock,
  });

  final VoidCallback onRevealRealLock;

  @override
  State<DecoyScreen> createState() => _DecoyScreenState();
}

class _DecoyScreenState extends State<DecoyScreen> {
  final List<String> _notes = [
    'Alışveriş: süt, ekmek, domates, zeytin',
    'Kitap önerisi: İçimizdeki Müzik',
    'Haftalık plan: yürüyüş ve erken uyku',
    'Çiçek sulama: salı ve cuma günleri',
  ];
  final TextEditingController _inputCtrl = TextEditingController();
  int _tapCount = 0;
  DateTime? _lastTap;

  void _handleSecretTap() {
    final now = DateTime.now();
    if (_lastTap == null || now.difference(_lastTap!).inMilliseconds > 900) {
      _tapCount = 1;
    } else {
      _tapCount += 1;
    }
    _lastTap = now;
    if (_tapCount >= 3) {
      _tapCount = 0;
      widget.onRevealRealLock();
    }
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          button: true,
          label: 'Günlük Notlar başlığı. Gerçek kilidi açmak için üç kez dokunun',
          child: GestureDetector(
            onTap: _handleSecretTap,
            child: const Text(
              'Günlük Notlar',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
        actions: [
          Semantics(
            button: true,
            label: 'Kilit ekranını göster',
            child: IconButton(
              onPressed: widget.onRevealRealLock,
              tooltip: 'Kilit',
              icon: Icon(
                Icons.more_vert,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Yeni not ekle…',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: 'Yeni not ekle',
                  child: FilledButton(
                    onPressed: () {
                      final text = _inputCtrl.text.trim();
                      if (text.isEmpty) return;
                      setState(() {
                        _notes.insert(0, text);
                        _inputCtrl.clear();
                      });
                    },
                    child: const Text('Ekle'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: ListView.separated(
                itemCount: _notes.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.note_outlined),
                      title: Text(_notes[index]),
                      trailing: Semantics(
                        button: true,
                        label: 'Notu sil',
                        child: IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(() => _notes.removeAt(index)),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
