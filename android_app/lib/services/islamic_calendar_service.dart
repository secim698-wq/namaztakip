import 'package:flutter/foundation.dart';
import '../models/kaza_models.dart';

@immutable
class SpecialIslamicDay {
  const SpecialIslamicDay({
    required this.dateKey,
    required this.label,
    required this.kind,
  });

  final String dateKey;
  final String label;

  /// One of: 'ramazan', 'kandil', 'bayram', 'cuma'
  final String kind;
}

class IslamicCalendarService {
  const IslamicCalendarService._();

  static const List<({String start, String end, String label})> _ramadanRanges = [
    (start: '2025-03-01', end: '2025-03-29', label: 'Ramazan'),
    (start: '2026-02-19', end: '2026-03-19', label: 'Ramazan'),
    (start: '2027-02-08', end: '2027-03-08', label: 'Ramazan'),
    (start: '2028-01-28', end: '2028-02-26', label: 'Ramazan'),
    (start: '2029-01-16', end: '2029-02-14', label: 'Ramazan'),
    (start: '2030-01-05', end: '2030-02-03', label: 'Ramazan'),
  ];

  static const Map<String, ({String label, String kind})> _specialDates = {
    // 2025
    '2025-01-02': (label: 'Regaip Kandili', kind: 'kandil'),
    '2025-01-26': (label: 'Miraç Kandili', kind: 'kandil'),
    '2025-02-13': (label: 'Berat Kandili', kind: 'kandil'),
    '2025-03-26': (label: 'Kadir Gecesi', kind: 'kandil'),
    '2025-03-30': (label: 'Ramazan Bayramı', kind: 'bayram'),
    '2025-06-06': (label: 'Kurban Bayramı', kind: 'bayram'),
    '2025-09-03': (label: 'Mevlit Kandili', kind: 'kandil'),
    '2025-12-25': (label: 'Regaip Kandili', kind: 'kandil'),
    // 2026
    '2026-01-15': (label: 'Miraç Kandili', kind: 'kandil'),
    '2026-02-02': (label: 'Berat Kandili', kind: 'kandil'),
    '2026-03-16': (label: 'Kadir Gecesi', kind: 'kandil'),
    '2026-03-20': (label: 'Ramazan Bayramı', kind: 'bayram'),
    '2026-05-27': (label: 'Kurban Bayramı', kind: 'bayram'),
    '2026-08-24': (label: 'Mevlit Kandili', kind: 'kandil'),
    '2026-12-10': (label: 'Regaip Kandili', kind: 'kandil'),
    // 2027
    '2027-01-04': (label: 'Miraç Kandili', kind: 'kandil'),
    '2027-01-22': (label: 'Berat Kandili', kind: 'kandil'),
    '2027-03-05': (label: 'Kadir Gecesi', kind: 'kandil'),
    '2027-03-09': (label: 'Ramazan Bayramı', kind: 'bayram'),
    '2027-05-16': (label: 'Kurban Bayramı', kind: 'bayram'),
    '2027-08-14': (label: 'Mevlit Kandili', kind: 'kandil'),
    '2027-12-02': (label: 'Regaip Kandili', kind: 'kandil'),
    // 2028
    '2028-01-11': (label: 'Berat Kandili', kind: 'kandil'),
    '2028-02-22': (label: 'Kadir Gecesi', kind: 'kandil'),
    '2028-02-27': (label: 'Ramazan Bayramı', kind: 'bayram'),
    '2028-05-05': (label: 'Kurban Bayramı', kind: 'bayram'),
    '2028-08-03': (label: 'Mevlit Kandili', kind: 'kandil'),
    // 2029
    '2029-02-10': (label: 'Kadir Gecesi', kind: 'kandil'),
    '2029-02-15': (label: 'Ramazan Bayramı', kind: 'bayram'),
    '2029-04-24': (label: 'Kurban Bayramı', kind: 'bayram'),
    // 2030
    '2030-01-30': (label: 'Kadir Gecesi', kind: 'kandil'),
    '2030-02-04': (label: 'Ramazan Bayramı', kind: 'bayram'),
    '2030-04-13': (label: 'Kurban Bayramı', kind: 'bayram'),
  };

  static String formatDateKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static SpecialIslamicDay? lookup(DateTime date) {
    final key = formatDateKey(date);
    final exact = _specialDates[key];
    if (exact != null) {
      return SpecialIslamicDay(dateKey: key, label: exact.label, kind: exact.kind);
    }

    for (final range in _ramadanRanges) {
      if (key.compareTo(range.start) >= 0 && key.compareTo(range.end) <= 0) {
        return SpecialIslamicDay(dateKey: key, label: range.label, kind: 'ramazan');
      }
    }

    if (date.weekday == DateTime.friday) {
      return SpecialIslamicDay(dateKey: key, label: 'Cuma', kind: 'cuma');
    }

    return null;
  }

  static bool isFriday(DateTime date) => date.weekday == DateTime.friday;

  /// Returns an encouraging target & reminder profile for special Islamic days.
  static IslamicDayProfile? resolveProfile(DateTime date) {
    final special = lookup(date);
    if (special == null) return null;
    switch (special.kind) {
      case 'ramazan':
        return IslamicDayProfile(
          kind: special.kind,
          label: special.label,
          recommendedExtraSlots: 1,
          reminderMessage:
              'Ramazan bereketiyle bugün +1 kaza seti ekleyerek hedeflerinizi hızlandırabilirsiniz.',
        );
      case 'kandil':
        return IslamicDayProfile(
          kind: special.kind,
          label: special.label,
          recommendedExtraSlots: 1,
          reminderMessage:
              '${special.label} mübarek olsun. Günün duasıyla birlikte kaza borcunuzu hafifletmek için güzel bir fırsat.',
        );
      case 'bayram':
        return IslamicDayProfile(
          kind: special.kind,
          label: special.label,
          recommendedExtraSlots: 0,
          reminderMessage:
              '${special.label} mübarek olsun. Bugünü dinlenme ve şükürle geçirip serinizi koruyabilirsiniz.',
        );
      case 'cuma':
        return IslamicDayProfile(
          kind: special.kind,
          label: special.label,
          recommendedExtraSlots: 1,
          reminderMessage:
              'Hayırlı Cumalar. Bugün bir vakit ekstra kaza ekleyerek haftalık temponuzu güçlendirebilirsiniz.',
        );
      default:
        return null;
    }
  }
}
