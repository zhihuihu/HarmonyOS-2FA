/**
 * ZeroKey 2FA encrypted text backup format.
 * Produces a portable, clipboard-friendly ASCII armored block safe to paste into notes, email, or chat.
 *
 * Crypto: PBKDF2-HMAC-SHA256 (default 200,000 iterations, 16-byte random salt) + AES-256-GCM (12-byte IV, AAD).
 */

import type { CryptoProvider } from '../crypto/CryptoProvider';
import { base64Decode, base64Encode, bytesToUtf8, utf8ToBytes } from '../crypto/Encoding';
import type { ImportParseResult, OtpEntryInput } from '../models/OtpModels';
import { exportPlainTextBackup } from './ZeroKeyBackupPayload';
import type { ZeroKeyBackupPayload } from './ZeroKeyBackupPayload';

export const ZEROKEY_BACKUP_BEGIN = '-----BEGIN ZEROKEY 2FA BACKUP-----';
export const ZEROKEY_BACKUP_END = '-----END ZEROKEY 2FA BACKUP-----';
const AAD_STRING = 'zerokey-backup-v1';
const DEFAULT_PBKDF2_ITERATIONS = 200000;

interface EncryptedEnvelope {
  v: number;
  kdf: string;
  iter: number;
  salt: string;
  iv: string;
  tag: string;
  ct: string;
}

function wrapLines(text: string, width: number = 64): string {
  const lines: string[] = [];
  for (let i = 0; i < text.length; i += width) {
    lines.push(text.slice(i, i + width));
  }
  return lines.join('\n');
}

export function isZeroKeyEncryptedBackup(text: string): boolean {
  const trimmed = text.trim();
  return trimmed.includes(ZEROKEY_BACKUP_BEGIN) && trimmed.includes(ZEROKEY_BACKUP_END);
}

export async function exportEncryptedTextBackup(
  entries: OtpEntryInput[],
  password: string,
  crypto: CryptoProvider,
  iterations: number = DEFAULT_PBKDF2_ITERATIONS
): Promise<string> {
  if (!password || password.length < 4) {
    throw new Error('备份口令长度不能少于 4 位');
  }

  const salt = await crypto.randomBytes(16);
  const iv = await crypto.randomBytes(12);
  const key = await crypto.pbkdf2Sha256(utf8ToBytes(password), salt, iterations, 32);

  const plaintext = utf8ToBytes(exportPlainTextBackup(entries, 0));
  const aad = utf8ToBytes(AAD_STRING);
  const encrypted = await crypto.aesGcmEncrypt(key, plaintext, iv, aad);

  const envelope: EncryptedEnvelope = {
    v: 1,
    kdf: 'PBKDF2-SHA256',
    iter: iterations,
    salt: base64Encode(salt),
    iv: base64Encode(iv),
    tag: base64Encode(encrypted.authTag),
    ct: base64Encode(encrypted.ciphertext)
  };

  const bodyB64 = base64Encode(utf8ToBytes(JSON.stringify(envelope)));
  return `${ZEROKEY_BACKUP_BEGIN}\n${wrapLines(bodyB64, 64)}\n${ZEROKEY_BACKUP_END}`;
}

export async function importEncryptedTextBackup(
  armoredText: string,
  password: string | undefined,
  crypto: CryptoProvider
): Promise<ImportParseResult> {
  if (!password) {
    return {
      format: 'zerokey-encrypted',
      entries: [],
      warnings: [],
      requiresPassword: true
    };
  }

  const beginIdx = armoredText.indexOf(ZEROKEY_BACKUP_BEGIN);
  const endIdx = armoredText.indexOf(ZEROKEY_BACKUP_END);
  if (beginIdx < 0 || endIdx < 0 || endIdx <= beginIdx) {
    throw new Error('无效的零钥加密备份文本格式');
  }

  const innerB64 = armoredText
    .slice(beginIdx + ZEROKEY_BACKUP_BEGIN.length, endIdx)
    .replace(/\s+/g, '');

  const envelopeJson = bytesToUtf8(base64Decode(innerB64));
  const envelope = JSON.parse(envelopeJson) as EncryptedEnvelope;

  if (envelope.v !== 1 || envelope.kdf !== 'PBKDF2-SHA256') {
    throw new Error(`不支持的备份版本或加密算法: v=${envelope.v}`);
  }

  const salt = base64Decode(envelope.salt);
  const iv = base64Decode(envelope.iv);
  const tag = base64Decode(envelope.tag);
  const ct = base64Decode(envelope.ct);

  const key = await crypto.pbkdf2Sha256(utf8ToBytes(password), salt, envelope.iter, 32);
  let decryptedBytes: Uint8Array;
  try {
    decryptedBytes = await crypto.aesGcmDecrypt(key, ct, iv, tag, utf8ToBytes(AAD_STRING));
  } catch {
    throw new Error('解密失败：备份口令错误或文本已损坏');
  }

  const payload = JSON.parse(bytesToUtf8(decryptedBytes)) as ZeroKeyBackupPayload;
  const entries: OtpEntryInput[] = Array.isArray(payload.entries) ? payload.entries : [];

  return {
    format: 'zerokey-encrypted',
    entries,
    warnings: [],
    requiresPassword: false
  };
}
