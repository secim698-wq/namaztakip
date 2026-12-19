import { useState } from 'react';
import { Calculator, Minus, Plus, RotateCcw, X } from 'lucide-react';
import {
  PRAYER_TYPES,
  buildDebtFromNetDays,
  calculateRecentAverage,
  completionPercentage,
  estimateCompletionDays,
  estimateNetMissedDays,
  remainingFor,
  totalCompleted,
  totalInitial,
  totalRemaining,
  type KazaState,
  type PrayerCounts,
  type PrayerType,
} from '../lib/kaza';
import { PRAYER_LABELS, UI_TEXT, type Locale } from '../lib/i18n';

interface TodayViewProps {
  state: KazaState;
  todayKey: string;
  locale: Locale;
  onApplyDelta: (delta: Partial<PrayerCounts>, label: string) => void;
  onUndo: () => void;
  onReplaceInitialDebt: (
    nextInitial: PrayerCounts,
    assumptions: NonNullable<KazaState['calculationAssumptions']>,
  ) => void;
}

export function TodayView({
  state,
  todayKey,
  locale,
  onApplyDelta,
  onUndo,
  onReplaceInitialDebt,
}: TodayViewProps) {
  const t = UI_TEXT[locale];
  const labels = PRAYER_LABELS[locale];
  const [wizardOpen, setWizardOpen] = useState(false);
  const [startDate, setStartDate] = useState(state.calculationAssumptions?.startDate ?? '2024-01-01');
  const [endDate, setEndDate] = useState(state.calculationAssumptions?.endDate ?? todayKey);
  const [excusedDays, setExcusedDays] = useState(state.calculationAssumptions?.excusedDays ?? 0);
  const [travelDays, setTravelDays] = useState(state.calculationAssumptions?.travelDays ?? 0);
  const [selectedPrayers, setSelectedPrayers] = useState<PrayerType[]>([...PRAYER_TYPES]);

  const remTotal = totalRemaining(state);
  const doneTotal = totalCompleted(state.completed);
  const initTotal = totalInitial(state.initial);
  const pct = completionPercentage(state);
  const todayDone = state.marksByDate[todayKey] ?? 0;
  const pace14 = calculateRecentAverage(state.marksByDate, todayKey, 14);
  const estDays = estimateCompletionDays(remTotal, pace14);
  const netWizardDays = estimateNetMissedDays(startDate, endDate, excusedDays, travelDays);

  const toggleWizardPrayer = (p: PrayerType) => {
    setSelectedPrayers((prev) =>
      prev.includes(p) ? prev.filter((item) => item !== p) : [...prev, p],
    );
  };

  const handleBulk = (days: number, label: string) => {
    const delta: Partial<PrayerCounts> = {};
    for (const p of PRAYER_TYPES) delta[p] = days;
    onApplyDelta(delta, label);
  };

  const handleWizardSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (selectedPrayers.length === 0) return;
    const nextInitial = buildDebtFromNetDays(netWizardDays, selectedPrayers);
    onReplaceInitialDebt(nextInitial, {
      startDate,
      endDate,
      excusedDays,
      travelDays,
      netDays: netWizardDays,
    });
    setWizardOpen(false);
  };

  return (
    <div className="space-y-8">
      {/* Summary Header Band */}
      <section className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-6 lg:p-8">
        <div className="flex flex-col lg:flex-row lg:items-end justify-between gap-6">
          <div className="space-y-2">
            <p className="text-sm text-zinc-500 dark:text-zinc-400">{t.remainingTotal}</p>
            <h1 className="font-display text-4xl lg:text-5xl font-bold tracking-tight tabular-nums text-zinc-900 dark:text-zinc-50">
              {remTotal.toLocaleString(locale === 'tr' ? 'tr-TR' : 'en-US')}
            </h1>
            <p className="text-xs text-zinc-500 dark:text-zinc-400 tabular-nums">
              {t.completedTotal}: {doneTotal.toLocaleString(locale === 'tr' ? 'tr-TR' : 'en-US')} / {initTotal.toLocaleString(locale === 'tr' ? 'tr-TR' : 'en-US')}
              <span className="mx-2" aria-hidden="true">·</span>
              {t.completionRate}: %{pct}
            </p>
          </div>

          <div className="flex items-center gap-2 shrink-0">
            <button
              type="button"
              onClick={() => setWizardOpen(true)}
              className="min-h-[44px] px-3.5 sm:px-4 py-2 rounded-xl border border-zinc-200 dark:border-zinc-700 text-xs sm:text-sm font-medium text-zinc-800 dark:text-zinc-100 hover:bg-zinc-50 dark:hover:bg-zinc-800/70 transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0 cursor-pointer"
            >
              <Calculator className="w-4 h-4" />
              <span>{t.calcWizard}</span>
            </button>
            <button
              type="button"
              onClick={onUndo}
              disabled={state.undoStack.length === 0}
              className="min-h-[44px] px-3.5 sm:px-4 py-2 rounded-xl border border-zinc-200 dark:border-zinc-700 text-xs sm:text-sm font-medium text-zinc-800 dark:text-zinc-100 hover:bg-zinc-50 dark:hover:bg-zinc-800/70 disabled:opacity-40 disabled:cursor-not-allowed transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0 cursor-pointer"
            >
              <RotateCcw className="w-4 h-4" />
              <span>{t.undoLast}</span>
            </button>
          </div>
        </div>

        {/* Single-track progress bar */}
        <div className="mt-5 h-2 w-full rounded-full bg-zinc-100 dark:bg-zinc-800 overflow-hidden">
          <div
            className="h-full rounded-full bg-[var(--accent)] transition-all duration-200"
            style={{ width: `${Math.min(100, pct)}%` }}
          />
        </div>

        {/* Clean 2x2 mobile / 4-col desktop metrics row below progress */}
        <div className="mt-5 pt-4 border-t border-zinc-100 dark:border-zinc-800/80 grid grid-cols-2 sm:grid-cols-4 gap-4 sm:gap-5">
          <div>
            <p className="text-xs text-zinc-500 dark:text-zinc-400">{t.dailyGoal}</p>
            <p className="mt-0.5 text-lg sm:text-xl font-semibold tabular-nums text-zinc-900 dark:text-zinc-100">
              {todayDone} / {state.dailyGoal}
            </p>
          </div>
          <div>
            <p className="text-xs text-zinc-500 dark:text-zinc-400">{t.phaseGoal}</p>
            <p className="mt-0.5 text-lg sm:text-xl font-semibold tabular-nums text-zinc-900 dark:text-zinc-100">
              {Math.min(200, Math.floor(doneTotal / 6))} / 200
            </p>
          </div>
          <div>
            <p className="text-xs text-zinc-500 dark:text-zinc-400">
              {locale === 'tr' ? '14 Günlük Ortalama' : '14-Day Pace'}
            </p>
            <p className="mt-0.5 text-lg sm:text-xl font-semibold tabular-nums text-zinc-900 dark:text-zinc-100">
              {pace14} / {locale === 'tr' ? 'gün' : 'day'}
            </p>
          </div>
          <div>
            <p className="text-xs text-zinc-500 dark:text-zinc-400">{t.estimatedFinish}</p>
            <p className="mt-0.5 text-lg sm:text-xl font-semibold tabular-nums text-zinc-900 dark:text-zinc-100">
              {estDays === null ? t.noPaceYet : `${estDays.toLocaleString(locale === 'tr' ? 'tr-TR' : 'en-US')} ${t.daysLeft}`}
            </p>
            <p className="mt-0.5 text-[11px] text-zinc-500 dark:text-zinc-400">{t.estDisclaimer}</p>
          </div>
        </div>
      </section>

      {/* Bulk Quick Deductions */}
      <section className="flex flex-wrap items-center gap-2.5">
        <button
          type="button"
          onClick={() => handleBulk(1, locale === 'tr' ? '1 Günlük Toplu Düşüm' : '1-Day Bulk Deduction')}
          className="min-h-[44px] px-4 py-2 rounded-xl bg-[var(--accent)] text-white text-sm font-medium hover:opacity-90 active:scale-[0.98] transition whitespace-nowrap shrink-0 cursor-pointer"
        >
          {t.bulkDay}
        </button>
        <button
          type="button"
          onClick={() => handleBulk(7, locale === 'tr' ? '7 Günlük Toplu Düşüm' : '7-Day Bulk Deduction')}
          className="min-h-[44px] px-4 py-2 rounded-xl border border-zinc-200 dark:border-zinc-700 bg-white dark:bg-[#141A18] text-sm font-medium text-zinc-800 dark:text-zinc-100 hover:bg-zinc-50 dark:hover:bg-zinc-800/70 active:scale-[0.98] transition whitespace-nowrap shrink-0 cursor-pointer"
        >
          {t.bulkWeek}
        </button>
        <button
          type="button"
          onClick={() => handleBulk(30, locale === 'tr' ? '30 Günlük Toplu Düşüm' : '30-Day Bulk Deduction')}
          className="min-h-[44px] px-4 py-2 rounded-xl border border-zinc-200 dark:border-zinc-700 bg-white dark:bg-[#141A18] text-sm font-medium text-zinc-800 dark:text-zinc-100 hover:bg-zinc-50 dark:hover:bg-zinc-800/70 active:scale-[0.98] transition whitespace-nowrap shrink-0 cursor-pointer"
        >
          {t.bulkMonth}
        </button>
      </section>

      {/* Main Split: 6 Prayer Rows + Recent Activity */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
        <section className="lg:col-span-8 rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] divide-y divide-zinc-100 dark:divide-zinc-800/80">
          {PRAYER_TYPES.map((prayer) => {
            const rem = remainingFor(state, prayer);
            const init = state.initial[prayer];
            const done = state.completed[prayer];
            const rowPct = init > 0 ? Math.min(100, Math.round((done / init) * 100)) : 0;

            return (
              <div
                key={prayer}
                className="flex flex-col sm:flex-row sm:items-center justify-between gap-4 px-5 py-4"
              >
                <div className="min-w-0 flex-1 space-y-2">
                  <div className="flex items-baseline justify-between gap-4">
                    <h2 className="text-base font-semibold text-zinc-900 dark:text-zinc-100">
                      {labels[prayer]}
                    </h2>
                    <span className="text-sm font-medium tabular-nums text-zinc-600 dark:text-zinc-300">
                      {t.remaining}: {rem.toLocaleString(locale === 'tr' ? 'tr-TR' : 'en-US')}
                    </span>
                  </div>
                  <div className="h-1.5 w-full rounded-full bg-zinc-100 dark:bg-zinc-800 overflow-hidden">
                    <div
                      className="h-full rounded-full bg-[var(--accent)] transition-all duration-200"
                      style={{ width: `${rowPct}%` }}
                    />
                  </div>
                  <p className="text-xs text-zinc-500 dark:text-zinc-400 tabular-nums">
                    {done} / {init} · %{rowPct}
                  </p>
                </div>

                <div className="flex items-center gap-2 shrink-0">
                  <button
                    type="button"
                    aria-label={`${labels[prayer]} geri al`}
                    onClick={() => onApplyDelta({ [prayer]: -1 }, `${labels[prayer]} -1`)}
                    disabled={done <= 0}
                    className="min-h-[44px] min-w-[44px] rounded-xl border border-zinc-200 dark:border-zinc-700 flex items-center justify-center text-zinc-700 dark:text-zinc-200 hover:bg-zinc-50 dark:hover:bg-zinc-800 disabled:opacity-35 disabled:cursor-not-allowed cursor-pointer"
                  >
                    <Minus className="w-4 h-4" />
                  </button>
                  <button
                    type="button"
                    aria-label={`${labels[prayer]} +1 kaza tamamla`}
                    onClick={() => onApplyDelta({ [prayer]: 1 }, `${labels[prayer]} +1`)}
                    disabled={rem <= 0}
                    className="min-h-[44px] min-w-[48px] px-3 rounded-xl bg-[var(--accent)] text-white text-sm font-medium flex items-center justify-center gap-1 hover:opacity-90 disabled:opacity-35 disabled:cursor-not-allowed cursor-pointer"
                  >
                    <Plus className="w-4 h-4" />
                    <span className="tabular-nums">1</span>
                  </button>
                  <button
                    type="button"
                    aria-label={`${labels[prayer]} +5 kaza tamamla`}
                    onClick={() => onApplyDelta({ [prayer]: 5 }, `${labels[prayer]} +5`)}
                    disabled={rem <= 0}
                    className="min-h-[44px] px-3 rounded-xl border border-zinc-200 dark:border-zinc-700 text-sm font-medium tabular-nums text-zinc-800 dark:text-zinc-100 hover:bg-zinc-50 dark:hover:bg-zinc-800 disabled:opacity-35 disabled:cursor-not-allowed cursor-pointer"
                  >
                    +5
                  </button>
                </div>
              </div>
            );
          })}
        </section>

        <section className="lg:col-span-4 rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-5 space-y-4">
          <h2 className="font-display text-base font-semibold text-zinc-900 dark:text-zinc-100">
            {t.recentHistory}
          </h2>
          {state.history.length === 0 ? (
            <p className="text-sm text-zinc-500 dark:text-zinc-400">{t.noHistory}</p>
          ) : (
            <ul className="divide-y divide-zinc-100 dark:divide-zinc-800/80">
              {state.history.slice(0, 7).map((item) => (
                <li key={item.id} className="py-3 flex items-center justify-between gap-3">
                  <div className="min-w-0">
                    <p className="text-sm font-medium text-zinc-800 dark:text-zinc-100 truncate">
                      {item.label}
                    </p>
                    <p className="text-xs text-zinc-500 dark:text-zinc-400 tabular-nums">
                      {item.dateKey}
                    </p>
                  </div>
                </li>
              ))}
            </ul>
          )}
        </section>
      </div>

      {/* Debt Calculator Wizard Modal */}
      {wizardOpen && (
        <div
          className="fixed inset-0 z-50 bg-black/50 backdrop-blur-xs flex items-center justify-center p-4"
          role="dialog"
          aria-modal="true"
          aria-label={t.calcWizard}
        >
          <form
            onSubmit={handleWizardSubmit}
            className="w-full max-w-lg rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-6 space-y-5 shadow-xl"
          >
            <div className="flex items-center justify-between">
              <h2 className="font-display text-lg font-semibold text-zinc-900 dark:text-zinc-100">
                {t.calcWizard}
              </h2>
              <button
                type="button"
                aria-label="Kapat"
                onClick={() => setWizardOpen(false)}
                className="min-h-[40px] min-w-[40px] rounded-xl flex items-center justify-center text-zinc-500 hover:bg-zinc-100 dark:hover:bg-zinc-800 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <label className="block space-y-1.5 text-sm">
                <span className="text-zinc-600 dark:text-zinc-300">
                  {locale === 'tr' ? 'Başlangıç Tarihi' : 'Start Date'}
                </span>
                <input
                  type="date"
                  value={startDate}
                  onChange={(e) => setStartDate(e.target.value)}
                  className="w-full min-h-[44px] rounded-xl border border-zinc-200 dark:border-zinc-700 bg-transparent px-3 text-zinc-900 dark:text-zinc-100"
                />
              </label>
              <label className="block space-y-1.5 text-sm">
                <span className="text-zinc-600 dark:text-zinc-300">
                  {locale === 'tr' ? 'Bitiş Tarihi' : 'End Date'}
                </span>
                <input
                  type="date"
                  value={endDate}
                  onChange={(e) => setEndDate(e.target.value)}
                  className="w-full min-h-[44px] rounded-xl border border-zinc-200 dark:border-zinc-700 bg-transparent px-3 text-zinc-900 dark:text-zinc-100"
                />
              </label>
              <label className="block space-y-1.5 text-sm">
                <span className="text-zinc-600 dark:text-zinc-300">
                  {locale === 'tr' ? 'Mazeret Günleri' : 'Excused Days'}
                </span>
                <input
                  type="number"
                  min={0}
                  value={excusedDays}
                  onChange={(e) => setExcusedDays(Math.max(0, Number(e.target.value) || 0))}
                  className="w-full min-h-[44px] rounded-xl border border-zinc-200 dark:border-zinc-700 bg-transparent px-3 tabular-nums text-zinc-900 dark:text-zinc-100"
                />
              </label>
              <label className="block space-y-1.5 text-sm">
                <span className="text-zinc-600 dark:text-zinc-300">
                  {locale === 'tr' ? 'Seferilik Günleri' : 'Travel Days'}
                </span>
                <input
                  type="number"
                  min={0}
                  value={travelDays}
                  onChange={(e) => setTravelDays(Math.max(0, Number(e.target.value) || 0))}
                  className="w-full min-h-[44px] rounded-xl border border-zinc-200 dark:border-zinc-700 bg-transparent px-3 tabular-nums text-zinc-900 dark:text-zinc-100"
                />
              </label>
            </div>

            <div className="space-y-2">
              <p className="text-sm text-zinc-600 dark:text-zinc-300">
                {locale === 'tr' ? 'Dahil Edilecek Vakitler' : 'Included Prayers'}
              </p>
              <div className="grid grid-cols-3 gap-2">
                {PRAYER_TYPES.map((p) => {
                  const active = selectedPrayers.includes(p);
                  return (
                    <button
                      key={p}
                      type="button"
                      onClick={() => toggleWizardPrayer(p)}
                      className={`min-h-[44px] rounded-xl border text-sm font-medium transition-colors cursor-pointer ${
                        active
                          ? 'bg-[#135E4B] border-[#135E4B] text-white'
                          : 'border-zinc-200 dark:border-zinc-700 text-zinc-700 dark:text-zinc-300'
                      }`}
                    >
                      {labels[p]}
                    </button>
                  );
                })}
              </div>
            </div>

            <div className="rounded-xl bg-zinc-50 dark:bg-zinc-900/70 p-4 text-sm space-y-1">
              <p className="font-semibold tabular-nums text-zinc-900 dark:text-zinc-100">
                {locale === 'tr'
                  ? `Hesaplanan net gün: ${netWizardDays} · Toplam vakit: ${netWizardDays * selectedPrayers.length}`
                  : `Calculated net days: ${netWizardDays} · Total prayers: ${netWizardDays * selectedPrayers.length}`}
              </p>
              <p className="text-xs text-zinc-500 dark:text-zinc-400">
                {locale === 'tr'
                  ? 'Bu araç yalnızca matematiksel tahmin üretir; kesin fıkhi hüküm vermez.'
                  : 'This tool computes a mathematical estimate only and does not issue religious rulings.'}
              </p>
            </div>

            <div className="flex justify-end gap-2.5">
              <button
                type="button"
                onClick={() => setWizardOpen(false)}
                className="min-h-[44px] px-4 rounded-xl border border-zinc-200 dark:border-zinc-700 text-sm font-medium text-zinc-700 dark:text-zinc-200 cursor-pointer"
              >
                {locale === 'tr' ? 'Vazgeç' : 'Cancel'}
              </button>
              <button
                type="submit"
                disabled={selectedPrayers.length === 0}
                className="min-h-[44px] px-5 rounded-xl bg-[#135E4B] dark:bg-[#238068] text-white text-sm font-medium hover:opacity-90 disabled:opacity-40 cursor-pointer"
              >
                {locale === 'tr' ? 'Borç Planını Uygula' : 'Apply Plan'}
              </button>
            </div>
          </form>
        </div>
      )}
    </div>
  );
}
