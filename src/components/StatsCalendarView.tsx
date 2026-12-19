import { useMemo, useState } from 'react';
import { Calendar, Search, Snowflake, Star, Trash2 } from 'lucide-react';
import {
  PRAYER_TYPES,
  SPECIAL_ISLAMIC_DAYS,
  calculateStreak,
  dayNumberToDateKey,
  parseDateKeyToDayNumber,
  remainingFor,
  type DayNote,
  type KazaState,
} from '../lib/kaza';
import { PRAYER_LABELS, UI_TEXT, type Locale } from '../lib/i18n';

interface StatsCalendarViewProps {
  state: KazaState;
  todayKey: string;
  locale: Locale;
  onUseFreezeToday: () => void;
  onAddNote: (body: string, tags: string[], includeInPdf: boolean) => void;
  onToggleNotePdf: (id: string) => void;
  onToggleNoteFavorite: (id: string) => void;
  onDeleteNote: (id: string) => void;
}

export function StatsCalendarView({
  state,
  todayKey,
  locale,
  onUseFreezeToday,
  onAddNote,
  onToggleNotePdf,
  onToggleNoteFavorite,
  onDeleteNote,
}: StatsCalendarViewProps) {
  const t = UI_TEXT[locale];
  const labels = PRAYER_LABELS[locale];
  const [noteInput, setNoteInput] = useState('');
  const [noteTag, setNoteTag] = useState('');
  const [includePdf, setIncludePdf] = useState(true);
  const [searchQuery, setSearchQuery] = useState('');

  const streak = useMemo(
    () => calculateStreak(state.marksByDate, state.freezeDates, todayKey),
    [state.marksByDate, state.freezeDates, todayKey],
  );
  const isTodayFrozen = state.freezeDates.includes(todayKey);

  const heatmapDays = useMemo(() => {
    const todayNum = parseDateKeyToDayNumber(todayKey);
    const items = [];
    for (let offset = 83; offset >= 0; offset--) {
      const key = dayNumberToDateKey(todayNum - offset);
      items.push({
        key,
        count: state.marksByDate[key] ?? 0,
        frozen: state.freezeDates.includes(key),
      });
    }
    return items;
  }, [state.marksByDate, state.freezeDates, todayKey]);

  const filteredNotes = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    if (!q) return state.notes;
    return state.notes.filter(
      (n) =>
        n.body.toLowerCase().includes(q) ||
        n.tags.some((tag) => tag.toLowerCase().includes(q)) ||
        n.dateKey.includes(q),
    );
  }, [state.notes, searchQuery]);

  const handleNoteSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const cleaned = noteInput.trim();
    if (!cleaned) return;
    const tags = noteTag
      .split(',')
      .map((s) => s.trim())
      .filter(Boolean);
    onAddNote(cleaned, tags, includePdf);
    setNoteInput('');
    setNoteTag('');
  };

  return (
    <div className="space-y-8">
      {/* Streak & Freeze Metrics */}
      <section className="grid grid-cols-1 sm:grid-cols-3 gap-4">
        <div className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-5">
          <p className="text-xs text-zinc-500 dark:text-zinc-400">{t.streakCurrent}</p>
          <p className="mt-1 font-display text-3xl font-bold tabular-nums text-zinc-900 dark:text-zinc-50">
            {streak.current} <span className="text-sm font-normal text-zinc-500">{t.daysLeft}</span>
          </p>
        </div>
        <div className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-5">
          <p className="text-xs text-zinc-500 dark:text-zinc-400">{t.streakLongest}</p>
          <p className="mt-1 font-display text-3xl font-bold tabular-nums text-zinc-900 dark:text-zinc-50">
            {streak.longest} <span className="text-sm font-normal text-zinc-500">{t.daysLeft}</span>
          </p>
        </div>
        <div className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-5 flex items-center justify-between gap-3">
          <div>
            <p className="text-xs text-zinc-500 dark:text-zinc-400">{t.freezesLeft}</p>
            <p className="mt-1 font-display text-3xl font-bold tabular-nums text-zinc-900 dark:text-zinc-50">
              {state.availableFreezes}
            </p>
          </div>
          <button
            type="button"
            onClick={onUseFreezeToday}
            disabled={isTodayFrozen || state.availableFreezes <= 0}
            className="min-h-[44px] px-3.5 rounded-xl border border-zinc-200 dark:border-zinc-700 text-xs font-medium text-zinc-800 dark:text-zinc-100 hover:bg-zinc-50 dark:hover:bg-zinc-800 disabled:opacity-40 disabled:cursor-not-allowed flex items-center gap-1.5 whitespace-nowrap cursor-pointer"
          >
            <Snowflake className="w-4 h-4" />
            <span>{isTodayFrozen ? t.freezeApplied.split(' ')[0] : t.useFreeze}</span>
          </button>
        </div>
      </section>

      {/* HeatmapCalendarCard */}
      <section className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-6 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <h2 className="font-display text-lg font-semibold text-zinc-900 dark:text-zinc-100">
            {t.heatmapTitle}
          </h2>
          <p className="text-xs text-zinc-500 dark:text-zinc-400">
            {locale === 'tr' ? 'Boş · Az · Hedef · Dondurma' : 'Empty · Partial · Goal · Freeze'}
          </p>
        </div>
        <div className="grid grid-cols-12 sm:grid-cols-14 gap-1.5" role="grid" aria-label={t.heatmapTitle}>
          {heatmapDays.map((day) => {
            let tone = 'bg-zinc-100 dark:bg-zinc-800/80';
            if (day.frozen && day.count === 0) {
              tone = 'bg-sky-200 dark:bg-sky-900/70';
            } else if (day.count >= 12) {
              tone = 'bg-[#135E4B] dark:bg-[#34A88B]';
            } else if (day.count >= 6) {
              tone = 'bg-[#1E8268] dark:bg-[#238068]';
            } else if (day.count > 0) {
              tone = 'bg-[#9BC9BC] dark:bg-[#1B4D41]';
            }
            return (
              <div
                key={day.key}
                title={`${day.key}: ${day.count}${day.frozen ? ' (Freeze)' : ''}`}
                className={`aspect-square rounded-md ${tone}`}
              />
            );
          })}
        </div>
      </section>

      {/* Remaining breakdown & Special Islamic Days */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
        <section className="lg:col-span-5 rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-6 space-y-4">
          <h2 className="font-display text-base font-semibold text-zinc-900 dark:text-zinc-100">
            {locale === 'tr' ? 'Vakit Bazlı Kalan Dağılımı' : 'Remaining by Prayer'}
          </h2>
          <div className="space-y-3.5">
            {PRAYER_TYPES.map((p) => {
              const rem = remainingFor(state, p);
              const init = Math.max(1, state.initial[p]);
              const pct = Math.min(100, Math.round((rem / init) * 100));
              return (
                <div key={p} className="space-y-1">
                  <div className="flex justify-between text-sm">
                    <span className="text-zinc-700 dark:text-zinc-300">{labels[p]}</span>
                    <span className="tabular-nums font-medium text-zinc-900 dark:text-zinc-100">
                      {rem}
                    </span>
                  </div>
                  <div className="h-2 w-full rounded-full bg-zinc-100 dark:bg-zinc-800 overflow-hidden">
                    <div
                      className="h-full rounded-full bg-zinc-700 dark:bg-zinc-300"
                      style={{ width: `${pct}%` }}
                    />
                  </div>
                </div>
              );
            })}
          </div>
        </section>

        <section className="lg:col-span-7 rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-6 space-y-4">
          <div className="space-y-1">
            <h2 className="font-display text-base font-semibold text-zinc-900 dark:text-zinc-100 flex items-center gap-2">
              <Calendar className="w-4 h-4 text-[#135E4B] dark:text-[#34A88B]" />
              <span>{t.islamicDaysTitle}</span>
            </h2>
            <p className="text-xs text-zinc-500 dark:text-zinc-400">{t.hijriNote}</p>
          </div>
          <ul className="divide-y divide-zinc-100 dark:divide-zinc-800/80">
            {SPECIAL_ISLAMIC_DAYS.map((day) => (
              <li key={day.id} className="py-3 flex flex-col sm:flex-row sm:items-center justify-between gap-1">
                <div>
                  <p className="text-sm font-medium text-zinc-900 dark:text-zinc-100">
                    {locale === 'tr' ? day.nameTr : day.nameEn}
                  </p>
                  <p className="text-xs text-zinc-500 dark:text-zinc-400">
                    {locale === 'tr' ? day.noteTr : day.noteEn}
                  </p>
                </div>
                <div className="text-xs tabular-nums text-zinc-600 dark:text-zinc-300 shrink-0">
                  {day.gregorianDate} · {day.hijriLabel}
                </div>
              </li>
            ))}
          </ul>
        </section>
      </div>

      {/* Personal Day Notes */}
      <section className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-6 space-y-5">
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
          <h2 className="font-display text-lg font-semibold text-zinc-900 dark:text-zinc-100">
            {t.notesTitle}
          </h2>
          <label className="relative flex items-center">
            <Search className="w-4 h-4 text-zinc-400 absolute left-3 pointer-events-none" />
            <input
              type="text"
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder={t.searchNotes}
              className="min-h-[40px] pl-9 pr-3 rounded-xl border border-zinc-200 dark:border-zinc-700 bg-transparent text-sm text-zinc-900 dark:text-zinc-100"
            />
          </label>
        </div>

        <form onSubmit={handleNoteSubmit} className="space-y-3">
          <textarea
            value={noteInput}
            onChange={(e) => setNoteInput(e.target.value)}
            placeholder={t.notePlaceholder}
            rows={2}
            className="w-full rounded-xl border border-zinc-200 dark:border-zinc-700 bg-transparent p-3 text-sm text-zinc-900 dark:text-zinc-100"
          />
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex flex-wrap items-center gap-3">
              <input
                type="text"
                value={noteTag}
                onChange={(e) => setNoteTag(e.target.value)}
                placeholder={locale === 'tr' ? 'Etiket (ör: dua, hedef)' : 'Tags (comma separated)'}
                className="min-h-[40px] px-3 rounded-xl border border-zinc-200 dark:border-zinc-700 bg-transparent text-sm text-zinc-900 dark:text-zinc-100"
              />
              <label className="flex items-center gap-2 text-xs text-zinc-600 dark:text-zinc-300 cursor-pointer">
                <input
                  type="checkbox"
                  checked={includePdf}
                  onChange={(e) => setIncludePdf(e.target.checked)}
                />
                <span>{t.includePdf}</span>
              </label>
            </div>
            <button
              type="submit"
              className="min-h-[44px] px-4 rounded-xl bg-[#135E4B] dark:bg-[#238068] text-white text-sm font-medium hover:opacity-90 cursor-pointer"
            >
              {t.addNote}
            </button>
          </div>
        </form>

        <ul className="divide-y divide-zinc-100 dark:divide-zinc-800/80">
          {filteredNotes.map((note: DayNote) => (
            <li key={note.id} className="py-3.5 flex items-start justify-between gap-4">
              <div className="space-y-1 min-w-0">
                <p className="text-sm text-zinc-900 dark:text-zinc-100">{note.body}</p>
                <p className="text-xs text-zinc-500 dark:text-zinc-400 tabular-nums">
                  {note.dateKey}
                  {note.tags.length > 0 && ` · ${note.tags.join(', ')}`}
                  {note.includeInPdf && ` · PDF`}
                </p>
              </div>
              <div className="flex items-center gap-1 shrink-0">
                <button
                  type="button"
                  aria-label="Favori"
                  onClick={() => onToggleNoteFavorite(note.id)}
                  className={`min-h-[40px] min-w-[40px] rounded-xl flex items-center justify-center hover:bg-zinc-100 dark:hover:bg-zinc-800 cursor-pointer ${
                    note.favorite ? 'text-amber-500' : 'text-zinc-400'
                  }`}
                >
                  <Star className="w-4 h-4" />
                </button>
                <button
                  type="button"
                  aria-label="PDF tercihi"
                  onClick={() => onToggleNotePdf(note.id)}
                  className="min-h-[40px] px-2 rounded-xl text-xs text-zinc-500 hover:bg-zinc-100 dark:hover:bg-zinc-800 cursor-pointer"
                >
                  PDF
                </button>
                <button
                  type="button"
                  aria-label="Notu sil"
                  onClick={() => onDeleteNote(note.id)}
                  className="min-h-[40px] min-w-[40px] rounded-xl flex items-center justify-center text-zinc-400 hover:text-red-600 hover:bg-zinc-100 dark:hover:bg-zinc-800 cursor-pointer"
                >
                  <Trash2 className="w-4 h-4" />
                </button>
              </div>
            </li>
          ))}
        </ul>
      </section>
    </div>
  );
}
