import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/logging/structured_logger.dart';
import '../../data/database_helper.dart';
import '../prayer/solar_calculation_service.dart';
import '../quran/quran_reader_screen.dart';
import '../library/religious_library_screen.dart';
import 'module_flags_service.dart';

class ToolsHubScreen extends StatefulWidget {
  const ToolsHubScreen({super.key});

  @override
  State<ToolsHubScreen> createState() => _ToolsHubScreenState();
}

class _ToolsHubScreenState extends State<ToolsHubScreen> {
  final ModuleFlagsService _flagsService = ModuleFlagsService.instance;
  final TextEditingController _todoCtrl = TextEditingController();
  final TextEditingController _calcACtrl = TextEditingController();
  final TextEditingController _calcBCtrl = TextEditingController();

  List<Map<String, Object?>> _todos = [];
  int _waterGlasses = 0;
  int _pomodoroRemainingSec = 25 * 60;
  bool _pomodoroRunning = false;
  Timer? _pomodoroTimer;
  String _calcResult = '—';

  @override
  void initState() {
    super.initState();
    _flagsService.addListener(_onFlagsChanged);
    _loadTodos();
  }

  @override
  void dispose() {
    _flagsService.removeListener(_onFlagsChanged);
    _pomodoroTimer?.cancel();
    _todoCtrl.dispose();
    _calcACtrl.dispose();
    _calcBCtrl.dispose();
    super.dispose();
  }

  void _onFlagsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadTodos() async {
    try {
      final rows = await DatabaseHelper.instance.loadQuickTodos();
      if (!mounted) return;
      setState(() => _todos = rows);
    } catch (_) {
      // Ignore in widget tests without sqflite.
    }
  }

