import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ModuleFlags {
  const ModuleFlags({
    this.quranReaderEnabled = true,
    this.libraryEnabled = true,
    this.molaGamesEnabled = true,
    this.kerahatBadgeEnabled = true,
    this.qiblaToolEnabled = true,
    this.dailyToolsEnabled = true,
    this.pomodoroWaterEnabled = true,
    this.devDiagnosticsEnabled = false,
  });

  final bool quranReaderEnabled;
  final bool libraryEnabled;
  final bool molaGamesEnabled;
  final bool kerahatBadgeEnabled;
  final bool qiblaToolEnabled;
  final bool dailyToolsEnabled;
  final bool pomodoroWaterEnabled;
  final bool devDiagnosticsEnabled;

  ModuleFlags copyWith({
    bool? quranReaderEnabled,
    bool? libraryEnabled,
    bool? molaGamesEnabled,
    bool? kerahatBadgeEnabled,
    bool? qiblaToolEnabled,
    bool? dailyToolsEnabled,
    bool? pomodoroWaterEnabled,
    bool? devDiagnosticsEnabled,
  }) {
    return ModuleFlags(
      quranReaderEnabled: quranReaderEnabled ?? this.quranReaderEnabled,
      libraryEnabled: libraryEnabled ?? this.libraryEnabled,
      molaGamesEnabled: molaGamesEnabled ?? this.molaGamesEnabled,
      kerahatBadgeEnabled: kerahatBadgeEnabled ?? this.kerahatBadgeEnabled,
      qiblaToolEnabled: qiblaToolEnabled ?? this.qiblaToolEnabled,
      dailyToolsEnabled: dailyToolsEnabled ?? this.dailyToolsEnabled,
      pomodoroWaterEnabled: pomodoroWaterEnabled ?? this.pomodoroWaterEnabled,
      devDiagnosticsEnabled: devDiagnosticsEnabled ?? this.devDiagnosticsEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'quranReaderEnabled': quranReaderEnabled,
        'libraryEnabled': libraryEnabled,
        'molaGamesEnabled': molaGamesEnabled,
        'kerahatBadgeEnabled': kerahatBadgeEnabled,
        'qiblaToolEnabled': qiblaToolEnabled,
        'dailyToolsEnabled': dailyToolsEnabled,
        'pomodoroWaterEnabled': pomodoroWaterEnabled,
        'devDiagnosticsEnabled': devDiagnosticsEnabled,
      };

  static ModuleFlags fromJson(Map<String, dynamic> json) {
    return ModuleFlags(
      quranReaderEnabled: (json['quranReaderEnabled'] as bool?) ?? true,
      libraryEnabled: (json['libraryEnabled'] as bool?) ?? true,
      molaGamesEnabled: (json['molaGamesEnabled'] as bool?) ?? true,
      kerahatBadgeEnabled: (json['kerahatBadgeEnabled'] as bool?) ?? true,
      qiblaToolEnabled: (json['qiblaToolEnabled'] as bool?) ?? true,
      dailyToolsEnabled: (json['dailyToolsEnabled'] as bool?) ?? true,
      pomodoroWaterEnabled: (json['pomodoroWaterEnabled'] as bool?) ?? true,
      devDiagnosticsEnabled: (json['devDiagnosticsEnabled'] as bool?) ?? false,
    );
  }
}

/// Persists lazy-loaded feature flags so the main Kaza tracker stays minimal.
class ModuleFlagsService extends ChangeNotifier {
  ModuleFlagsService._();
  static final ModuleFlagsService instance = ModuleFlagsService._();

  static const String _storageKey = 'kaza_module_flags_v1';
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  ModuleFlags _flags = const ModuleFlags();
  ModuleFlags get flags => _flags;

  Future<void> load() async {
    try {
      final raw = await _storage.read(key: _storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _flags = ModuleFlags.fromJson(decoded);
          notifyListeners();
        }
      }
    } catch (_) {
      _flags = const ModuleFlags();
    }
  }

  Future<void> update(ModuleFlags next) async {
    _flags = next;
    notifyListeners();
    try {
      await _storage.write(key: _storageKey, value: jsonEncode(next.toJson()));
    } catch (_) {
      // Keep in-memory flags active if keystore write fails transiently.
    }
  }
}
