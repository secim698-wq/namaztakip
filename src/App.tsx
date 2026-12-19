import { useEffect, useState } from 'react';
import { BarChart3, CheckSquare, Lock, MessageSquare } from 'lucide-react';
import {
  applyPrayerDelta,
  createSeedKazaState,
  toLocalDateKey,
  totalCompleted,
  totalRemaining,
  undoLastPrayerAction,
  type KazaState,
  type PrayerCounts,
} from './lib/kaza';
import { generateSecureHex, hashPinWithSalt } from './lib/crypto';
import { UI_TEXT, type Locale } from './lib/i18n';
import { TodayView } from './components/TodayView';
import { StatsCalendarView } from './components/StatsCalendarView';
import { MessagesView } from './components/MessagesView';
import { PrivacyBackupView } from './components/PrivacyBackupView';
import { DecoyScreen, LockScreen } from './components/LockAndDecoy';

type TabKey = 'today' | 'stats' | 'messages' | 'privacy';

const STORAGE_KEY = 'kaza_namazi_takip_state_v3';
const PREFS_KEY = 'kaza_namazi_takip_prefs_v3';

interface StoredPrefs {
  darkMode: boolean;
  accent: 'emerald' | 'rose';
  locale: Locale;
  pinSalt?: string;
  pinHash?: string;
}

function loadInitialState(todayKey: string): KazaState {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (raw) {
      const parsed = JSON.parse(raw) as KazaState;
      if (parsed?.initial && parsed?.completed && parsed?.marksByDate) {
        return parsed;
      }
    }
  } catch {
    // Fallback to deterministic seed
  }
  return createSeedKazaState(todayKey);
}

function loadInitialPrefs(): StoredPrefs {
  try {
    const raw = localStorage.getItem(PREFS_KEY);
    if (raw) {
      const parsed = JSON.parse(raw) as StoredPrefs;
      return {
        darkMode: Boolean(parsed.darkMode),
        accent: parsed.accent === 'rose' ? 'rose' : 'emerald',
        locale: parsed.locale === 'en' ? 'en' : 'tr',
        pinSalt: parsed.pinSalt,
        pinHash: parsed.pinHash,
      };
    }
  } catch {
    // Default light emerald Turkish
  }
  return { darkMode: false, accent: 'emerald', locale: 'tr' };
}

