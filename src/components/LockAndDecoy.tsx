import { useState } from 'react';
import { BookOpen, CheckCircle2, Circle, Lock } from 'lucide-react';
import { UI_TEXT, type Locale } from '../lib/i18n';

interface LockScreenProps {
  locale: Locale;
  onAttemptUnlock: (pin: string) => Promise<boolean>;
  onOpenDecoy: () => void;
}

export function LockScreen({ locale, onAttemptUnlock, onOpenDecoy }: LockScreenProps) {
  const t = UI_TEXT[locale];
  const [pin, setPin] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [attempts, setAttempts] = useState(0);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    const ok = await onAttemptUnlock(pin);
    if (!ok) {
      setAttempts((a) => a + 1);
      setError(`${t.wrongPin} (${attempts + 1})`);
      setPin('');
    }
  };

  return (
    <div className="min-h-screen bg-[#F7F8F7] dark:bg-[#0D1110] flex items-center justify-center p-6">
      <form
        onSubmit={handleSubmit}
        className="w-full max-w-sm rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-7 space-y-5 text-center"
      >
        <div className="w-12 h-12 rounded-2xl bg-zinc-100 dark:bg-zinc-800 flex items-center justify-center mx-auto text-[#135E4B] dark:text-[#34A88B]">
          <Lock className="w-5 h-5" />
        </div>
        <h1 className="font-display text-xl font-semibold text-zinc-900 dark:text-zinc-100">
          {t.lockTitle}
        </h1>
        <input
          type="password"
          inputMode="numeric"
          maxLength={6}
          value={pin}
          onChange={(e) => setPin(e.target.value.replace(/\D/g, ''))}
          placeholder="••••"
          className="w-full min-h-[48px] text-center tracking-[0.4em] text-lg tabular-nums rounded-xl border border-zinc-200 dark:border-zinc-700 bg-transparent text-zinc-900 dark:text-zinc-100"
        />
        {error && <p className="text-xs text-red-600 dark:text-red-400">{error}</p>}
        <button
          type="submit"
          className="w-full min-h-[48px] rounded-xl bg-[#135E4B] dark:bg-[#238068] text-white text-sm font-medium cursor-pointer"
        >
          {t.unlock}
        </button>
        <button
          type="button"
          onClick={onOpenDecoy}
          className="text-xs text-zinc-500 hover:underline cursor-pointer"
        >
          {locale === 'tr' ? 'Sade listeye geç' : 'Switch to neutral list'}
        </button>
      </form>
    </div>
  );
}

interface DecoyScreenProps {
  onExit: () => void;
}

const DECOY_TASKS = [
  'Günde 2 litre su iç',
  '20 dakika kitap oku',
  'Akşam yürüyüşü (30 dk)',
  'Haftalık alışveriş listesi',
];

export function DecoyScreen({ onExit }: DecoyScreenProps) {
  const [checked, setChecked] = useState<string[]>([DECOY_TASKS[0]]);

  const toggle = (item: string) => {
    setChecked((prev) => (prev.includes(item) ? prev.filter((x) => x !== item) : [...prev, item]));
  };

  return (
    <div className="min-h-screen bg-[#F7F8F7] dark:bg-[#0D1110] p-6">
      <div className="max-w-md mx-auto pt-8 space-y-6">
        <div className="flex items-center justify-between">
          <h1
            onDoubleClick={onExit}
            className="font-display text-xl font-semibold text-zinc-900 dark:text-zinc-100 flex items-center gap-2 select-none"
          >
            <BookOpen className="w-5 h-5 text-zinc-500" />
            <span>Günlük Plan</span>
          </h1>
          <button
            type="button"
            onClick={onExit}
            className="text-xs text-zinc-400 hover:text-zinc-600 dark:hover:text-zinc-300 cursor-pointer"
          >
            Çık
          </button>
        </div>
        <ul className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] divide-y divide-zinc-100 dark:divide-zinc-800">
          {DECOY_TASKS.map((item) => {
            const done = checked.includes(item);
            return (
              <li key={item}>
                <button
                  type="button"
                  onClick={() => toggle(item)}
                  className="w-full min-h-[56px] px-5 flex items-center gap-3 text-left text-sm text-zinc-800 dark:text-zinc-100 cursor-pointer"
                >
                  {done ? (
                    <CheckCircle2 className="w-5 h-5 text-zinc-700 dark:text-zinc-300 shrink-0" />
                  ) : (
                    <Circle className="w-5 h-5 text-zinc-300 dark:text-zinc-600 shrink-0" />
                  )}
                  <span className={done ? 'line-through text-zinc-400' : ''}>{item}</span>
                </button>
              </li>
            );
          })}
        </ul>
      </div>
    </div>
  );
}
