import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/kaza_models.dart';

class HeatmapCalendarCard extends StatefulWidget {
  const HeatmapCalendarCard({
    super.key,
    required this.cells,
    required this.remainingFreezes,
    required this.onToggleFreeze,
  });

  final List<HeatmapCell> cells;
  final int remainingFreezes;
  final Future<bool> Function(String dateKey) onToggleFreeze;

  @override
  State<HeatmapCalendarCard> createState() => _HeatmapCalendarCardState();
}

class _HeatmapCalendarCardState extends State<HeatmapCalendarCard> {
  HeatmapCell? _selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;
    final dateFmt = DateFormat('d MMMM yyyy, EEEE', 'tr_TR');

    final activeCell = _selected ?? (widget.cells.isNotEmpty ? widget.cells.last : null);
    final int maxCount = widget.cells.fold<int>(1, (prev, c) => c.count > prev ? c.count : prev);

    // Organize 84 days into 12 columns x 7 rows
    final int columnCount = (widget.cells.length / 7).ceil();

    Color cellColor(HeatmapCell cell) {
      if (cell.isFrozen) return const Color(0xFF0284C7);
      if (cell.count <= 0) {
        return isDark ? const Color(0xFF27272A) : const Color(0xFFEAE5E3);
      }
      final ratio = cell.count / maxCount;
      if (ratio >= 0.75) return primary;
      if (ratio >= 0.45) return primary.withValues(alpha: 0.7);
      if (ratio >= 0.2) return primary.withValues(alpha: 0.45);
      return primary.withValues(alpha: 0.28);
    }

    Color? borderForSpecial(HeatmapCell cell) {
      if (cell.specialKind == 'kandil' || cell.specialKind == 'bayram') {
        return const Color(0xFFD97706);
      }
      if (cell.specialKind == 'ramazan') {
        return const Color(0xFF059669);
      }
      if (cell.isFriday) {
        return primary.withValues(alpha: 0.55);
      }
      return null;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '12 Haftalık Isı Haritası',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
                Text(
                  'Dondurma Hakkı: ${widget.remainingFreezes}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0284C7),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: List.generate(columnCount, (colIdx) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Column(
                      children: List.generate(7, (rowIdx) {
                        final idx = colIdx * 7 + rowIdx;
                        if (idx >= widget.cells.length) {
                          return const SizedBox(width: 19, height: 19);
                        }
                        final cell = widget.cells[idx];
                        final isSelected = activeCell?.dateKey == cell.dateKey;
                        final specialBorder = borderForSpecial(cell);

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: GestureDetector(
                            onTap: () => setState(() => _selected = cell),
                            child: Container(
                              width: 19,
                              height: 19,
                              decoration: BoxDecoration(
                                color: cellColor(cell),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: isSelected
                                      ? theme.colorScheme.onSurface
                                      : (specialBorder ?? Colors.transparent),
                                  width: isSelected ? 2 : 1.4,
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 10),
            const Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _LegendDot(color: Color(0xFFD97706), label: 'Kandil / Bayram'),
                _LegendDot(color: Color(0xFF059669), label: 'Ramazan'),
                _LegendDot(color: Color(0xFF0284C7), label: 'Seri Dondurma'),
              ],
            ),
            if (activeCell != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: isDark ? 0.14 : 0.06),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            dateFmt.format(activeCell.date),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              '${activeCell.count} vakit',
                              if (activeCell.specialLabel != null) activeCell.specialLabel!,
                              if (activeCell.isFrozen) 'Seri donduruldu',
                            ].join(' · '),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final result = await widget.onToggleFreeze(activeCell.dateKey);
                        if (!mounted) return;
                        if (activeCell.isFrozen) {
                          messenger.showSnackBar(
                            const SnackBar(content: Text('Seri dondurma kaldırıldı.')),
                          );
                        } else if (result) {
                          messenger.showSnackBar(
                            const SnackBar(content: Text('Gün seri dondurma ile korundu.')),
                          );
                        } else {
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text('Bu ayki seri dondurma hakkınız doldu.'),
                            ),
                          );
                        }
                      },
                      icon: Icon(
                        activeCell.isFrozen ? Icons.ac_unit : Icons.shield_outlined,
                        size: 16,
                      ),
                      label: Text(
                        activeCell.isFrozen ? 'Kaldır' : 'Dondur',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(2),
            border: Border.all(color: color, width: 1.8),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.72),
          ),
        ),
      ],
    );
  }
}