  void _togglePomodoro() {
    if (_pomodoroRunning) {
      _pomodoroTimer?.cancel();
      setState(() => _pomodoroRunning = false);
      return;
    }
    setState(() => _pomodoroRunning = true);
    _pomodoroTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_pomodoroRemainingSec > 0) {
          _pomodoroRemainingSec -= 1;
        } else {
          _pomodoroTimer?.cancel();
          _pomodoroRunning = false;
          HapticFeedback.mediumImpact();
        }
      });
    });
  }

  void _compute(String op) {
    final a = double.tryParse(_calcACtrl.text.replaceAll(',', '.').trim());
    final b = double.tryParse(_calcBCtrl.text.replaceAll(',', '.').trim());
    if (a == null || b == null) {
      setState(() => _calcResult = 'Geçerli sayı girin');
      return;
    }
    final res = switch (op) {
      '+' => a + b,
      '-' => a - b,
      '*' => a * b,
      '/' => b == 0 ? double.nan : a / b,
      _ => double.nan,
    };
    setState(() {
      _calcResult = res.isNaN ? 'Tanımsız' : res.toStringAsFixed(res % 1 == 0 ? 0 : 2);
    });
  }

  Future<void> _compactDb() async {
    try {
      await DatabaseHelper.instance.compactDatabase();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Veritabanı optimize edildi ve sıkıştırıldı.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sıkıştırma şu an kullanılamıyor.')),
      );
    }
  }

  void _showSafeLogs() {
    final text = StructuredLogger.exportSafeText();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Maskelenmiş Sistem Günlükleri'),
        content: SingleChildScrollView(
          child: SelectableText(
            text.isEmpty ? 'Henüz kayıt yok.' : text,
            style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              StructuredLogger.clear();
              Navigator.of(ctx).pop();
            },
            child: const Text('Temizle'),
          ),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Kopyala'),
          ),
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
    final flags = _flagsService.flags;
    final primary = Theme.of(context).colorScheme.primary;
    final qiblaDeg = SolarCalculationService.calculateQiblaBearing();
    final mins = (_pomodoroRemainingSec ~/ 60).toString().padLeft(2, '0');
    final secs = (_pomodoroRemainingSec % 60).toString().padLeft(2, '0');

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Modüller & Araçlar',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    child: Text(
                      'Modül Kontrolleri (Lazy-Load)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Kur’an-ı Kerim & FTS5 Arama modülü'),
                    value: flags.quranReaderEnabled,
                    onChanged: (v) => _flagsService.update(
                      flags.copyWith(quranReaderEnabled: v),
                    ),
                  ),
                  if (flags.quranReaderEnabled)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const QuranReaderScreen(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.menu_book_outlined),
                        label: const Text('Kur’an Okuyucu & Arama’yı Aç'),
                      ),
                    ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Dini Kitaplar Kütüphanesi modülü'),
                    value: flags.libraryEnabled,
                    onChanged: (v) => _flagsService.update(
                      flags.copyWith(libraryEnabled: v),
                    ),
                  ),
                  if (flags.libraryEnabled)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const ReligiousLibraryScreen(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.local_library_outlined),
                        label: const Text('Dini Kitaplar Kütüphanesini Aç'),
                      ),
                    ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Mola mini-oyunlar sekmesi'),
                    value: flags.molaGamesEnabled,
                    onChanged: (v) => _flagsService.update(
                      flags.copyWith(molaGamesEnabled: v),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Kerahat vakti rozeti'),
                    value: flags.kerahatBadgeEnabled,
                    onChanged: (v) => _flagsService.update(
                      flags.copyWith(kerahatBadgeEnabled: v),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Kıble yönü aracı'),
                    value: flags.qiblaToolEnabled,
                    onChanged: (v) => _flagsService.update(
                      flags.copyWith(qiblaToolEnabled: v),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Odaklanma (Pomodoro) & Su sayacı'),
                    value: flags.pomodoroWaterEnabled,
                    onChanged: (v) => _flagsService.update(
                      flags.copyWith(pomodoroWaterEnabled: v),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Günlük araçlar (Todo & Hesap Makinesi)'),
                    value: flags.dailyToolsEnabled,
                    onChanged: (v) => _flagsService.update(
                      flags.copyWith(dailyToolsEnabled: v),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Geliştirici & bakım araçları'),
                    value: flags.devDiagnosticsEnabled,
                    onChanged: (v) => _flagsService.update(
                      flags.copyWith(devDiagnosticsEnabled: v),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (flags.qiblaToolEnabled) ...[
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: primary, width: 2),
                      ),
                      child: Transform.rotate(
                        angle: qiblaDeg * (math.pi / 180.0),
                        child: Icon(Icons.navigation, color: primary, size: 32),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Mersin Kıble Açısı',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            'Gerçek Kuzey’den ${qiblaDeg.toStringAsFixed(1)}° (Güneydoğu)',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          const Text(
                            'Mersin: 36.8121° K, 34.6415° D · Pusula kalibrasyonu için cihazı 8 şeklinde çevirin.',
                            style: TextStyle(fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (flags.pomodoroWaterEnabled) ...[
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Odaklanma: $mins:$secs',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Row(
                          children: [
                            IconButton.filledTonal(
                              onPressed: _togglePomodoro,
                              icon: Icon(
                                _pomodoroRunning ? Icons.pause : Icons.play_arrow,
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                _pomodoroTimer?.cancel();
                                setState(() {
                                  _pomodoroRunning = false;
                                  _pomodoroRemainingSec = 25 * 60;
                                });
                              },
                              icon: const Icon(Icons.refresh),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const Divider(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Su Takibi: $_waterGlasses / 8 bardak',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Row(
                          children: [
                            IconButton(
                              onPressed: _waterGlasses > 0
                                  ? () => setState(() => _waterGlasses -= 1)
                                  : null,
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                            IconButton(
                              onPressed: () => setState(() => _waterGlasses += 1),
                              icon: const Icon(Icons.add_circle_outline),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (flags.dailyToolsEnabled) ...[
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Hızlı Yapılacaklar',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _todoCtrl,
                            decoration: const InputDecoration(
                              hintText: 'Görev ekle…',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () async {
                            await DatabaseHelper.instance.addQuickTodo(_todoCtrl.text);
                            _todoCtrl.clear();
                            await _loadTodos();
                          },
                          child: const Text('Ekle'),
                        ),
                      ],
                    ),
                    for (final row in _todos)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Checkbox(
                          value: (row['done'] as num?)?.toInt() == 1,
                          onChanged: (v) async {
                            await DatabaseHelper.instance.toggleQuickTodo(
                              (row['id'] as num).toInt(),
                              v ?? false,
                            );
                            await _loadTodos();
                          },
                        ),
                        title: Text(row['title'] as String),
                        trailing: IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () async {
                            await DatabaseHelper.instance
                                .deleteQuickTodo((row['id'] as num).toInt());
                            await _loadTodos();
                          },
                        ),
                      ),
                    const Divider(),
                    const Text(
                      'Hızlı Hesap Makinesi',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _calcACtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'A',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _calcBCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'B',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final op in const ['+', '-', '*', '/'])
                          FilledButton.tonal(
                            onPressed: () => _compute(op),
                            child: Text(op),
                          ),
                        Text(
                          'Sonuç: $_calcResult',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (flags.devDiagnosticsEnabled) ...[
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Geliştirici & Bakım',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _compactDb,
                      icon: const Icon(Icons.cleaning_services_outlined),
                      label: const Text('Önbelleği Temizle / Sıkıştır (VACUUM)'),
                    ),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: _showSafeLogs,
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: const Text('Maskelenmiş Günlükleri Göster'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
