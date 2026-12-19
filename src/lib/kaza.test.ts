import test from 'node:test';
import assert from 'node:assert/strict';
import {
  applyPrayerDelta,
  buildDebtFromNetDays,
  calculateRecentAverage,
  calculateStreak,
  createSeedKazaState,
  estimateCompletionDays,
  estimateNetMissedDays,
  remainingFor,
  totalRemaining,
  undoLastPrayerAction,
} from './kaza';

test('estimateNetMissedDays excludes excused & travel days and never returns negative', () => {
  assert.equal(estimateNetMissedDays('2025-01-01', '2025-01-11', 2, 1), 7);
  assert.equal(estimateNetMissedDays('2025-01-11', '2025-01-01', 0, 0), 0);
  assert.equal(estimateNetMissedDays('2025-01-01', '2025-01-05', 10, 2), 0);
});

test('applyPrayerDelta clamps over-deduction and undoLastPrayerAction restores exact state', () => {
  const base = createSeedKazaState('2026-12-19');
  base.initial = buildDebtFromNetDays(5, ['sabah', 'ogle']);
  base.completed = { sabah: 3, ogle: 0, ikindi: 0, aksam: 0, yatsi: 0, vitir: 0 };
  base.marksByDate = {};
  base.undoStack = [];

  const next = applyPrayerDelta(base, { sabah: 10, ogle: 2 }, '2026-12-19', 'Test');
  assert.equal(remainingFor(next, 'sabah'), 0);
  assert.equal(remainingFor(next, 'ogle'), 3);
  assert.equal(totalRemaining(next), 3);
  assert.equal(next.marksByDate['2026-12-19'], 4);

  const undone = undoLastPrayerAction(next);
  assert.equal(remainingFor(undone, 'sabah'), 2);
  assert.equal(remainingFor(undone, 'ogle'), 5);
  assert.equal(undone.marksByDate['2026-12-19'], undefined);
});

test('calculateStreak keeps streak alive across freeze dates without inflating prayer count', () => {
  const result = calculateStreak(
    {
      '2026-12-19': 6,
      '2026-12-17': 6,
      '2026-12-16': 6,
    },
    ['2026-12-18'],
    '2026-12-19',
  );
  assert.equal(result.current, 3);
  assert.equal(result.longest, 3);
});

test('pace and ETA handle zero pace cleanly', () => {
  const avg = calculateRecentAverage({ '2026-12-19': 7, '2026-12-18': 7 }, '2026-12-19', 7);
  assert.equal(avg, 2);
  assert.equal(estimateCompletionDays(100, 0), null);
  assert.equal(estimateCompletionDays(100, 5), 20);
  assert.equal(estimateCompletionDays(0, 0), 0);
});
