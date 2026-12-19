export type PrayerType = 'sabah' | 'ogle' | 'ikindi' | 'aksam' | 'yatsi' | 'vitir';

export const PRAYER_TYPES: PrayerType[] = ['sabah', 'ogle', 'ikindi', 'aksam', 'yatsi', 'vitir'];

export interface PrayerCounts {
  sabah: number;
  ogle: number;
  ikindi: number;
  aksam: number;
  yatsi: number;
  vitir: number;
}

export interface KazaHistoryEntry {
  id: string;
  dateKey: string; // YYYY-MM-DD local
  delta: Partial<PrayerCounts>;
  label: string;
  timestampUtc: number;
}

export interface DayNote {
  id: string;
  dateKey: string;
  body: string;
  tags: string[];
  favorite: boolean;
  includeInPdf: boolean;
  updatedAtUtc: number;
}

export interface KazaState {
  initial: PrayerCounts;
  completed: PrayerCounts;
  dailyGoal: number;
  marksByDate: Record<string, number>;
  freezeDates: string[];
  availableFreezes: number;
  notes: DayNote[];
  history: KazaHistoryEntry[];
  undoStack: Array<{ delta: Partial<PrayerCounts>; dateKey: string; markDelta: number }>;
  calculationAssumptions?: {
    startDate: string;
    endDate: string;
    excusedDays: number;
    travelDays: number;
    netDays: number;
  };
}

export function zeroCounts(): PrayerCounts {
  return { sabah: 0, ogle: 0, ikindi: 0, aksam: 0, yatsi: 0, vitir: 0 };
}

