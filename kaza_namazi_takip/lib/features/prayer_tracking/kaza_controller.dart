import 'package:flutter/foundation.dart';

enum PrayerType { sabah, ogle, ikindi, aksam, yatsi, vitir }

class PrayerDebtSnapshot {
  const PrayerDebtSnapshot({
    required this.initial,
    required this.completed,
  });

  final Map<PrayerType, int> initial;
  final Map<PrayerType, int> completed;

  int remainingFor(PrayerType type) {
    final rem = (initial[type] ?? 0) - (completed[type] ?? 0);
    return rem < 0 ? 0 : rem;
  }

  int get totalInitial => initial.values.fold(0, (a, b) => a + b);
  int get totalCompleted => completed.values.fold(0, (a, b) => a + b);
  int get totalRemaining => PrayerType.values.fold(0, (sum, t) => sum + remainingFor(t));
}

/// Pure domain calculation service (never emits absolute religious rulings;
/// assumptions are always surfaced clearly to the user).
class KazaCalculationService {
  const KazaCalculationService();

  int estimateNetMissedDays({
    required DateTime startDate,
    required DateTime endDate,
    int excusedDays = 0,
    int travelDays = 0,
  }) {
    final rawDays = endDate.difference(startDate).inDays;
    if (rawDays <= 0) return 0;
    final adjusted = rawDays - excusedDays - travelDays;
    return adjusted < 0 ? 0 : adjusted;
  }

  Map<PrayerType, int> buildUniformDebt({
    required int netDays,
    required Set<PrayerType> includedPrayers,
  }) {
    final safeDays = netDays < 0 ? 0 : netDays;
    return {
      for (final p in PrayerType.values) p: includedPrayers.contains(p) ? safeDays : 0,
    };
  }
}

/// Preserved KazaController API layer with safe non-negative clamping & Undo stack.
/// [VARSAYIM] Wire persistence callbacks to existing KazaRepository / sqflite DAO.
class KazaController extends ChangeNotifier {
  KazaController({
    required Map<PrayerType, int> initialDebt,
    Map<PrayerType, int>? completedDebt,
  })  : _initial = {for (final p in PrayerType.values) p: (initialDebt[p] ?? 0).clamp(0, 1000000)},
        _completed = {for (final p in PrayerType.values) p: (completedDebt?[p] ?? 0).clamp(0, 1000000)};

  final Map<PrayerType, int> _initial;
  final Map<PrayerType, int> _completed;
  final List<Map<PrayerType, int>> _undoDeltas = <Map<PrayerType, int>>[];

  PrayerDebtSnapshot get snapshot => PrayerDebtSnapshot(
        initial: Map.unmodifiable(_initial),
        completed: Map.unmodifiable(_completed),
      );

  bool get canUndo => _undoDeltas.isNotEmpty;

  /// Applies a bulk deduction (positive = mark prayers prayed, negative = restore debt).
  /// Never allows completed > initial or completed < 0.
  Map<PrayerType, int> applyDelta(Map<PrayerType, int> requestedDelta) {
    final applied = <PrayerType, int>{};
    for (final entry in requestedDelta.entries) {
      final type = entry.key;
      final current = _completed[type] ?? 0;
      final maxAllowed = _initial[type] ?? 0;
      final next = (current + entry.value).clamp(0, maxAllowed);
      final actualDelta = next - current;
      if (actualDelta != 0) {
        _completed[type] = next;
        applied[type] = actualDelta;
      }
    }
    if (applied.isNotEmpty) {
      _undoDeltas.add(applied);
      notifyListeners();
    }
    return applied;
  }

  bool undoLastAction() {
    if (_undoDeltas.isEmpty) return false;
    final last = _undoDeltas.removeLast();
    for (final entry in last.entries) {
      final type = entry.key;
      final current = _completed[type] ?? 0;
      final maxAllowed = _initial[type] ?? 0;
      _completed[type] = (current - entry.value).clamp(0, maxAllowed);
    }
    notifyListeners();
    return true;
  }
}