export default function App() {
  const todayKey = toLocalDateKey();
  const [state, setState] = useState<KazaState>(() => loadInitialState(todayKey));
  const [prefs, setPrefs] = useState<StoredPrefs>(() => loadInitialPrefs());
  const [activeTab, setActiveTab] = useState<TabKey>('today');
  const [locked, setLocked] = useState(false);
  const [decoy, setDecoy] = useState(false);

  const t = UI_TEXT[prefs.locale];
  const isRose = prefs.accent === 'rose';

  useEffect(() => {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
    } catch {
      // Ignore quota errors
    }
  }, [state]);

  useEffect(() => {
    try {
      localStorage.setItem(PREFS_KEY, JSON.stringify(prefs));
    } catch {
      // Ignore quota errors
    }
    document.documentElement.classList.toggle('dark', prefs.darkMode);
    document.documentElement.dataset.accent = prefs.accent;
  }, [prefs]);

  const handleApplyDelta = (delta: Partial<PrayerCounts>, label: string) => {
    setState((prev) => applyPrayerDelta(prev, delta, todayKey, label));
  };

  const handleUndo = () => {
    setState((prev) => undoLastPrayerAction(prev));
  };

  const handleReplaceInitialDebt = (
    nextInitial: PrayerCounts,
    assumptions: NonNullable<KazaState['calculationAssumptions']>,
  ) => {
    setState((prev) => ({
      ...prev,
      initial: nextInitial,
      completed: {
        sabah: Math.min(prev.completed.sabah, nextInitial.sabah),
        ogle: Math.min(prev.completed.ogle, nextInitial.ogle),
        ikindi: Math.min(prev.completed.ikindi, nextInitial.ikindi),
        aksam: Math.min(prev.completed.aksam, nextInitial.aksam),
        yatsi: Math.min(prev.completed.yatsi, nextInitial.yatsi),
        vitir: Math.min(prev.completed.vitir, nextInitial.vitir),
      },
      calculationAssumptions: assumptions,
    }));
  };

  const handleUseFreezeToday = () => {
    setState((prev) => {
      if (prev.availableFreezes <= 0 || prev.freezeDates.includes(todayKey)) return prev;
      return {
        ...prev,
        freezeDates: [...prev.freezeDates, todayKey],
        availableFreezes: prev.availableFreezes - 1,
      };
    });
  };

  const handleAddNote = (body: string, tags: string[], includeInPdf: boolean) => {
    setState((prev) => ({
      ...prev,
      notes: [
        {
          id: `note_${Date.now()}`,
          dateKey: todayKey,
          body,
          tags,
          favorite: false,
          includeInPdf,
          updatedAtUtc: Date.now(),
        },
        ...prev.notes,
      ],
    }));
  };

  const handleToggleNotePdf = (id: string) => {
    setState((prev) => ({
      ...prev,
      notes: prev.notes.map((n) => (n.id === id ? { ...n, includeInPdf: !n.includeInPdf } : n)),
    }));
  };

  const handleToggleNoteFavorite = (id: string) => {
    setState((prev) => ({
      ...prev,
      notes: prev.notes.map((n) => (n.id === id ? { ...n, favorite: !n.favorite } : n)),
    }));
  };

  const handleDeleteNote = (id: string) => {
    setState((prev) => ({
      ...prev,
      notes: prev.notes.filter((n) => n.id !== id),
    }));
  };

  const handleSavePin = async (pin: string) => {
    const salt = generateSecureHex(16);
    const hash = await hashPinWithSalt(pin, salt);
    setPrefs((prev) => ({ ...prev, pinSalt: salt, pinHash: hash }));
  };

  const handleRemovePin = () => {
    setPrefs((prev) => ({ darkMode: prev.darkMode, accent: prev.accent, locale: prev.locale }));
    setLocked(false);
  };

  const handleAttemptUnlock = async (pin: string): Promise<boolean> => {
    if (!prefs.pinSalt || !prefs.pinHash) return true;
    const candidate = await hashPinWithSalt(pin, prefs.pinSalt);
    if (candidate === prefs.pinHash) {
      setLocked(false);
      setDecoy(false);
      return true;
    }
    return false;
  };

  if (decoy) {
    return <DecoyScreen onExit={() => setDecoy(false)} />;
  }

  if (locked && prefs.pinHash) {
    return (
      <LockScreen
        locale={prefs.locale}
        onAttemptUnlock={handleAttemptUnlock}
        onOpenDecoy={() => {
          setLocked(false);
          setDecoy(true);
        }}
      />
    );
  }

  const navItems: Array<{ key: TabKey; label: string; icon: typeof CheckSquare }> = [
    { key: 'today', label: t.navToday, icon: CheckSquare },
    { key: 'stats', label: t.navStats, icon: BarChart3 },
    { key: 'messages', label: t.navMessages, icon: MessageSquare },
    { key: 'privacy', label: t.navPrivacy, icon: Lock },
  ];

  const accentBorder = isRose ? 'border-[#881337] dark:border-[#FB7185]' : 'border-[#135E4B] dark:border-[#34A88B]';
  const accentBtn = isRose ? 'bg-[#881337] dark:bg-[#9F1239]' : 'bg-[#135E4B] dark:bg-[#238068]';
  const accentText = isRose ? 'text-[#881337] dark:text-[#FB7185]' : 'text-[#135E4B] dark:text-[#34A88B]';

  return (
    <div className="min-h-screen bg-[#F7F8F7] dark:bg-[#0D1110] text-zinc-900 dark:text-zinc-100">
      {/* Strict 3-Zone Top Bar */}
      <header className="no-print sticky top-0 z-30 h-[52px] md:h-16 bg-white/90 dark:bg-[#111614]/90 backdrop-blur-md border-b border-zinc-200/80 dark:border-zinc-800/80">
        <div className="max-w-7xl mx-auto h-full px-4 sm:px-6 flex items-center justify-between gap-8">
          <button
            type="button"
            onClick={() => setActiveTab('today')}
            className="font-display text-base md:text-lg font-bold tracking-tight text-zinc-900 dark:text-zinc-50 whitespace-nowrap shrink-0 cursor-pointer"
          >
            {t.appName}
          </button>

          <nav className="hidden md:flex items-center gap-6" aria-label="Ana menü">
            {navItems.map((item) => {
              const active = activeTab === item.key;
              return (
                <button
                  key={item.key}
                  type="button"
                  onClick={() => setActiveTab(item.key)}
                  className={`text-sm font-medium transition-colors whitespace-nowrap shrink-0 pb-0.5 border-b-2 cursor-pointer ${
                    active
                      ? `${accentBorder} text-zinc-900 dark:text-zinc-50`
                      : 'border-transparent text-zinc-500 dark:text-zinc-400 hover:text-zinc-900 dark:hover:text-zinc-100'
                  }`}
                >
                  {item.label}
                </button>
              );
            })}
          </nav>

          <button
            type="button"
            onClick={() => (prefs.pinHash ? setLocked(true) : setDecoy(true))}
            className={`min-h-[36px] md:min-h-[40px] px-3.5 md:px-4 rounded-xl text-white text-xs font-medium hover:opacity-90 transition whitespace-nowrap shrink-0 cursor-pointer ${accentBtn}`}
          >
            {prefs.pinHash ? t.pinLockNow : t.decoyActivate}
          </button>
        </div>
      </header>

      {/* Main Content */}
      <main className="max-w-7xl mx-auto px-4 sm:px-6 pt-6 pb-24 md:py-10">
        {activeTab === 'today' && (
          <TodayView
            state={state}
            todayKey={todayKey}
            locale={prefs.locale}
            onApplyDelta={handleApplyDelta}
            onUndo={handleUndo}
            onReplaceInitialDebt={handleReplaceInitialDebt}
          />
        )}
        {activeTab === 'stats' && (
          <StatsCalendarView
            state={state}
            todayKey={todayKey}
            locale={prefs.locale}
            onUseFreezeToday={handleUseFreezeToday}
            onAddNote={handleAddNote}
            onToggleNotePdf={handleToggleNotePdf}
            onToggleNoteFavorite={handleToggleNoteFavorite}
            onDeleteNote={handleDeleteNote}
          />
        )}
        {activeTab === 'messages' && (
          <MessagesView kazaState={state} locale={prefs.locale} />
        )}
        {activeTab === 'privacy' && (
          <PrivacyBackupView
            kazaState={state}
            locale={prefs.locale}
            darkMode={prefs.darkMode}
            accent={prefs.accent}
            pinConfigured={Boolean(prefs.pinHash)}
            onToggleTheme={(dark) => setPrefs((p) => ({ ...p, darkMode: dark }))}
            onChangeAccent={(accent) => setPrefs((p) => ({ ...p, accent }))}
            onChangeLocale={(loc) => setPrefs((p) => ({ ...p, locale: loc }))}
            onSavePin={handleSavePin}
            onRemovePin={handleRemovePin}
            onLockNow={() => setLocked(true)}
            onActivateDecoy={() => setDecoy(true)}
            onRestoreBackupState={(restored) => setState(restored)}
          />
        )}

        {/* Print-only A4 Summary */}
        <section className="hidden print:block mt-8 pt-6 border-t border-zinc-300 space-y-2 text-sm">
          <h2 className="font-bold text-lg">{t.appName} — A4 Özet</h2>
          <p>
            Tarih: {todayKey} · Tamamlanan: {totalCompleted(state.completed)} · Kalan:{' '}
            {totalRemaining(state)}
          </p>
          {state.notes
            .filter((n) => n.includeInPdf)
            .map((n) => (
              <p key={n.id}>
                [{n.dateKey}] {n.body}
              </p>
            ))}
        </section>
      </main>

      {/* Mobile Fixed Thumb-Zone Bottom Tab Bar (4 crisp tabs) */}
      <nav
        aria-label="Mobil navigasyon"
        className="no-print md:hidden fixed bottom-0 left-0 right-0 z-40 h-16 bg-white/95 dark:bg-[#111614]/95 backdrop-blur-md border-t border-zinc-200 dark:border-zinc-800 grid grid-cols-4 items-center"
      >
        {navItems.map((item) => {
          const Icon = item.icon;
          const active = activeTab === item.key;
          return (
            <button
              key={item.key}
              type="button"
              onClick={() => setActiveTab(item.key)}
              className={`min-h-[48px] flex flex-col items-center justify-center gap-0.5 text-[10px] font-medium whitespace-nowrap cursor-pointer ${
                active ? accentText : 'text-zinc-500 dark:text-zinc-400'
              }`}
            >
              <Icon className="w-5 h-5" />
              <span className="truncate max-w-[76px]">{item.label}</span>
            </button>
          );
        })}
      </nav>
    </div>
  );
}
