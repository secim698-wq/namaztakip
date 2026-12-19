/**
 * Real Web Crypto API utilities (AES-256-GCM + PBKDF2-SHA-256 + SHA-256)
 * for encrypted backups, salted PIN hashing, pairing code hashing, and
 * real E2EE message envelope encryption inside the interactive browser app.
 */

const enc = new TextEncoder();
const dec = new TextDecoder();

export function bytesToBase64(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary);
}

export function base64ToBytes(b64: string): Uint8Array {
  const binary = atob(b64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

export async function sha256Hex(input: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', enc.encode(input));
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

export function generateSecureHex(byteLength = 16): string {
  const buf = new Uint8Array(byteLength);
  crypto.getRandomValues(buf);
  return Array.from(buf)
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

export function generateInviteCode(): string {
  const alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  const buf = new Uint8Array(10);
  crypto.getRandomValues(buf);
  const chars = Array.from(buf, (b) => alphabet[b % alphabet.length]).join('');
  return `${chars.slice(0, 5)}-${chars.slice(5)}`;
}

export async function hashPinWithSalt(pin: string, saltHex: string): Promise<string> {
  return sha256Hex(`kaza_pin_v1|${saltHex}|${pin.trim()}`);
}

export interface EncryptedBackupEnvelope {
  formatVersion: 1;
  cipher: 'AES-256-GCM';
  kdf: 'PBKDF2-SHA-256';
  iterations: number;
  salt: string;
  nonce: string;
  ciphertext: string;
  createdAtUtc: number;
}

async function deriveAesKeyFromPassword(password: string, salt: Uint8Array, iterations: number): Promise<CryptoKey> {
  const baseKey = await crypto.subtle.importKey(
    'raw',
    enc.encode(password),
    'PBKDF2',
    false,
    ['deriveKey'],
  );
  return crypto.subtle.deriveKey(
    { name: 'PBKDF2', salt: salt as BufferSource, iterations, hash: 'SHA-256' },
    baseKey,
    { name: 'AES-GCM', length: 256 },
    false,
    ['encrypt', 'decrypt'],
  );
}

export async function encryptBackupJson(payload: unknown, password: string): Promise<EncryptedBackupEnvelope> {
  if (!password || password.length < 6) {
    throw new Error('BACKUP_PASSWORD_TOO_SHORT');
  }
  const iterations = 150_000;
  const salt = new Uint8Array(16);
  const nonce = new Uint8Array(12);
  crypto.getRandomValues(salt);
  crypto.getRandomValues(nonce);

  const key = await deriveAesKeyFromPassword(password, salt, iterations);
  const aad = enc.encode(`kaza_backup_v1|${iterations}`);
  const plaintext = enc.encode(JSON.stringify(payload));
  const encrypted = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv: nonce as BufferSource, additionalData: aad as BufferSource },
    key,
    plaintext,
  );

  return {
    formatVersion: 1,
    cipher: 'AES-256-GCM',
    kdf: 'PBKDF2-SHA-256',
    iterations,
    salt: bytesToBase64(salt),
    nonce: bytesToBase64(nonce),
    ciphertext: bytesToBase64(new Uint8Array(encrypted)),
    createdAtUtc: Date.now(),
  };
}

export async function decryptBackupJson<T = unknown>(envelope: EncryptedBackupEnvelope, password: string): Promise<T> {
  if (
    !envelope ||
    envelope.formatVersion !== 1 ||
    envelope.cipher !== 'AES-256-GCM' ||
    envelope.kdf !== 'PBKDF2-SHA-256' ||
    !envelope.salt ||
    !envelope.nonce ||
    !envelope.ciphertext
  ) {
    throw new Error('INVALID_BACKUP_FORMAT');
  }
  const salt = base64ToBytes(envelope.salt);
  const nonce = base64ToBytes(envelope.nonce);
  const cipherBytes = base64ToBytes(envelope.ciphertext);
  const key = await deriveAesKeyFromPassword(password, salt, envelope.iterations);
  const aad = enc.encode(`kaza_backup_v1|${envelope.iterations}`);
  const decrypted = await crypto.subtle.decrypt(
    { name: 'AES-GCM', iv: nonce as BufferSource, additionalData: aad as BufferSource },
    key,
    cipherBytes as BufferSource,
  );
  return JSON.parse(dec.decode(decrypted)) as T;
}

export interface RoomEncryptedEnvelope {
  protocolVersion: 1;
  pairId: string;
  msgId: string;
  senderDeviceId: string;
  recipientDeviceId: string;
  keyVersion: number;
  sequenceNumber: number;
  timestampUtcMs: number;
  nonce: string;
  ciphertext: string;
}

export async function generateRoomKeyBase64(): Promise<string> {
  const raw = new Uint8Array(32);
  crypto.getRandomValues(raw);
  return bytesToBase64(raw);
}

export async function encryptRoomMessage(params: {
  roomKeyBase64: string;
  pairId: string;
  msgId: string;
  senderDeviceId: string;
  recipientDeviceId: string;
  keyVersion: number;
  sequenceNumber: number;
  innerPayload: Record<string, unknown>;
}): Promise<RoomEncryptedEnvelope> {
  const key = await crypto.subtle.importKey(
    'raw',
    base64ToBytes(params.roomKeyBase64) as BufferSource,
    'AES-GCM',
    false,
    ['encrypt'],
  );
  const nonce = new Uint8Array(12);
  crypto.getRandomValues(nonce);
  const aad = enc.encode(
    `v1|${params.pairId}|${params.msgId}|${params.senderDeviceId}|${params.recipientDeviceId}|k${params.keyVersion}|s${params.sequenceNumber}`,
  );
  const ct = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv: nonce as BufferSource, additionalData: aad as BufferSource },
    key,
    enc.encode(JSON.stringify(params.innerPayload)),
  );
  return {
    protocolVersion: 1,
    pairId: params.pairId,
    msgId: params.msgId,
    senderDeviceId: params.senderDeviceId,
    recipientDeviceId: params.recipientDeviceId,
    keyVersion: params.keyVersion,
    sequenceNumber: params.sequenceNumber,
    timestampUtcMs: Date.now(),
    nonce: bytesToBase64(nonce),
    ciphertext: bytesToBase64(new Uint8Array(ct)),
  };
}

export async function decryptRoomMessage<T = Record<string, unknown>>(
  roomKeyBase64: string,
  env: RoomEncryptedEnvelope,
): Promise<T> {
  const key = await crypto.subtle.importKey(
    'raw',
    base64ToBytes(roomKeyBase64) as BufferSource,
    'AES-GCM',
    false,
    ['decrypt'],
  );
  const aad = enc.encode(
    `v1|${env.pairId}|${env.msgId}|${env.senderDeviceId}|${env.recipientDeviceId}|k${env.keyVersion}|s${env.sequenceNumber}`,
  );
  const clear = await crypto.subtle.decrypt(
    { name: 'AES-GCM', iv: base64ToBytes(env.nonce) as BufferSource, additionalData: aad as BufferSource },
    key,
    base64ToBytes(env.ciphertext) as BufferSource,
  );
  return JSON.parse(dec.decode(clear)) as T;
}
