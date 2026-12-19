import { useState } from 'react';
import { Download, EyeOff, Lock, Moon, Printer, Shield, Sun, Upload } from 'lucide-react';
import {
  decryptBackupJson,
  encryptBackupJson,
  type EncryptedBackupEnvelope,
} from '../lib/crypto';
import type { KazaState } from '../lib/kaza';
import { UI_TEXT, type Locale } from '../lib/i18n';

interface PrivacyBackupViewProps {
  kazaState: KazaState;
  locale: Locale;
  darkMode: boolean;
  accent: 'emerald' | 'rose';
  pinConfigured: boolean;
  onToggleTheme: (dark: boolean) => void;
  onChangeAccent: (accent: 'emerald' | 'rose') => void;
  onChangeLocale: (next: Locale) => void;
  onSavePin: (pin: string) => Promise<void>;
  onRemovePin: () => void;
  onLockNow: () => void;
  onActivateDecoy: () => void;
  onRestoreBackupState: (restored: KazaState) => void;
}

export function PrivacyBackupView({
  kazaState,
  locale,
  darkMode,
  accent,
  pinConfigured,
  onToggleTheme,
  onChangeAccent,
  onChangeLocale,
  onSavePin,
  onRemovePin,
  onLockNow,
  onActivateDecoy,
  onRestoreBackupState,
}: PrivacyBackupViewProps) {
  const t = UI_TEXT[locale];
  const [pinInput, setPinInput] = useState('');
  const [pinStatus, setPinStatus] = useState<string | null>(null);
  const [backupPassword, setBackupPassword] = useState('');
  const [backupMsg, setBackupMsg] = useState<string | null>(null);
  const [pendingRestore, setPendingRestore] = useState<KazaState | null>(null);

  const handleSavePin = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!/^\d{4,6}$/.test(pinInput)) {
      setPinStatus(locale === 'tr' ? 'PIN 4-6 rakam olmalıdır.' : 'PIN must be 4-6 digits.');
      return;
    }
    await onSavePin(pinInput);
    setPinInput('');
    setPinStatus(locale === 'tr' ? 'PIN güvenli özet ile kaydedildi.' : 'PIN saved securely.');
  };

  const handleExport = async () => {
    try {
      const envelope = await encryptBackupJson(
        { app: 'kaza_namazi_takip', schemaVersion: 5, state: kazaState },
        backupPassword,
      );
      const blob = new Blob([JSON.stringify(envelope, null, 2)], { type: 'application/json' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = `kaza-yedek-v1.enc.json`;
      a.click();
      URL.revokeObjectURL(url);
      setBackupMsg(locale === 'tr' ? 'Şifreli yedek indirildi.' : 'Encrypted backup exported.');
    } catch {
      setBackupMsg(
        locale === 'tr'
          ? 'Parola en az 6 karakter olmalıdır.'
          : 'Password must be at least 6 characters.',
      );
    }
  };

  const handleImportFile = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    try {
      const raw = JSON.parse(await file.text()) as EncryptedBackupEnvelope;
      const decoded = await decryptBackupJson<{ state: KazaState }>(raw, backupPassword);
      if (!decoded?.state?.initial || !decoded?.state?.completed) {
        throw new Error('INVALID_SCHEMA');
      }
      setPendingRestore(decoded.state);
      setBackupMsg(
        locale === 'tr'
          ? 'Yedek doğrulandı. Uygulamak için onaylayın.'
          : 'Backup verified. Confirm to restore.',
      );
    } catch {
      setPendingRestore(null);
      setBackupMsg(
        locale === 'tr'
          ? 'Yedek açılamadı: parola yanlış veya dosya bozulmuş.'
          : 'Restore failed: invalid password or tampered file.',
      );
    } finally {
      e.target.value = '';
    }
  };

  const accentBg = accent === 'rose' ? 'bg-[#881337] border-[#881337]' : 'bg-[#135E4B] border-[#135E4B]';

  return (
    <div className="space-y-6">
      <h1 className="font-display text-2xl font-bold tracking-tight text-zinc-900 dark:text-zinc-50">
        {t.privacyTitle}
      </h1>

      {/* Appearance, Accent & Localization */}
      <section className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-6 grid grid-cols-1 md:grid-cols-3 gap-6">
        <div className="space-y-2.5">
          <p className="text-sm font-medium text-zinc-900 dark:text-zinc-100">{t.themeLabel}</p>
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => onToggleTheme(false)}
              className={`min-h-[44px] px-4 rounded-xl border text-sm font-medium flex items-center gap-2 cursor-pointer ${
                !darkMode
                  ? `${accentBg} text-white`
                  : 'border-zinc-200 dark:border-zinc-700 text-zinc-700 dark:text-zinc-200'
              }`}
            >
              <Sun className="w-4 h-4" />
              <span>{t.themeLight}</span>
            </button>
            <button
              type="button"
              onClick={() => onToggleTheme(true)}
              className={`min-h-[44px] px-4 rounded-xl border text-sm font-medium flex items-center gap-2 cursor-pointer ${
                darkMode
                  ? `${accentBg} text-white`
                  : 'border-zinc-200 dark:border-zinc-700 text-zinc-700 dark:text-zinc-200'
              }`}
            >
              <Moon className="w-4 h-4" />
              <span>{t.themeDark}</span>
            </button>
          </div>
        </div>

        <div className="space-y-2.5">
          <p className="text-sm font-medium text-zinc-900 dark:text-zinc-100">{t.accentLabel}</p>
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => onChangeAccent('emerald')}
              className={`min-h-[44px] px-4 rounded-xl border text-sm font-medium cursor-pointer ${
                accent === 'emerald'
                  ? 'bg-[#135E4B] border-[#135E4B] text-white'
                  : 'border-zinc-200 dark:border-zinc-700 text-zinc-700 dark:text-zinc-200'
              }`}
            >
              {t.accentEmerald}
            </button>
            <button
              type="button"
              onClick={() => onChangeAccent('rose')}
              className={`min-h-[44px] px-4 rounded-xl border text-sm font-medium cursor-pointer ${
                accent === 'rose'
                  ? 'bg-[#881337] border-[#881337] text-white'
                  : 'border-zinc-200 dark:border-zinc-700 text-zinc-700 dark:text-zinc-200'
              }`}
            >
              {t.accentRose}
            </button>
          </div>
        </div>

        <div className="space-y-2.5">
          <p className="text-sm font-medium text-zinc-900 dark:text-zinc-100">{t.langLabel}</p>
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => onChangeLocale('tr')}
              className={`min-h-[44px] px-4 rounded-xl border text-sm font-medium cursor-pointer ${
                locale === 'tr'
                  ? `${accentBg} text-white`
                  : 'border-zinc-200 dark:border-zinc-700 text-zinc-700 dark:text-zinc-200'
              }`}
            >
              Türkçe
            </button>
            <button
              type="button"
              onClick={() => onChangeLocale('en')}
              className={`min-h-[44px] px-4 rounded-xl border text-sm font-medium cursor-pointer ${
                locale === 'en'
                  ? `${accentBg} text-white`
                  : 'border-zinc-200 dark:border-zinc-700 text-zinc-700 dark:text-zinc-200'
              }`}
            >
              English
            </button>
          </div>
        </div>
      </section>

      {/* PIN & Decoy */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        <section className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-6 space-y-4">
          <h2 className="font-display text-base font-semibold text-zinc-900 dark:text-zinc-100 flex items-center gap-2">
            <Shield className="w-4 h-4 text-[#135E4B] dark:text-[#34A88B]" />
            <span>{t.pinTitle}</span>
          </h2>
          <form onSubmit={handleSavePin} className="flex items-center gap-2">
            <input
              type="password"
              inputMode="numeric"
              maxLength={6}
              value={pinInput}
              onChange={(e) => setPinInput(e.target.value.replace(/\D/g, ''))}
              placeholder={t.pinCreate}
              className="flex-1 min-h-[44px] px-3.5 rounded-xl border border-zinc-200 dark:border-zinc-700 bg-transparent text-sm tabular-nums text-zinc-900 dark:text-zinc-100"
            />
            <button
              type="submit"
              className="min-h-[44px] px-4 rounded-xl bg-[#135E4B] dark:bg-[#238068] text-white text-sm font-medium cursor-pointer"
            >
              {t.pinSave}
            </button>
          </form>
          {pinConfigured && (
            <div className="flex flex-wrap gap-2">
              <button
                type="button"
                onClick={onLockNow}
                className="min-h-[44px] px-4 rounded-xl border border-zinc-200 dark:border-zinc-700 text-sm font-medium text-zinc-800 dark:text-zinc-100 flex items-center gap-2 cursor-pointer"
              >
                <Lock className="w-4 h-4" />
                <span>{t.pinLockNow}</span>
              </button>
              <button
                type="button"
                onClick={onRemovePin}
                className="min-h-[44px] px-4 rounded-xl border border-zinc-200 dark:border-zinc-700 text-sm font-medium text-red-600 dark:text-red-400 cursor-pointer"
              >
                {t.pinRemove}
              </button>
            </div>
          )}
          {pinStatus && <p className="text-xs text-zinc-500 dark:text-zinc-400">{pinStatus}</p>}
        </section>

        <section className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-6 space-y-4">
          <h2 className="font-display text-base font-semibold text-zinc-900 dark:text-zinc-100 flex items-center gap-2">
            <EyeOff className="w-4 h-4 text-[#135E4B] dark:text-[#34A88B]" />
            <span>{t.decoyTitle}</span>
          </h2>
          <p className="text-sm text-zinc-600 dark:text-zinc-300">{t.decoyDesc}</p>
          <button
            type="button"
            onClick={onActivateDecoy}
            className="min-h-[44px] px-4 rounded-xl border border-zinc-200 dark:border-zinc-700 text-sm font-medium text-zinc-900 dark:text-zinc-100 hover:bg-zinc-50 dark:hover:bg-zinc-800 cursor-pointer"
          >
            {t.decoyActivate}
          </button>
        </section>
      </div>

      {/* Encrypted Backup & Printable Report */}
      <section className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-6 space-y-4">
        <h2 className="font-display text-base font-semibold text-zinc-900 dark:text-zinc-100">
          {t.backupTitle}
        </h2>
        <div className="flex flex-col sm:flex-row gap-3">
          <input
            type="password"
            value={backupPassword}
            onChange={(e) => setBackupPassword(e.target.value)}
            placeholder={t.backupPasswordPlaceholder}
            className="flex-1 min-h-[44px] px-3.5 rounded-xl border border-zinc-200 dark:border-zinc-700 bg-transparent text-sm text-zinc-900 dark:text-zinc-100"
          />
          <button
            type="button"
            onClick={handleExport}
            className="min-h-[44px] px-4 rounded-xl bg-[#135E4B] dark:bg-[#238068] text-white text-sm font-medium flex items-center justify-center gap-2 whitespace-nowrap cursor-pointer"
          >
            <Download className="w-4 h-4" />
            <span>{t.exportBackup}</span>
          </button>
          <label className="min-h-[44px] px-4 rounded-xl border border-zinc-200 dark:border-zinc-700 text-sm font-medium text-zinc-800 dark:text-zinc-100 flex items-center justify-center gap-2 whitespace-nowrap hover:bg-zinc-50 dark:hover:bg-zinc-800 cursor-pointer">
            <Upload className="w-4 h-4" />
            <span>{t.importBackup}</span>
            <input type="file" accept=".json" className="hidden" onChange={handleImportFile} />
          </label>
          <button
            type="button"
            onClick={() => window.print()}
            className="min-h-[44px] px-4 rounded-xl border border-zinc-200 dark:border-zinc-700 text-sm font-medium text-zinc-800 dark:text-zinc-100 flex items-center justify-center gap-2 whitespace-nowrap hover:bg-zinc-50 dark:hover:bg-zinc-800 cursor-pointer"
          >
            <Printer className="w-4 h-4" />
            <span>{t.printPdf}</span>
          </button>
        </div>

        {backupMsg && <p className="text-xs text-zinc-600 dark:text-zinc-300">{backupMsg}</p>}
        {pendingRestore && (
          <div className="rounded-xl bg-zinc-50 dark:bg-zinc-900/70 p-4 flex flex-wrap items-center justify-between gap-3">
            <p className="text-sm text-zinc-800 dark:text-zinc-100 tabular-nums">
              {locale === 'tr'
                ? `Önizleme: ${pendingRestore.notes.length} not · ${Object.keys(pendingRestore.marksByDate).length} aktif gün`
                : `Preview: ${pendingRestore.notes.length} notes · ${Object.keys(pendingRestore.marksByDate).length} active days`}
            </p>
            <button
              type="button"
              onClick={() => {
                onRestoreBackupState(pendingRestore);
                setPendingRestore(null);
                setBackupMsg(locale === 'tr' ? 'Yedek geri yüklendi.' : 'Backup restored.');
              }}
              className="min-h-[40px] px-4 rounded-xl bg-[#135E4B] text-white text-xs font-medium cursor-pointer"
            >
              {locale === 'tr' ? 'Geri Yüklemeyi Onayla' : 'Confirm Restore'}
            </button>
          </div>
        )}
      </section>
    </div>
  );
}
