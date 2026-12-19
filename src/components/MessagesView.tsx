import { useState } from 'react';
import { Code2, KeyRound, Lock, RefreshCw, Send, Trash2, Wifi, WifiOff, X } from 'lucide-react';
import {
  decryptRoomMessage,
  encryptRoomMessage,
  generateInviteCode,
  generateRoomKeyBase64,
  sha256Hex,
  type RoomEncryptedEnvelope,
} from '../lib/crypto';
import { totalCompleted, totalRemaining, type KazaState } from '../lib/kaza';
import { UI_TEXT, type Locale } from '../lib/i18n';

interface DecryptedPayload {
  kind: 'TEXT' | 'DUA' | 'ENCOURAGEMENT' | 'PRAYER_PROGRESS';
  body: string;
  deleted?: boolean;
}

interface StoredMessage {
  envelope: RoomEncryptedEnvelope;
  status: 'QUEUED' | 'DELIVERED' | 'DELETED';
  reaction?: string;
}

interface MessagesViewProps {
  kazaState: KazaState;
  locale: Locale;
}

export function MessagesView({ kazaState, locale }: MessagesViewProps) {
  const t = UI_TEXT[locale];
  const [paired, setPaired] = useState(true);
  const [inviteCode, setInviteCode] = useState<string | null>(null);
  const [inviteHashPreview, setInviteHashPreview] = useState<string | null>(null);
  const [activeDevice, setActiveDevice] = useState<'device-a' | 'device-b'>('device-a');
  const [offlineMode, setOfflineMode] = useState(false);
  const [roomKey, setRoomKey] = useState<string | null>(null);
  const [keyVersion, setKeyVersion] = useState(1);
  const [seq, setSeq] = useState(0);
  const [messages, setMessages] = useState<StoredMessage[]>([]);
  const [decryptedMap, setDecryptedMap] = useState<Record<string, DecryptedPayload>>({});
  const [draft, setDraft] = useState('');
  const [msgKind, setMsgKind] = useState<'TEXT' | 'DUA' | 'ENCOURAGEMENT'>('TEXT');
  const [inspectEnv, setInspectEnv] = useState<RoomEncryptedEnvelope | null>(null);

  const ensureRoomKey = async (): Promise<string> => {
    if (roomKey) return roomKey;
    const next = await generateRoomKeyBase64();
    setRoomKey(next);
    return next;
  };

  const handleGenerateInvite = async () => {
    const code = generateInviteCode();
    const hash = await sha256Hex(`kaza_inv_v1|inv_demo|${code.replace('-', '')}`);
    setInviteCode(code);
    setInviteHashPreview(hash.slice(0, 20).toUpperCase());
    setPaired(true);
    await ensureRoomKey();
  };

  const handleSend = async (kindOverride?: DecryptedPayload['kind'], bodyOverride?: string) => {
    const text = (bodyOverride ?? draft).trim();
    if (!text || !paired) return;
    const activeKey = await ensureRoomKey();
    const nextSeq = seq + 1;
    const msgId = `msg_${Date.now()}_${nextSeq}`;
    const sender = activeDevice;
    const recipient = activeDevice === 'device-a' ? 'device-b' : 'device-a';
    const payload: DecryptedPayload = { kind: kindOverride ?? msgKind, body: text };

    const envelope = await encryptRoomMessage({
      roomKeyBase64: activeKey,
      pairId: 'pair_kaza_demo_01',
      msgId,
      senderDeviceId: sender,
      recipientDeviceId: recipient,
      keyVersion,
      sequenceNumber: nextSeq,
      innerPayload: payload as unknown as Record<string, unknown>,
    });

    const decoded = await decryptRoomMessage<DecryptedPayload>(activeKey, envelope);
    setSeq(nextSeq);
    setMessages((prev) => [
      ...prev,
      { envelope, status: offlineMode ? 'QUEUED' : 'DELIVERED' },
    ]);
    setDecryptedMap((prev) => ({ ...prev, [msgId]: decoded }));
    if (!bodyOverride) setDraft('');
  };

  const handleFlushQueue = () => {
    setOfflineMode(false);
    setMessages((prev) =>
      prev.map((m) => (m.status === 'QUEUED' ? { ...m, status: 'DELIVERED' } : m)),
    );
  };

  const handleDelete = (msgId: string) => {
    setMessages((prev) =>
      prev.map((m) => (m.envelope.msgId === msgId ? { ...m, status: 'DELETED' } : m)),
    );
  };

  const handleReact = (msgId: string, emoji: string) => {
    setMessages((prev) =>
      prev.map((m) => (m.envelope.msgId === msgId ? { ...m, reaction: emoji } : m)),
    );
  };

  const handleRevoke = async () => {
    setPaired(false);
    setMessages([]);
    setDecryptedMap({});
    setKeyVersion((v) => v + 1);
    setRoomKey(await generateRoomKeyBase64());
  };

  const queuedCount = messages.filter((m) => m.status === 'QUEUED').length;

  return (
    <div className="space-y-6">
      {/* Header & Pairing Controls */}
      <section className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-6 space-y-4">
        <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-4">
          <div className="space-y-1">
            <h1 className="font-display text-xl font-semibold text-zinc-900 dark:text-zinc-100 flex items-center gap-2">
              <Lock className="w-4 h-4 text-[#135E4B] dark:text-[#34A88B]" />
              <span>{t.messagesTitle}</span>
            </h1>
            <p className="text-xs text-zinc-500 dark:text-zinc-400">{t.messagesSub}</p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={handleGenerateInvite}
              className="min-h-[44px] px-3.5 rounded-xl border border-zinc-200 dark:border-zinc-700 text-xs font-medium text-zinc-800 dark:text-zinc-100 hover:bg-zinc-50 dark:hover:bg-zinc-800 flex items-center gap-1.5 cursor-pointer"
            >
              <KeyRound className="w-4 h-4" />
              <span>{t.generateInvite}</span>
            </button>
            <button
              type="button"
              onClick={() => setOfflineMode((v) => !v)}
              className={`min-h-[44px] px-3.5 rounded-xl border text-xs font-medium flex items-center gap-1.5 cursor-pointer ${
                offlineMode
                  ? 'border-amber-500/60 text-amber-700 dark:text-amber-300 bg-amber-50 dark:bg-amber-950/30'
                  : 'border-zinc-200 dark:border-zinc-700 text-zinc-800 dark:text-zinc-100'
              }`}
            >
              {offlineMode ? <WifiOff className="w-4 h-4" /> : <Wifi className="w-4 h-4" />}
              <span>{offlineMode ? t.offlineQueue : t.onlineMode}</span>
            </button>
            {queuedCount > 0 && (
              <button
                type="button"
                onClick={handleFlushQueue}
                className="min-h-[44px] px-3.5 rounded-xl bg-[#135E4B] text-white text-xs font-medium flex items-center gap-1.5 cursor-pointer"
              >
                <RefreshCw className="w-3.5 h-3.5" />
                <span>{t.retryQueue} ({queuedCount})</span>
              </button>
            )}
            {paired && (
              <button
                type="button"
                onClick={handleRevoke}
                className="min-h-[44px] px-3.5 rounded-xl border border-zinc-200 dark:border-zinc-700 text-xs font-medium text-red-600 dark:text-red-400 hover:bg-red-50 dark:hover:bg-red-950/30 cursor-pointer"
              >
                {t.revokePairing}
              </button>
            )}
          </div>
        </div>

        {inviteCode && (
          <div className="rounded-xl bg-zinc-50 dark:bg-zinc-900/70 p-3.5 text-xs flex flex-wrap items-center justify-between gap-2">
            <span className="font-mono font-semibold text-zinc-900 dark:text-zinc-100">
              {inviteCode}
            </span>
            <span className="font-mono text-zinc-500 dark:text-zinc-400">
              SHA-256: {inviteHashPreview}... · Key v{keyVersion}
            </span>
          </div>
        )}
      </section>

      {/* Active Sender Switcher & Chat Area */}
      <section className="rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] overflow-hidden flex flex-col">
        <div className="px-5 py-3 border-b border-zinc-100 dark:border-zinc-800 flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-1 p-1 rounded-xl bg-zinc-100 dark:bg-zinc-900">
            <button
              type="button"
              onClick={() => setActiveDevice('device-a')}
              className={`min-h-[36px] px-3 rounded-lg text-xs font-medium transition cursor-pointer ${
                activeDevice === 'device-a'
                  ? 'bg-white dark:bg-zinc-800 text-zinc-900 dark:text-zinc-100 shadow-xs'
                  : 'text-zinc-500'
              }`}
            >
              {t.deviceA}
            </button>
            <button
              type="button"
              onClick={() => setActiveDevice('device-b')}
              className={`min-h-[36px] px-3 rounded-lg text-xs font-medium transition cursor-pointer ${
                activeDevice === 'device-b'
                  ? 'bg-white dark:bg-zinc-800 text-zinc-900 dark:text-zinc-100 shadow-xs'
                  : 'text-zinc-500'
              }`}
            >
              {t.deviceB}
            </button>
          </div>
          <button
            type="button"
            disabled={!paired}
            onClick={() =>
              handleSend(
                'PRAYER_PROGRESS',
                locale === 'tr'
                  ? `İlerleme paylaşımı: ${totalCompleted(kazaState.completed)} tamamlandı, ${totalRemaining(kazaState)} kaldı.`
                  : `Progress update: ${totalCompleted(kazaState.completed)} completed, ${totalRemaining(kazaState)} left.`,
              )
            }
            className="min-h-[36px] px-3 rounded-lg border border-zinc-200 dark:border-zinc-700 text-xs font-medium text-zinc-700 dark:text-zinc-200 hover:bg-zinc-50 dark:hover:bg-zinc-800 disabled:opacity-40 cursor-pointer"
          >
            {t.shareProgress}
          </button>
        </div>

        {/* Message List */}
        <div className="p-5 space-y-3 min-h-[280px] max-h-[420px] overflow-y-auto">
          {!paired ? (
            <p className="text-sm text-zinc-500 dark:text-zinc-400 text-center py-12">
              {locale === 'tr'
                ? 'Cihaz eşleşmesi kaldırıldı. Yeni davet kodu üreterek yeni oturum başlatabilirsiniz.'
                : 'Device revoked. Generate a new invite code to pair again.'}
            </p>
          ) : messages.length === 0 ? (
            <p className="text-sm text-zinc-500 dark:text-zinc-400 text-center py-12">
              {locale === 'tr'
                ? 'İlk uçtan uca şifreli mesajınızı veya dua notunuzu gönderin. Sunucu yalnızca şifreli zarfı görür.'
                : 'Send your first end-to-end encrypted message or dua. Only ciphertext envelopes are emitted.'}
            </p>
          ) : (
            messages.map(({ envelope, status, reaction }) => {
              const mine = envelope.senderDeviceId === 'device-a';
              const payload = decryptedMap[envelope.msgId];
              return (
                <div
                  key={envelope.msgId}
                  className={`flex flex-col ${mine ? 'items-end' : 'items-start'}`}
                >
                  <div
                    className={`max-w-[85%] rounded-2xl px-4 py-3 text-sm space-y-1.5 ${
                      status === 'DELETED'
                        ? 'bg-zinc-100 dark:bg-zinc-900 text-zinc-400 italic'
                        : mine
                          ? 'bg-[#135E4B] text-white'
                          : 'bg-zinc-100 dark:bg-zinc-800 text-zinc-900 dark:text-zinc-100'
                    }`}
                  >
                    {status === 'DELETED' ? (
                      <p>{locale === 'tr' ? 'Mesaj silindi (tombstone).' : 'Message deleted (tombstone).'}</p>
                    ) : (
                      <>
                        {payload?.kind && payload.kind !== 'TEXT' && (
                          <p className={`text-[11px] font-medium ${mine ? 'text-emerald-100' : 'text-zinc-500 dark:text-zinc-400'}`}>
                            {payload.kind}
                          </p>
                        )}
                        <p>{payload?.body ?? 'Encrypted payload'}</p>
                      </>
                    )}
                    <div className={`flex flex-wrap items-center gap-2 text-[11px] tabular-nums ${mine ? 'text-emerald-100/90' : 'text-zinc-500 dark:text-zinc-400'}`}>
                      <span>#{envelope.sequenceNumber}</span>
                      <span>·</span>
                      <span>
                        {status === 'QUEUED'
                          ? locale === 'tr' ? 'Kuyrukta' : 'Queued'
                          : status === 'DELETED'
                            ? locale === 'tr' ? 'Silindi' : 'Deleted'
                            : locale === 'tr' ? 'Teslim edildi' : 'Delivered'}
                      </span>
                      {reaction && <span>· {reaction}</span>}
                    </div>
                  </div>
                  <div className="mt-1 flex items-center gap-2 text-xs text-zinc-500">
                    <button
                      type="button"
                      onClick={() => handleReact(envelope.msgId, '🤲')}
                      className="hover:opacity-80 cursor-pointer"
                      aria-label="Dua tepkisi"
                    >
                      🤲
                    </button>
                    <button
                      type="button"
                      onClick={() => setInspectEnv(envelope)}
                      className="hover:underline flex items-center gap-1 cursor-pointer"
                    >
                      <Code2 className="w-3.5 h-3.5" />
                      <span>{t.inspectEnvelope}</span>
                    </button>
                    {status !== 'DELETED' && (
                      <button
                        type="button"
                        onClick={() => handleDelete(envelope.msgId)}
                        className="hover:text-red-500 cursor-pointer"
                        aria-label="Mesajı sil"
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                      </button>
                    )}
                  </div>
                </div>
              );
            })
          )}
        </div>

        {/* Composer */}
        <form
          onSubmit={(e) => {
            e.preventDefault();
            handleSend();
          }}
          className="p-4 border-t border-zinc-100 dark:border-zinc-800 space-y-2.5"
        >
          <div className="flex items-center gap-1.5">
            {(['TEXT', 'DUA', 'ENCOURAGEMENT'] as const).map((kind) => (
              <button
                key={kind}
                type="button"
                onClick={() => setMsgKind(kind)}
                className={`min-h-[32px] px-3 rounded-lg text-xs font-medium cursor-pointer ${
                  msgKind === kind
                    ? 'bg-zinc-900 dark:bg-zinc-100 text-white dark:text-zinc-900'
                    : 'text-zinc-500 hover:bg-zinc-100 dark:hover:bg-zinc-800'
                }`}
              >
                {kind === 'TEXT' ? t.msgTypeText : kind === 'DUA' ? t.msgTypeDua : t.msgTypeEncourage}
              </button>
            ))}
          </div>
          <div className="flex items-center gap-2">
            <input
              type="text"
              value={draft}
              disabled={!paired}
              onChange={(e) => setDraft(e.target.value)}
              placeholder={t.msgPlaceholder}
              className="flex-1 min-h-[44px] px-3.5 rounded-xl border border-zinc-200 dark:border-zinc-700 bg-transparent text-sm text-zinc-900 dark:text-zinc-100"
            />
            <button
              type="submit"
              disabled={!paired || !draft.trim()}
              className="min-h-[44px] px-4 rounded-xl bg-[#135E4B] dark:bg-[#238068] text-white text-sm font-medium flex items-center gap-1.5 disabled:opacity-40 cursor-pointer"
            >
              <Send className="w-4 h-4" />
              <span>{t.send}</span>
            </button>
          </div>
        </form>
      </section>

      {/* Envelope Inspector Modal */}
      {inspectEnv && (
        <div
          className="fixed inset-0 z-50 bg-black/50 backdrop-blur-xs flex items-center justify-center p-4"
          role="dialog"
          aria-modal="true"
          aria-label={t.inspectEnvelope}
        >
          <div className="w-full max-w-xl rounded-2xl border border-zinc-200 dark:border-zinc-800 bg-white dark:bg-[#141A18] p-6 space-y-4 shadow-xl">
            <div className="flex items-center justify-between">
              <h2 className="font-display text-base font-semibold text-zinc-900 dark:text-zinc-100">
                {t.inspectEnvelope}
              </h2>
              <button
                type="button"
                aria-label="Kapat"
                onClick={() => setInspectEnv(null)}
                className="min-h-[40px] min-w-[40px] rounded-xl flex items-center justify-center text-zinc-500 hover:bg-zinc-100 dark:hover:bg-zinc-800 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            </div>
            <pre className="rounded-xl bg-zinc-950 text-zinc-100 p-4 text-xs font-mono overflow-x-auto max-h-80">
              {JSON.stringify(inspectEnv, null, 2)}
            </pre>
            <p className="text-xs text-zinc-500 dark:text-zinc-400">
              {locale === 'tr'
                ? 'Mesaj türü ve metin yalnızca ciphertext içindedir. Sunucu sadece yönlendirme metaverisini görür.'
                : 'Message type and body exist strictly inside ciphertext. Relay servers only see routing metadata.'}
            </p>
          </div>
        </div>
      )}
    </div>
  );
}
