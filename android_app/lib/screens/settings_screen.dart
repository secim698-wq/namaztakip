import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../models/kaza_models.dart';
import '../services/backup_crypto_service.dart';
import '../services/pdf_export_service.dart';
import '../state/kaza_controller.dart';
import '../theme/app_theme.dart';
import '../features/tools/tools_hub_screen.dart';
import '../widgets/verification_card.dart';
import 'admin_panel_screen.dart';
import 'auth_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});

  final KazaController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _ownerCtrl;
  late TextEditingController _senderCtrl;
  late TextEditingController _dedicationCtrl;
  late TextEditingController _appTitleCtrl;
  late TextEditingController _debtCtrl;
  late TextEditingController _targetCtrl;
  late TextEditingController _phaseCtrl;
  late TextEditingController _weeklyGoalCtrl;

  bool _pdfIncludeMarks = false;
  bool _pdfIncludeCover = true;
  bool _pdfOnlyIncomplete = false;
  bool _pdfLargePrint = false;

  @override
  void initState() {
    super.initState();
    final s = widget.controller.settings;
    _ownerCtrl = TextEditingController(text: s.ownerName);
    _senderCtrl = TextEditingController(text: s.senderName);
    _dedicationCtrl = TextEditingController(text: s.dedicationMessage);
    _appTitleCtrl = TextEditingController(text: s.customAppTitle);
    _debtCtrl = TextEditingController(text: '${s.totalDebtDays}');
    _targetCtrl = TextEditingController(text: '${s.dailyTarget}');
    _phaseCtrl = TextEditingController(text: '${s.phaseGoalDays}');
    _weeklyGoalCtrl = TextEditingController(text: '${s.weeklyGoalMinPrayers}');
  }

  @override
  void dispose() {
    _ownerCtrl.dispose();
    _senderCtrl.dispose();
    _dedicationCtrl.dispose();
    _appTitleCtrl.dispose();
    _debtCtrl.dispose();
    _targetCtrl.dispose();
    _phaseCtrl.dispose();
    _weeklyGoalCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<String?> _askPassphrase({required String title, bool required = false}) async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: InputDecoration(
            labelText: required ? 'Şifre (zorunlu)' : 'Şifre (boş bırakılırsa düz JSON)',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Devam'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return result;
  }

  Future<void> _pruneStaleTempExports(Directory dir) async {
    try {
      final cutoff = DateTime.now().subtract(const Duration(hours: 1));
      await for (final entity in dir.list()) {
        if (entity is File && entity.uri.pathSegments.last.startsWith('kaza_takip_')) {
          final stat = await entity.stat();
          if (stat.modified.isBefore(cutoff)) {
            await entity.delete();
          }
        }
      }
    } catch (_) {
      // Non-fatal temp cache pruning failure.
    }
  }

  Future<bool> _confirmAction({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _exportBackup({required bool encrypted}) async {
    try {
      String? passphrase;
      if (encrypted) {
        final acknowledged = await _confirmAction(
          title: 'Şifreli Yedek Uyarısı',
          message:
              'Bu yedek belirlediğiniz parola ile şifrelenir. Parolayı unutursanız yedek dosyası kurtarılamaz.',
          confirmLabel: 'Anladım, Devam Et',
        );
        if (!acknowledged) return;
        passphrase = await _askPassphrase(title: 'Şifreli Yedek Oluştur', required: true);
        if (passphrase == null || passphrase.trim().length < 6) {
          if (passphrase != null) _toast('Şifre en az 6 karakter olmalıdır.');
          return;
        }
      }
      final content = await widget.controller.exportBackupJson(passphrase: passphrase);
      final dir = await getTemporaryDirectory();
      await _pruneStaleTempExports(dir);
      final suffix = encrypted ? 'sifreli' : 'yedek';
      final file = File('${dir.path}/kaza_takip_${suffix}_${DateTime.now().millisecondsSinceEpoch}.json');
      await file.writeAsString(content);
      await Share.shareXFiles([XFile(file.path)], text: 'Kaza Namazı Takip yedeği');
      _toast(encrypted ? 'Şifreli yedek hazırlandı.' : 'JSON yedeği hazırlandı.');
    } catch (e) {
      _toast('Yedek hatası: $e');
    }
  }

  Future<void> _exportCsv() async {
    try {
      final exportPlain = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('CSV Gizlilik Uyarısı', style: TextStyle(fontWeight: FontWeight.w800)),
          content: const Text(
            'Düz CSV dosyası şifresizdir ve namaz/not kayıtlarınızı açık metin olarak içerir. Şifreli CSV mi yoksa düz CSV mi dışa aktarmak istersiniz?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('İptal'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop('plain'),
              child: const Text('Düz CSV'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop('encrypted'),
              child: const Text('Şifreli CSV'),
            ),
          ],
        ),
      );
      if (exportPlain == null) return;

      String? passphrase;
      if (exportPlain == 'encrypted') {
        passphrase = await _askPassphrase(title: 'Şifreli CSV Parolası', required: true);
        if (passphrase == null || passphrase.trim().length < 6) {
          if (passphrase != null) _toast('Şifre en az 6 karakter olmalıdır.');
          return;
        }
      }

      final csv = await widget.controller.exportCsvString(passphrase: passphrase);
      final dir = await getTemporaryDirectory();
      await _pruneStaleTempExports(dir);
      final ext = exportPlain == 'encrypted' ? 'csv.json' : 'csv';
      final file = File('${dir.path}/kaza_takip_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await file.writeAsString(csv);
      await Share.shareXFiles([XFile(file.path)], text: 'Kaza Namazı CSV dışa aktarımı');
    } catch (e) {
      _toast('CSV hatası: $e');
    }
  }

  Future<void> _importBackup({required bool mergeMode}) async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (picked == null || picked.files.single.path == null) return;
      final raw = await File(picked.files.single.path!).readAsString();
      String? passphrase;
      if (BackupCryptoService.isEncryptedEnvelope(raw)) {
        passphrase = await _askPassphrase(title: 'Şifreli Yedek Parolası', required: true);
        if (passphrase == null) return;
      }

      if (mergeMode) {
        final result = await widget.controller.mergeBackupJson(raw, passphrase: passphrase);
        _toast(
          'Birleştirildi: +${result.addedMarks} yeni, ${result.updatedMarks} güncel, ${result.mergedNotes} not, ${result.mergedFreezes} dondurma.',
        );
      } else {
        final confirmed = await _confirmAction(
          title: 'Tam Geri Yükleme Onayı',
          message:
              'Bu işlem mevcut kaza kayıtlarınızın, notlarınızın ve seri dondurmalarınızın üzerine seçilen yedeği yazacaktır. Emin misiniz?',
          confirmLabel: 'Evet, Geri Yükle',
        );
        if (!confirmed) return;
        await widget.controller.restoreBackupJson(raw, passphrase: passphrase);
        _toast('Yedek tamamen geri yüklendi.');
      }
      final s = widget.controller.settings;
      _debtCtrl.text = '${s.totalDebtDays}';
      _targetCtrl.text = '${s.dailyTarget}';
      _ownerCtrl.text = s.ownerName;
      _senderCtrl.text = s.senderName;
      _dedicationCtrl.text = s.dedicationMessage;
      _appTitleCtrl.text = s.customAppTitle;
    } catch (e) {
      _toast('İçe aktarma hatası: $e');
    }
  }

  Future<void> _openPdfStudio() async {
    final c = widget.controller;
    final total = c.summary!.totalTrackingDays;
    final startCtrl = TextEditingController(text: '1');
    final endCtrl = TextEditingController(text: '${total > 90 ? 90 : total}');
    final titleCtrl = TextEditingController(text: c.settings.customAppTitle);
    final dedCtrl = TextEditingController(text: c.settings.dedicationMessage);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            4,
            18,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Gelişmiş PDF Stüdyosu (Dikey A4)',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'PDF Başlığı',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: dedCtrl,
                  decoration: const InputDecoration(
                    labelText: 'İthaf / Alt Bilgi Satırı',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: startCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Başlangıç Günü',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: endCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Bitiş Günü',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sadece eksik günleri yazdır'),
                  value: _pdfOnlyIncomplete,
                  onChanged: (v) => setSheetState(() => _pdfOnlyIncomplete = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('İthaf kapak sayfası ekle'),
                  value: _pdfIncludeCover,
                  onChanged: (v) => setSheetState(() => _pdfIncludeCover = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('İşaretli kutuları boyalı göster'),
                  value: _pdfIncludeMarks,
                  onChanged: (v) => setSheetState(() => _pdfIncludeMarks = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Büyük & kalın baskı modu'),
                  value: _pdfLargePrint,
                  onChanged: (v) => setSheetState(() => _pdfLargePrint = v),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: () async {
                    final sDay = int.tryParse(startCtrl.text.trim()) ?? 1;
                    final eDay = int.tryParse(endCtrl.text.trim()) ?? total;
                    Navigator.of(ctx).pop();
                    final bytes = await PdfExportService.buildPortraitA4Pdf(
                      settings: c.settings,
                      marks: c.marks,
                      startDay: sDay,
                      endDay: eDay,
                      includeFilledMarks: _pdfIncludeMarks,
                      includeDedicationCover: _pdfIncludeCover,
                      onlyIncompleteDays: _pdfOnlyIncomplete,
                      largePrint: _pdfLargePrint,
                      customTitle: titleCtrl.text,
                      customDedicationLine: dedCtrl.text,
                    );
                    await Printing.layoutPdf(onLayout: (_) async => bytes);
                  },
                  icon: const Icon(Icons.picture_as_pdf),
                  label: const Text('PDF Oluştur & Yazdır / Kaydet'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _configurePin() async {
    final ctrl = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('PIN Belirle'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 8,
          decoration: const InputDecoration(
            labelText: '4-8 haneli PIN',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (pin == null || pin.length < 4) return;
    await widget.controller.setPin(pin);
    _toast('PIN kilidi aktif edildi.');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = c.settings;
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ayarlar & Hediye', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 30),
        children: [
          // 1. Gift & Personalization ("Nazdar için")
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Hediye & Kişiselleştirme',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _appTitleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Özel Uygulama Başlığı',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _ownerCtrl,
                          enabled: !s.lockDedication,
                          decoration: const InputDecoration(
                            labelText: 'Hediye Sahibi',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _senderCtrl,
                          enabled: !s.lockDedication,
                          decoration: const InputDecoration(
                            labelText: 'Gönderen',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _dedicationCtrl,
                    enabled: !s.lockDedication,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'İthaf / Hediye Notu',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Ana ekranda hediye kartını göster'),
                    value: s.showGiftBanner,
                    onChanged: (v) => c.updateSettings(s.copyWith(showGiftBanner: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Hediye mesajını kilitle'),
                    subtitle: const Text('Yanlışlıkla değiştirilmesin & kilitliyken gizlensin'),
                    value: s.lockDedication,
                    onChanged: (v) => c.updateSettings(s.copyWith(lockDedication: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Günün motive edici sözü'),
                    value: s.showDailyQuote,
                    onChanged: (v) => c.updateSettings(s.copyWith(showDailyQuote: v)),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: () async {
                            await c.updateSettings(
                              s.copyWith(
                                customAppTitle: _appTitleCtrl.text.trim().isEmpty
                                    ? 'Nazdar · Kaza Takip'
                                    : _appTitleCtrl.text.trim(),
                                ownerName: _ownerCtrl.text.trim(),
                                senderName: _senderCtrl.text.trim(),
                                dedicationMessage: _dedicationCtrl.text.trim(),
                              ),
                            );
                            _toast('Hediye bilgileri kaydedildi.');
                          },
                          child: const Text('Kaydet'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: c.openWelcomeCard,
                        icon: const Icon(Icons.card_giftcard, size: 17),
                        label: const Text('Önizle'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // 2. Theme & Custom Accent Color
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Tema & Özel Renk',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AppThemeChoice.values.map((choice) {
                      final selected = s.theme == choice;
                      return ChoiceChip(
                        label: Text(choice.label),
                        selected: selected,
                        onSelected: (_) => c.setTheme(choice),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Vurgu Rengi Seçici',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ActionChip(
                        label: const Text('Varsayılan'),
                        onPressed: () => c.updateSettings(s.copyWith(clearCustomAccent: true)),
                      ),
                      ...AppTheme.accentPresets.map((preset) {
                        final selected = s.customAccentHex == preset.hex;
                        return GestureDetector(
                          onTap: () => c.updateSettings(s.copyWith(customAccentHex: preset.hex)),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: Color(preset.hex),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected
                                    ? Theme.of(context).colorScheme.onSurface
                                    : Colors.transparent,
                                width: 2.5,
                              ),
                            ),
                            child: selected
                                ? const Icon(Icons.check, size: 15, color: Colors.white)
                                : null,
                          ),
                        );
                      }),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // 3. Debt Plan & Lock
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Borç Planı & Şablonlar',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: KazaTemplate.values.map((tpl) {
                      return OutlinedButton(
                        onPressed: s.debtLocked && tpl != KazaTemplate.customLocked
                            ? null
                            : () async {
                                await c.applyTemplate(tpl);
                                _debtCtrl.text = '${c.settings.totalDebtDays}';
                                _targetCtrl.text = '${c.settings.dailyTarget}';
                                _phaseCtrl.text = '${c.settings.phaseGoalDays}';
                                _toast('${tpl.label} uygulandı.');
                              },
                        child: Text(tpl.label, style: const TextStyle(fontSize: 12)),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _debtCtrl,
                          enabled: !s.debtLocked,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Toplam Gün',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _targetCtrl,
                          enabled: !s.debtLocked,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Günlük Set',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _phaseCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Faz Hedefi (gün)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _weeklyGoalCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Haftalık Hedef (vakit)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Vitir namazını dahil et'),
                    value: s.includeVitir,
                    onChanged: (v) => c.updateSettings(s.copyWith(includeVitir: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Borç gün sayısını kilitle'),
                    subtitle: const Text('Yanlışlıkla değiştirilmesini engeller'),
                    value: s.debtLocked,
                    onChanged: (v) => c.updateSettings(s.copyWith(debtLocked: v)),
                  ),
                  FilledButton(
                    onPressed: () async {
                      final total = (int.tryParse(_debtCtrl.text.trim()) ?? s.totalDebtDays).clamp(1, 99999);
                      final target = (int.tryParse(_targetCtrl.text.trim()) ?? s.dailyTarget).clamp(1, 20);
                      final phase = (int.tryParse(_phaseCtrl.text.trim()) ?? s.phaseGoalDays).clamp(1, 99999);
                      final weekly = (int.tryParse(_weeklyGoalCtrl.text.trim()) ?? s.weeklyGoalMinPrayers).clamp(5, 700);
                      await c.updateSettings(
                        s.copyWith(
                          totalDebtDays: total,
                          dailyTarget: target,
                          phaseGoalDays: phase,
                          weeklyGoalMinPrayers: weekly,
                        ),
                      );
                      _toast('Plan ayarları güncellendi.');
                    },
                    child: const Text('Planı Kaydet'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // 4. Accessibility & Quick Access
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Erişilebilirlik & Hızlı Erişim',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Geniş dokunmatik kutular'),
                    value: s.wideBoxesMode,
                    onChanged: (v) => c.updateSettings(s.copyWith(wideBoxesMode: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Büyük yazı modu'),
                    value: s.largeTextMode,
                    onChanged: (v) => c.updateSettings(s.copyWith(largeTextMode: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tek elle kullanım modu'),
                    subtitle: const Text('Hızlı tamamlama ve geri al çubuğunu alta taşır'),
                    value: s.oneHandedMode,
                    onChanged: (v) => c.updateSettings(s.copyWith(oneHandedMode: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Hafif titreşim onayı'),
                    value: s.hapticEnabled,
                    onChanged: (v) => c.updateSettings(s.copyWith(hapticEnabled: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Hafif sesli onay'),
                    value: s.soundEnabled,
                    onChanged: (v) => c.updateSettings(s.copyWith(soundEnabled: v)),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Ana ekran widget\'ı ve Hızlı Ayarlar kutucuğu eklendi: telefonunuzda uzun basarak "Kaza Takip" widget\'ını ana ekrana koyabilirsiniz.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // 5. Advanced PDF Studio
          Card(
            child: ListTile(
              leading: Icon(Icons.picture_as_pdf, color: primary),
              title: const Text(
                'Gelişmiş PDF Stüdyosu',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: const Text('Dikey A4 · 3 sütun · sadece eksik günler · özel başlık'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _openPdfStudio,
            ),
          ),
          const SizedBox(height: 12),
          // 6. Encrypted Offline Backup, CSV, Diff Merge & Verification Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Çevrimdışı Yedekleme & Birleştirme',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () => _exportBackup(encrypted: true),
                    icon: const Icon(Icons.enhanced_encryption),
                    label: const Text('Şifreli JSON Yedeği Al'),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _exportBackup(encrypted: false),
                          icon: const Icon(Icons.download, size: 17),
                          label: const Text('Düz JSON'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _exportCsv,
                          icon: const Icon(Icons.table_chart_outlined, size: 17),
                          label: const Text('CSV'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () => _importBackup(mergeMode: true),
                          icon: const Icon(Icons.merge_type, size: 18),
                          label: const Text('Fark Birleştir'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _importBackup(mergeMode: false),
                          icon: const Icon(Icons.restore, size: 17),
                          label: const Text('Geri Yükle'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: () {
                      final vs = c.getVerificationSummary();
                      showDialog<void>(
                        context: context,
                        builder: (_) => VerificationCardDialog(summary: vs),
                      );
                    },
                    icon: const Icon(Icons.qr_code_2),
                    label: const Text('Doğrulama Kartı (SHA-256 Özet)'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // 7. Privacy & Security (PIN, Biometric, Hide Identity, Decoy Screen)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Gizlilik & Güvenlik',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('PIN kilidi'),
                    subtitle: Text(c.hasPinConfigured ? 'PIN ayarlı' : 'Kurmak için dokunun'),
                    value: s.pinLockEnabled,
                    onChanged: (v) async {
                      if (v) {
                        await _configurePin();
                      } else {
                        await c.clearPin();
                      }
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Biyometrik kilit'),
                    subtitle: Text(
                      c.canUseBiometrics ? 'Parmak izi / yüz tanıma kullanılabilir' : 'Bu cihazda desteklenmiyor',
                    ),
                    value: s.biometricEnabled,
                    onChanged: !c.canUseBiometrics
                        ? null
                        : (v) => c.updateSettings(s.copyWith(biometricEnabled: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Kilitliyken isim ve içeriği gizle'),
                    value: s.hideIdentityInPrivacy,
                    onChanged: (v) => c.updateSettings(s.copyWith(hideIdentityInPrivacy: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Gizli (Sahte Notlar) ekran modu'),
                    subtitle: const Text('Açılışta zararsız not defteri gösterilir; başlığa 3 kez dokunulur'),
                    value: s.decoyModeEnabled,
                    onChanged: (v) => c.updateSettings(s.copyWith(decoyModeEnabled: v)),
                  ),
                  if (s.pinLockEnabled || s.biometricEnabled)
                    OutlinedButton.icon(
                      onPressed: c.lockAppNow,
                      icon: const Icon(Icons.lock_outline),
                      label: const Text('Uygulamayı Şimdi Kilitle'),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Hesap & Yönetici Paneli',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    c.authAdmin.currentSession != null
                        ? 'Aktif oturum: @${c.authAdmin.currentSession!.username} (${c.authAdmin.currentSession!.role.label})'
                        : 'Kayıt ol / giriş yap veya ilk yönetici hesabını oluştur.',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () {
                      final session = c.authAdmin.currentSession;
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => session?.isAdmin == true
                              ? AdminPanelScreen(controller: c)
                              : AuthScreen(controller: c),
                        ),
                      );
                    },
                    icon: Icon(
                      c.authAdmin.currentSession?.isAdmin == true
                          ? Icons.admin_panel_settings_outlined
                          : Icons.login,
                    ),
                    label: Text(
                      c.authAdmin.currentSession?.isAdmin == true
                          ? 'Yönetici Panelini Aç'
                          : 'Giriş Yap / Kayıt Ol',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: Icon(Icons.extension_outlined, color: primary),
              title: const Text(
                'Modüller & Günlük Araçlar',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: const Text(
                'Mola oyunları, Kıble, Kerahat, Pomodoro, Su, Yapılacaklar, Bakım',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ToolsHubScreen(),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
