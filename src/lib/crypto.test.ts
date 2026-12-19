import test from 'node:test';
import assert from 'node:assert/strict';
import {
  decryptBackupJson,
  decryptRoomMessage,
  encryptBackupJson,
  encryptRoomMessage,
  generateInviteCode,
  generateRoomKeyBase64,
  hashPinWithSalt,
} from './crypto';

test('encrypted backup round-trip succeeds with right password and fails with wrong password or tampered ciphertext', async () => {
  const sample = { prayers: { sabah: 10 }, note: 'Dua notu' };
  const envelope = await encryptBackupJson(sample, 'GucluParola123');
  assert.equal(envelope.cipher, 'AES-256-GCM');
  assert.equal(envelope.kdf, 'PBKDF2-SHA-256');

  const restored = await decryptBackupJson<typeof sample>(envelope, 'GucluParola123');
  assert.deepEqual(restored, sample);

  await assert.rejects(() => decryptBackupJson(envelope, 'YanlisParola'));

  const tampered = { ...envelope, ciphertext: envelope.ciphertext.slice(0, -4) + 'AAAA' };
  await assert.rejects(() => decryptBackupJson(tampered, 'GucluParola123'));
});

test('room E2EE envelope binds AAD and rejects modified routing metadata', async () => {
  const key = await generateRoomKeyBase64();
  const env = await encryptRoomMessage({
    roomKeyBase64: key,
    pairId: 'pair-1',
    msgId: 'msg-1',
    senderDeviceId: 'dev-a',
    recipientDeviceId: 'dev-b',
    keyVersion: 1,
    sequenceNumber: 1,
    innerPayload: { type: 'DUA', text: 'Allah kabul etsin' },
  });

  const plain = await decryptRoomMessage<{ type: string; text: string }>(key, env);
  assert.equal(plain.type, 'DUA');
  assert.equal(plain.text, 'Allah kabul etsin');

  await assert.rejects(() => decryptRoomMessage(key, { ...env, pairId: 'pair-tampered' }));
  await assert.rejects(() => decryptRoomMessage(key, { ...env, sequenceNumber: 2 }));
});

test('PIN hash is salted and invite codes follow 5-5 format', async () => {
  const h1 = await hashPinWithSalt('1234', 'saltA');
  const h2 = await hashPinWithSalt('1234', 'saltB');
  assert.notEqual(h1, h2);
  assert.match(generateInviteCode(), /^[2-9A-Z]{5}-[2-9A-Z]{5}$/);
});