export function toLocalDateKey(date: Date = new Date()): string {
  const y = String(date.getFullYear()).padStart(4, '0');
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function parseDateKeyToDayNumber(dateKey: string): number {
  const [y, m, d] = dateKey.split('-').map(Number);
  return Math.floor(Date.UTC(y, (m || 1) - 1, d || 1) / 86_400_000);
}

export function dayNumberToDateKey(dayNum: number): string {
  const dt = new Date(dayNum * 86_400_000);
  const y = String(dt.getUTCFullYear()).padStart(4, '0');
  const m = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const d = String(dt.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function remainingFor(state: Pick<KazaState, 'initial' | 'completed'>, prayer: PrayerType): number {
  return Math.max(0, state.initial[prayer] - state.completed[prayer]);
}

export function totalInitial(counts: PrayerCounts): number {
  return PRAYER_TYPES.reduce((sum, p) => sum + counts[p], 0);
}

export function totalCompleted(counts: PrayerCounts): number {
  return PRAYER_TYPES.reduce((sum, p) => sum + counts[p], 0);
}

export function totalRemaining(state: Pick<KazaState, 'initial' | 'completed'>): number {
  return PRAYER_TYPES.reduce((sum, p) => sum + remainingFor(state, p), 0);
}

export function completionPercentage(state: Pick<KazaState, 'initial' | 'completed'>): number {
  const init = totalInitial(state.initial);
  if (init <= 0) return 0;
  return Math.min(100, Math.round((totalCompleted(state.completed) / init) * 1000) / 10);
}

/**
 * Computes net missed days between start and end date excluding excused & travel days.
 * Never produces negative counts. Assumptions are always displayed to the user.
 */
export function estimateNetMissedDays(
  startDate: string,
  endDate: string,
  excusedDays = 0,
  travelDays = 0,
): number {
  const startDay = parseDateKeyToDayNumber(startDate);
  const endDay = parseDateKeyToDayNumber(endDate);
  if (!Number.isFinite(startDay) || !Number.isFinite(endDay) || endDay <= startDay) {
    return 0;
  }
  const safeExcused = Math.max(0, Math.floor(excusedDays));
  const safeTravel = Math.max(0, Math.floor(travelDays));
  return Math.max(0, endDay - startDay - safeExcused - safeTravel);
}

export function buildDebtFromNetDays(netDays: number, included: PrayerType[]): PrayerCounts {
  const counts = zeroCounts();
  const safeDays = Math.max(0, Math.floor(netDays));
  for (const p of included) {
    counts[p] = safeDays;
  }
  return counts;
}

/**
 * Applies a prayer completion delta with strict [0, initial] bounds and records undo snapshot.
 */
export function applyPrayerDelta(
  state: KazaState,
  requestedDelta: Partial<PrayerCounts>,
  dateKey: string,
  label: string,
  nowUtc = Date.now(),
): KazaState {
  const nextCompleted: PrayerCounts = { ...state.completed };
  const actualDelta: Partial<PrayerCounts> = {};
  let markDelta = 0;

  for (const p of PRAYER_TYPES) {
    const req = requestedDelta[p];
    if (!req) continue;
    const clamped = Math.max(0, Math.min(state.initial[p], nextCompleted[p] + req));
    const diff = clamped - nextCompleted[p];
    if (diff !== 0) {
      nextCompleted[p] = clamped;
      actualDelta[p] = diff;
      markDelta += diff;
    }
  }

  if (markDelta === 0) return state;

  const nextMarks = { ...state.marksByDate };
  nextMarks[dateKey] = Math.max(0, (nextMarks[dateKey] ?? 0) + markDelta);
  if (nextMarks[dateKey] === 0) {
    delete nextMarks[dateKey];
  }

  const entry: KazaHistoryEntry = {
    id: `act_${nowUtc}_${Math.random().toString(36).slice(2, 7)}`,
    dateKey,
    delta: actualDelta,
    label,
    timestampUtc: nowUtc,
  };

  return {
    ...state,
    completed: nextCompleted,
    marksByDate: nextMarks,
    history: [entry, ...state.history].slice(0, 40),
    undoStack: [{ delta: actualDelta, dateKey, markDelta }, ...state.undoStack].slice(0, 25),
  };
}

export function undoLastPrayerAction(state: KazaState): KazaState {
  if (state.undoStack.length === 0) return state;
  const [last, ...restUndo] = state.undoStack;
  const nextCompleted: PrayerCounts = { ...state.completed };

  for (const p of PRAYER_TYPES) {
    const d = last.delta[p];
    if (!d) continue;
    nextCompleted[p] = Math.max(0, Math.min(state.initial[p], nextCompleted[p] - d));
  }

  const nextMarks = { ...state.marksByDate };
  nextMarks[last.dateKey] = Math.max(0, (nextMarks[last.dateKey] ?? 0) - last.markDelta);
  if (nextMarks[last.dateKey] === 0) {
    delete nextMarks[last.dateKey];
  }

  return {
    ...state,
    completed: nextCompleted,
    marksByDate: nextMarks,
    history: state.history.slice(1),
    undoStack: restUndo,
  };
}

/**
 * Deterministic streak calculation using UTC day integers (immune to DST shifts).
 * A freeze date keeps the streak alive without incrementing completed prayers.
 */
export function calculateStreak(
  marksByDate: Record<string, number>,
  freezeDates: string[],
  todayKey: string,
): { current: number; longest: number } {
  const freezeSet = new Set(freezeDates);
  const activeDay = (key: string) => (marksByDate[key] ?? 0) > 0 || freezeSet.has(key);

  const todayNum = parseDateKeyToDayNumber(todayKey);
  let cursor = activeDay(todayKey) ? todayNum : todayNum - 1;
  let current = 0;
  while (activeDay(dayNumberToDateKey(cursor))) {
    if ((marksByDate[dayNumberToDateKey(cursor)] ?? 0) > 0) {
      current += 1;
    }
    cursor -= 1;
  }

  const allKeys = [...Object.keys(marksByDate).filter((k) => marksByDate[k] > 0), ...freezeDates];
  const uniqueDays = Array.from(new Set(allKeys.map(parseDateKeyToDayNumber))).sort((a, b) => a - b);
  let longest = 0;
  let run = 0;
  let prev: number | null = null;
  for (const d of uniqueDays) {
    const key = dayNumberToDateKey(d);
    const isCompleted = (marksByDate[key] ?? 0) > 0;
    if (prev !== null && d === prev + 1) {
      if (isCompleted) run += 1;
    } else {
      run = isCompleted ? 1 : 0;
    }
    if (run > longest) longest = run;
    prev = d;
  }
  return { current, longest };
}

export function calculateRecentAverage(
  marksByDate: Record<string, number>,
  todayKey: string,
  windowDays: number,
): number {
  const todayNum = parseDateKeyToDayNumber(todayKey);
  let total = 0;
  for (let i = 0; i < windowDays; i++) {
    total += marksByDate[dayNumberToDateKey(todayNum - i)] ?? 0;
  }
  return Math.round((total / Math.max(1, windowDays)) * 10) / 10;
}

export function estimateCompletionDays(remaining: number, pacePerDay: number): number | null {
  if (remaining <= 0) return 0;
  if (!Number.isFinite(pacePerDay) || pacePerDay <= 0) return null;
  return Math.ceil(remaining / pacePerDay);
}

export interface SpecialIslamicDay {
  id: string;
  gregorianDate: string;
  hijriLabel: string;
  nameTr: string;
  nameEn: string;
  noteTr: string;
  noteEn: string;
}

// Reference upcoming Islamic dates (users can verify exact regional crescent sighting).
export const SPECIAL_ISLAMIC_DAYS: SpecialIslamicDay[] = [
  {
    id: 'regaip_2026',
    gregorianDate: '2026-12-10',
    hijriLabel: '1 Receb 1448',
    nameTr: 'Regaip Kandili',
    nameEn: 'Laylat al-Raghaib',
    noteTr: 'Üç ayların başlangıcı için dua ve niyet notu.',
    noteEn: 'Reflection and prayer note marking the start of the three sacred months.',
  },
  {
    id: 'mirac_2027',
    gregorianDate: '2027-01-05',
    hijriLabel: '26 Receb 1448',
    nameTr: 'Miraç Kandili',
    nameEn: 'Isra and Miraj',
    noteTr: 'Beş vakit namazın farz kılındığı geceyi hatırlama.',
    noteEn: 'Commemorating the night the five daily prayers were prescribed.',
  },
  {
    id: 'berat_2027',
    gregorianDate: '2027-01-23',
    hijriLabel: '14 Şaban 1448',
    nameTr: 'Berat Kandili',
    nameEn: 'Laylat al-Baraat',
    noteTr: 'Tövbe, istiğfar ve geçmiş kaza borçlarını gözden geçirme.',
    noteEn: 'Night of forgiveness and reviewing personal prayer goals.',
  },
  {
    id: 'ramazan_2027',
    gregorianDate: '2027-02-08',
    hijriLabel: '1 Ramazan 1448',
    nameTr: 'Ramazan Başlangıcı',
    nameEn: 'Start of Ramadan',
    noteTr: 'Günlük kaza hedefini Ramazan düzenine göre planlayın.',
    noteEn: 'Adjust your daily qaza target to match your Ramadan schedule.',
  },
  {
    id: 'kadir_2027',
    gregorianDate: '2027-03-05',
    hijriLabel: '26 Ramazan 1448',
    nameTr: 'Kadir Gecesi',
    nameEn: 'Laylat al-Qadr',
    noteTr: 'Özel dua ve teşvik mesajları paylaşılabilir.',
    noteEn: 'Night of decree; optional dua sharing with paired device.',
  },
  {
    id: 'ramazan_bayram_2027',
    gregorianDate: '2027-03-09',
    hijriLabel: '1 Şevval 1448',
    nameTr: 'Ramazan Bayramı',
    nameEn: 'Eid al-Fitr',
    noteTr: 'Tarih bölgesel hilal gözlemine göre 1 gün farklılık gösterebilir.',
    noteEn: 'Date may vary by ±1 day depending on regional crescent sighting.',
  },
  {
    id: 'kurban_bayram_2027',
    gregorianDate: '2027-05-16',
    hijriLabel: '10 Zilhicce 1448',
    nameTr: 'Kurban Bayramı',
    nameEn: 'Eid al-Adha',
    noteTr: 'Tarih bölgesel hilal gözlemine göre 1 gün farklılık gösterebilir.',
    noteEn: 'Date may vary by ±1 day depending on regional crescent sighting.',
  },
];

export function createSeedKazaState(todayKey: string = toLocalDateKey()): KazaState {
  const todayNum = parseDateKeyToDayNumber(todayKey);
  const marks: Record<string, number> = {};
  // Deterministic realistic 56-day history
  const pattern = [6, 6, 0, 12, 6, 6, 6, 3, 6, 6, 12, 0, 6, 6];
  for (let i = 1; i <= 56; i++) {
    const val = pattern[i % pattern.length];
    if (val > 0) {
      marks[dayNumberToDateKey(todayNum - i)] = val;
    }
  }
  marks[todayKey] = 6;

  return {
    initial: { sabah: 730, ogle: 730, ikindi: 730, aksam: 730, yatsi: 730, vitir: 730 },
    completed: { sabah: 94, ogle: 88, ikindi: 82, aksam: 91, yatsi: 79, vitir: 74 },
    dailyGoal: 6,
    marksByDate: marks,
    freezeDates: [dayNumberToDateKey(todayNum - 2), dayNumberToDateKey(todayNum - 12)],
    availableFreezes: 3,
    notes: [
      {
        id: 'note_1',
        dateKey: todayKey,
        body: 'Sabah ve akşam namazlarından sonra birer vakit kaza kılmak düzeni korumayı kolaylaştırıyor.',
        tags: ['düzen', 'dua'],
        favorite: true,
        includeInPdf: true,
        updatedAtUtc: Date.now() - 3_600_000,
      },
      {
        id: 'note_2',
        dateKey: dayNumberToDateKey(todayNum - 5),
        body: 'Haftalık hedefi tamamladım. Allah kabul etsin.',
        tags: ['hedef'],
        favorite: false,
        includeInPdf: true,
        updatedAtUtc: Date.now() - 5 * 86_400_000,
      },
    ],
    history: [
      {
        id: 'act_seed_1',
        dateKey: todayKey,
        delta: { sabah: 1, ogle: 1, ikindi: 1, aksam: 1, yatsi: 1, vitir: 1 },
        label: '1 Günlük Toplu Düşüm',
        timestampUtc: Date.now() - 2_400_000,
      },
    ],
    undoStack: [],
    calculationAssumptions: {
      startDate: '2024-01-01',
      endDate: '2026-01-01',
      excusedDays: 0,
      travelDays: 0,
      netDays: 730,
    },
  };
}
