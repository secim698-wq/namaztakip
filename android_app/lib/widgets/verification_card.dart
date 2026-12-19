import 'package:flutter/material.dart';
import '../models/kaza_models.dart';

class VerificationCardDialog extends StatelessWidget {
  const VerificationCardDialog({
    super.key,
    required this.summary,
  });

  final VerificationSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final matrix = _buildDeterministicMatrix(summary.fingerprint, 11);

    return AlertDialog(
      title: const Text(
        'Yedek Doğrulama Kartı',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: primary.withValues(alpha: 0.35), width: 1.5),
            ),
            child: Column(
              children: List.generate(matrix.length, (r) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(matrix[r].length, (c) {
                    return Container(
                      width: 11,
                      height: 11,
                      color: matrix[r][c] ? const Color(0xFF18181B) : Colors.white,
                    );
                  }),
                );
              }),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            summary.shortCode,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.6,
              color: primary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${summary.totalMarks} işaretli vakit · ${summary.totalNotes} gün notu',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          SelectableText(
            'SHA-256: ${summary.fingerprint.substring(0, 24)}…',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.5,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Bu görsel doğrulama matrisi çevrimdışı SHA-256 özetinden üretilir; iki cihazdaki yedeğin birebir aynı olduğunu karşılaştırmanızı sağlar.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.5,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
            ),
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Tamam'),
        ),
      ],
    );
  }

  static List<List<bool>> _buildDeterministicMatrix(String hexHash, int size) {
    final bits = <bool>[];
    for (int i = 0; i < hexHash.length; i += 1) {
      final nibble = int.tryParse(hexHash[i], radix: 16) ?? 0;
      bits.add((nibble & 8) != 0);
      bits.add((nibble & 4) != 0);
      bits.add((nibble & 2) != 0);
      bits.add((nibble & 1) != 0);
    }
    final grid = List.generate(size, (_) => List.filled(size, false));
    int cursor = 0;
    for (int r = 0; r < size; r += 1) {
      for (int c = 0; c <= size ~/ 2; c += 1) {
        final on = bits[cursor % bits.length];
        grid[r][c] = on;
        grid[r][size - 1 - c] = on;
        cursor += 1;
      }
    }
    // Corner alignment markers for clear visual comparison
    for (final corner in [(0, 0), (0, size - 2), (size - 2, 0)]) {
      grid[corner.$1][corner.$2] = true;
      grid[corner.$1][corner.$2 + 1] = true;
      grid[corner.$1 + 1][corner.$2] = true;
      grid[corner.$1 + 1][corner.$2 + 1] = true;
    }
    return grid;
  }
}
