import { useState } from 'react';
import { Check, Copy, FileCode2 } from 'lucide-react';
import { ANDROID_BLUEPRINT_FILES, VERIFIED_PACKAGES } from '../lib/blueprint';
import { UI_TEXT, type Locale } from '../lib/i18n';

interface AndroidPackViewProps {
  locale: Locale;
}

export function AndroidPackView({ locale }: AndroidPackViewProps) {
  const t = UI_TEXT[locale];
  const [copiedPath, setCopiedPath] = useState<string | null>(null);

  const handleCopy = async (path: string, text: string) => {
    try {
      await navigator.clipboard.writeText(text);
      setCopiedPath(path);
      setTimeout(() => setCopiedPath(null), 1800);
    } catch {
      setCopiedPath(null);
    }
  };

  return (
    <div className="space-y-8">
      <section className="space-y-2">
        <h1 className="font-display text-2xl font-bold tracking-tight text-zinc-900 dark:text-zinc-50">
          {t.androidTitle}
        </h1>
        <p className="text-sm text-zinc-600 dark:text-zinc-300 max-w-3xl">{t.androidSub}</p>
      </section>

      {/* Build Commands */}
      <section className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-zinc-950 text-zinc-100 p-5 space-y-2">
        <p className="text-xs text-zinc-400">
          {locale === 'tr' ? 'Yerel Flutter SDK doğrulama komutları' : 'Local Flutter SDK verification commands'}
        </p>
        <pre className="text-xs font-mono overflow-x-auto leading-relaxed">
{`cd kaza_namazi_takip
flutter pub get
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test --coverage
flutter build appbundle --release`}
        </pre>
      </section>

      {/* Core Files Grid */}
      <section className="grid grid-cols-1 lg:grid-cols-2 gap-5">
        {ANDROID_BLUEPRINT_FILES.map((file) => (
          <article
            key={file.path}
            className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-5 flex flex-col gap-3"
          >
            <div className="flex items-start justify-between gap-3">
              <div className="min-w-0">
                <p className="text-xs text-zinc-500 dark:text-zinc-400">{file.layer}</p>
                <h2 className="mt-0.5 text-sm font-mono font-medium text-zinc-900 dark:text-zinc-100 break-all flex items-center gap-1.5">
                  <FileCode2 className="w-4 h-4 shrink-0 text-[#135E4B] dark:text-[#34A88B]" />
                  <span>{file.path}</span>
                </h2>
              </div>
              <button
                type="button"
                onClick={() => handleCopy(file.path, file.snippet)}
                className="min-h-[36px] px-3 rounded-lg border border-zinc-200 dark:border-zinc-700 text-xs font-medium text-zinc-700 dark:text-zinc-200 hover:bg-zinc-50 dark:hover:bg-zinc-800 flex items-center gap-1 shrink-0 cursor-pointer"
              >
                {copiedPath === file.path ? <Check className="w-3.5 h-3.5" /> : <Copy className="w-3.5 h-3.5" />}
                <span>{copiedPath === file.path ? t.copied : t.copyCode}</span>
              </button>
            </div>
            <p className="text-xs text-zinc-600 dark:text-zinc-300">
              {locale === 'tr' ? file.summaryTr : file.summaryEn}
            </p>
            <pre className="rounded-xl bg-zinc-50 dark:bg-zinc-900/90 border border-zinc-100 dark:border-zinc-800 p-3 text-[11px] font-mono text-zinc-800 dark:text-zinc-200 overflow-x-auto">
              {file.snippet}
            </pre>
          </article>
        ))}
      </section>

      {/* Verified pub.dev package matrix */}
      <section className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] overflow-hidden">
        <div className="px-6 py-4 border-b border-zinc-100 dark:border-zinc-800">
          <h2 className="font-display text-base font-semibold text-zinc-900 dark:text-zinc-100">
            {locale === 'tr' ? 'Doğrulanmış pub.dev Paketleri (Aralık 2026)' : 'Verified pub.dev Packages (Dec 2026)'}
          </h2>
        </div>
        <div className="overflow-x-auto">
          <table className="w-full text-left text-sm">
            <thead>
              <tr className="border-b border-zinc-100 dark:border-zinc-800 text-xs text-zinc-500 dark:text-zinc-400">
                <th className="py-3 px-6 font-medium">Paket</th>
                <th className="py-3 px-6 font-medium">Sürüm</th>
                <th className="py-3 px-6 font-medium">Kullanım</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-zinc-100 dark:divide-zinc-800/70">
              {VERIFIED_PACKAGES.map((pkg) => (
                <tr key={pkg.name}>
                  <td className="py-2.5 px-6 font-mono text-xs text-zinc-900 dark:text-zinc-100">
                    {pkg.name}
                  </td>
                  <td className="py-2.5 px-6 font-mono text-xs tabular-nums text-[#135E4B] dark:text-[#34A88B]">
                    {pkg.version}
                  </td>
                  <td className="py-2.5 px-6 text-xs text-zinc-600 dark:text-zinc-300">
                    {pkg.role}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </section>
    </div>
  );
}
