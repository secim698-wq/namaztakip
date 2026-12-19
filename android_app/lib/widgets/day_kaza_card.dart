import 'package:flutter/material.dart';
import '../models/kaza_models.dart';

class DayKazaCard extends StatelessWidget {
  const DayKazaCard({
    super.key,
    required this.dayNumber,
    required this.prayers,
    required this.slotCount,
    required this.marks,
    required this.hasNote,
    required this.largeText,
    this.compact = false,
    this.wideBoxes = false,
    required this.onToggleBox,
    required this.onOpenDayActions,
  });

  final int dayNumber;
  final List<PrayerType> prayers;
  final int slotCount;
  final Map<String, PrayerMark> marks;
  final bool hasNote;
  final bool largeText;
  final bool compact;
  final bool wideBoxes;
  final void Function(PrayerType prayer, int slotIndex) onToggleBox;
  final VoidCallback onOpenDayActions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final borderColor = isDark ? const Color(0xFF4B5563) : const Color(0xFF1C1917);
    final cardSurface = theme.colorScheme.surface;
    final primary = theme.colorScheme.primary;

    final int totalSlots = prayers.length * slotCount;
    int filledSlots = 0;
    for (final p in prayers) {
      for (int s = 0; s < slotCount; s += 1) {
        if (marks.containsKey(PrayerMark.composeKey(dayNumber, p, s))) {
          filledSlots += 1;
        }
      }
    }
    final bool isComplete = filledSlots >= totalSlots;

    final double titleFont = compact
        ? 10.5
        : (largeText ? 16 : 13.5);
    final double prayerFont = compact
        ? 9.5
        : (largeText ? 14 : 12);
    final double boxSize = compact
        ? 16
        : (wideBoxes
            ? (largeText ? 34 : 30)
            : (largeText ? 28 : 23));
    final double boxGap = compact ? 3 : (wideBoxes ? 8 : 6);

    return Material(
      color: isComplete
          ? primary.withValues(alpha: isDark ? 0.14 : 0.06)
          : cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(compact ? 4 : 10),
        side: BorderSide(
          color: isComplete ? primary : borderColor,
          width: isComplete ? 1.5 : 1.15,
        ),
      ),
      child: InkWell(
        onLongPress: onOpenDayActions,
        borderRadius: BorderRadius.circular(compact ? 4 : 10),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 5 : 10,
            vertical: compact ? 5 : 8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.only(bottom: 4),
                margin: const EdgeInsets.only(bottom: 5),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: isComplete ? primary : borderColor,
                      width: 1.0,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'Gün $dayNumber',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: titleFont,
                          fontWeight: FontWeight.w800,
                          color: isComplete ? primary : theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (hasNote)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Icon(
                              Icons.edit_note,
                              size: compact ? 12 : 16,
                              color: primary,
                            ),
                          ),
                        if (isComplete)
                          Icon(
                            Icons.check_circle,
                            size: compact ? 12 : 16,
                            color: primary,
                          )
                        else if (!compact)
                          InkWell(
                            onTap: onOpenDayActions,
                            borderRadius: BorderRadius.circular(6),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: Icon(
                                Icons.more_horiz,
                                size: 17,
                                color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              ...prayers.map((prayer) {
                return Padding(
                  padding: EdgeInsets.symmetric(vertical: compact ? 2 : (wideBoxes ? 3.5 : 2.5)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          compact ? prayer.label.substring(0, 3) : '${prayer.label}:',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: prayerFont,
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(slotCount, (slotIdx) {
                          final mark = marks[PrayerMark.composeKey(dayNumber, prayer, slotIdx)];
                          final isFilled = mark != null;
                          final fillColor = isFilled ? Color(mark.colorHex) : Colors.transparent;

                          return Padding(
                            padding: EdgeInsets.only(left: slotIdx == 0 ? 0 : boxGap),
                            child: Semantics(
                              label: 'Gün $dayNumber ${prayer.label} ${slotIdx + 1}. kutu',
                              checked: isFilled,
                              button: true,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => onToggleBox(prayer, slotIdx),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 120),
                                  width: boxSize,
                                  height: boxSize,
                                  decoration: BoxDecoration(
                                    color: isFilled
                                        ? fillColor
                                        : (isDark ? const Color(0xFF1E2228) : Colors.white),
                                    borderRadius: BorderRadius.circular(wideBoxes ? 5 : 2),
                                    border: Border.all(
                                      color: isFilled ? fillColor : borderColor,
                                      width: compact ? 1.3 : 1.9,
                                    ),
                                  ),
                                  child: isFilled && !compact
                                      ? Icon(
                                          Icons.check,
                                          size: wideBoxes ? 16 : 13,
                                          color: Colors.white,
                                        )
                                      : null,
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                );
              }),
              if (!compact) ...[
                const SizedBox(height: 4),
                Text(
                  '$filledSlots/$totalSlots vakit',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: largeText ? 11.5 : 10,
                    fontWeight: FontWeight.w700,
                    color: isComplete
                        ? primary
                        : theme.colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
