import { isValidBase32 } from '../crypto/Encoding';
import type { ImportParseResult, OtpEntryInput } from '../models/OtpModels';

const BACKUP_APP = 'ZeroKey';
const BACKUP_VERSION = 1;

export interface ZeroKeyBackupPayload {
  app: string;
  version: number;
  exportedAt: number;
  entries: OtpEntryInput[];
}

export function exportPlainTextBackup(entries: OtpEntryInput[], indentation: number = 2): string {
  const payload: ZeroKeyBackupPayload = {
    app: BACKUP_APP,
    version: BACKUP_VERSION,
    exportedAt: Date.now(),
    entries
  };
  return JSON.stringify(payload, null, indentation);
}

export function isZeroKeyBackupPayload(data: object): boolean {
  return (data as ZeroKeyBackupPayload).app === BACKUP_APP;
}

function isValidEntry(entry: OtpEntryInput): boolean {
  return entry !== null &&
    typeof entry === 'object' &&
    (entry.type === 'TOTP' || entry.type === 'HOTP' || entry.type === 'STEAM') &&
    (entry.algorithm === 'SHA1' || entry.algorithm === 'SHA256' || entry.algorithm === 'SHA512') &&
    typeof entry.issuer === 'string' &&
    typeof entry.accountName === 'string' &&
    typeof entry.secret === 'string' &&
    isValidBase32(entry.secret) &&
    Number.isSafeInteger(entry.digits) && entry.digits > 0 &&
    Number.isSafeInteger(entry.period) && entry.period >= 0 &&
    Number.isSafeInteger(entry.counter) && entry.counter >= 0 &&
    (entry.groupName === undefined || typeof entry.groupName === 'string') &&
    (entry.note === undefined || typeof entry.note === 'string') &&
    (entry.iconKey === undefined || typeof entry.iconKey === 'string');
}

export function importPlainTextBackup(data: object): ImportParseResult {
  const payload = data as ZeroKeyBackupPayload;
  if (!isZeroKeyBackupPayload(payload) || payload.version !== BACKUP_VERSION || !Array.isArray(payload.entries)) {
    throw new Error('零钥明文备份格式无效或版本不受支持');
  }
  for (let i = 0; i < payload.entries.length; i++) {
    if (!isValidEntry(payload.entries[i])) {
      throw new Error('明文备份中的第 ' + (i + 1) + ' 个账号信息无效');
    }
  }
  return {
    format: 'zerokey-plain',
    entries: payload.entries,
    warnings: [],
    requiresPassword: false
  };
}
