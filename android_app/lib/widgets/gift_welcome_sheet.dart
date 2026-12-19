import 'package:flutter/material.dart';
import '../models/kaza_models.dart';

class GiftWelcomeSheet extends StatelessWidget {
  const GiftWelcomeSheet({
    super.key,
    required this.settings,
    required this.onStart,
  });

  final DebtSettings settings;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final owner = settings.ownerName.trim().isEmpty ? 'Nazdar' : settings.ownerName.trim();
    final sender = settings.senderName.trim();
    final dedication = settings.dedicationMessage.trim().isEmpty
        ? '$owner için hazırlandı. Her adımında yanında olmak dileğiyle, Allah kabul etsin.'
        : settings.dedicationMessage.trim();

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
                border: Border.all(color: primary.withValues(alpha: 0.35), width: 1.2),
              ),
              child: Icon(Icons.auto_awesome, color: primary, size: 28),
            ),
            const SizedBox(height: 18),
            Text(
              '$owner için Özel Hediye',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: primary,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Kaza Namazı Takip Defteri · ${settings.totalDebtDays} Günlük Plan',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
              ),
            ),
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: primary.withValues(alpha: 0.2)),
              ),
              child: Column(
                children: [
                  Text(
                    dedication,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.55,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (sender.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      '— $sender',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: primary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Tüm kayıtlar yalnızca bu telefonda güvenle saklanır. İnternet gerekmez.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onStart,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Bismillah, Başla',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
