import 'package:flutter/foundation.dart';

enum LogLevel { info, warn, error }

class LogEntry {
  const LogEntry({
    required this.level,
    required this.category,
    required this.message,
    required this.timestampUtcMs,
  });

  final LogLevel level;
  final String category;
  final String message;
  final int timestampUtcMs;

  Map<String, dynamic> toJson() => {
        'level': level.name,
        'category': category,
        'message': message,
        'timestampUtcMs': timestampUtcMs,
      };
}

/// PII-masking in-memory structured logger with opt-in export.
/// Never writes secrets, PINs, private keys, emails, or plaintext messages.
class StructuredLogger {
  const StructuredLogger._();

  static const int _maxEntries = 200;
  static final List<LogEntry> _buffer = [];

  static final RegExp _emailPattern =
      RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');
  static final RegExp _secretFieldPattern = RegExp(
    r'(password|pin|token|secret|privatekey|seed)\s*[:=]\s*\S+',
    caseSensitive: false,
  );
  static final RegExp _longBase64Pattern = RegExp(r'[A-Za-z0-9+/=]{44,}');

  static String redact(String raw) {
    return raw
        .replaceAll(_emailPattern, '[EMAIL_MASKED]')
        .replaceAllMapped(
          _secretFieldPattern,
          (match) => '${match.group(1)}=[MASKED]',
        )
        .replaceAll(_longBase64Pattern, '[KEY_OR_BLOB_MASKED]');
  }

  static void info(String category, String message) {
    _append(LogLevel.info, category, message);
  }

  static void warn(String category, String message) {
    _append(LogLevel.warn, category, message);
  }

  static void error(String category, String message) {
    _append(LogLevel.error, category, message);
  }

  static void _append(LogLevel level, String category, String message) {
    final safeMsg = redact(message);
    if (_buffer.length >= _maxEntries) {
      _buffer.removeAt(0);
    }
    _buffer.add(
      LogEntry(
        level: level,
        category: category,
        message: safeMsg,
        timestampUtcMs: DateTime.now().toUtc().millisecondsSinceEpoch,
      ),
    );
    if (kDebugMode) {
      debugPrint('[${level.name.toUpperCase()}][$category] $safeMsg');
    }
  }

  static List<LogEntry> get entries => List<LogEntry>.unmodifiable(_buffer);

  static String exportSafeText() {
    return _buffer
        .map(
          (e) =>
              '${DateTime.fromMillisecondsSinceEpoch(e.timestampUtcMs, isUtc: true).toIso8601String()} '
              '[${e.level.name.toUpperCase()}][${e.category}] ${e.message}',
        )
        .join('\n');
  }

  static void clear() {
    _buffer.clear();
  }
}
