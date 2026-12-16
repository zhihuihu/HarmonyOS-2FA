/**
 * Aegis Authenticator JSON adapter (both plaintext and Scrypt + AES-256-GCM encrypted vaults).
 */

import type { CryptoProvider } from '../crypto/CryptoProvider';
import {
  base64Decode,
  bytesToUtf8,
  hexDecode,
  isValidBase32,
  normalizeBase32,
  utf8ToBytes
} from '../crypto/Encoding';
import { scryptSync } from '../crypto/Scrypt';
import { resolveBrandVisual } from '../models/BrandIcons';
import type { ImportParseResult, OtpAlgorithm, OtpEntryInput, OtpType } from '../models/OtpModels';

interface AegisKeyParams {
  nonce: string;
  tag: string;
}

interface AegisSlot {
  type: number;
  uuid?: string;
  key: string;
  key_params: AegisKeyParams;
  n?: number;
  r?: number;
  p?: number;
  salt?: string;
}

interface AegisHeader {
  slots: AegisSlot[] | null;
  params: AegisKeyParams | null;
}

interface AegisEntryInfo {
  secret: string;
  algo?: string;
  digits?: number;
  period?: number;
  counter?: number;
}

interface AegisEntry {
  type: string;
  name?: string;
  issuer?: string;
  note?: string;
  groups?: string[];
  info: AegisEntryInfo;
}

interface AegisDb {
  version: number;
  entries: AegisEntry[];
}

interface AegisRoot {
  version?: number;
  header?: AegisHeader;
  db: AegisDb | string;
}

function mapAlgorithm(raw: string | undefined): OtpAlgorithm {
  const upper = (raw || 'SHA1').toUpperCase();
  if (upper === 'SHA256') {
    return 'SHA256';
  }
  if (upper === 'SHA512') {
    return 'SHA512';
  }
  return 'SHA1';
}

function mapAegisEntries(db: AegisDb): ImportParseResult {
  const entries: OtpEntryInput[] = [];
  const warnings: string[] = [];

  for (let i = 0; i < db.entries.length; i++) {
    const item = db.entries[i];
    const rawType = (item.type || 'totp').toLowerCase();
    let type: OtpType;
    if (rawType === 'totp') {
      type = 'TOTP';
    } else if (rawType === 'hotp') {
      type = 'HOTP';
    } else if (rawType === 'steam') {
      type = 'STEAM';
    } else {
      warnings.push(`跳过 Aegis 不支持的令牌类型 (${item.type}): ${item.issuer || item.name || ''}`);
      continue;
    }

    const secret = normalizeBase32(item.info ? item.info.secret : '');
    if (!isValidBase32(secret)) {
      warnings.push(`跳过无效密钥条目: ${item.issuer || item.name || ''}`);
      continue;
    }

    const issuer = (item.issuer || '').trim();
    const accountName = (item.name || '').trim();
    const visual = resolveBrandVisual(issuer, accountName);

    entries.push({
      type,
      issuer,
      accountName,
      secret,
      algorithm: mapAlgorithm(item.info.algo),
      digits: item.info.digits || (type === 'STEAM' ? 5 : 6),
      period: item.info.period || 30,
      counter: item.info.counter || 0,
      groupName: (item.groups && item.groups.length > 0) ? item.groups[0] : '默认分组',
      note: item.note || '',
      iconKey: visual.iconKey
    });
  }

  return {
    format: 'aegis-plain',
    entries,
    warnings,
    requiresPassword: false
  };
}

export function isAegisJson(jsonObj: object): boolean {
  const root = jsonObj as AegisRoot;
  if (typeof root.db === 'string' && root.header && Array.isArray(root.header.slots)) {
    return true;
  }
  if (typeof root.db === 'object' && root.db !== null && Array.isArray((root.db as AegisDb).entries)) {
    return true;
  }
  return false;
}

export async function parseAegisJson(
  rawJson: string,
  password: string | undefined,
  crypto: CryptoProvider
): Promise<ImportParseResult> {
  const root = JSON.parse(rawJson) as AegisRoot;

  // Plaintext Aegis JSON
  if (typeof root.db !== 'string') {
    return mapAegisEntries(root.db);
  }

  // Encrypted Aegis JSON
  if (!password) {
    return {
      format: 'aegis-encrypted',
      entries: [],
      warnings: [],
      requiresPassword: true
    };
  }

  if (!root.header || !root.header.slots || !root.header.params) {
    throw new Error('Aegis 加密文件缺少 header 参数');
  }

  const passwordBytes = utf8ToBytes(password);
  let masterKey: Uint8Array | null = null;

  for (let i = 0; i < root.header.slots.length; i++) {
    const slot = root.header.slots[i];
    // Slot type 1 = password slot (Scrypt)
    if (slot.type !== 1 || !slot.salt || !slot.n || !slot.r || !slot.p) {
      continue;
    }
    const derivedKey = scryptSync(passwordBytes, hexDecode(slot.salt), slot.n, slot.r, slot.p, 32);
    try {
      masterKey = await crypto.aesGcmDecrypt(
        derivedKey,
        hexDecode(slot.key),
        hexDecode(slot.key_params.nonce),
        hexDecode(slot.key_params.tag)
      );
      break;
    } catch {
      // Try next password slot if present
    }
  }

  if (!masterKey) {
    throw new Error('Aegis 加密文件解密失败：密码错误');
  }

  const dbCiphertext = base64Decode(root.db);
  const dbPlainBytes = await crypto.aesGcmDecrypt(
    masterKey,
    dbCiphertext,
    hexDecode(root.header.params.nonce),
    hexDecode(root.header.params.tag)
  );

  const db = JSON.parse(bytesToUtf8(dbPlainBytes)) as AegisDb;
  const result = mapAegisEntries(db);
  result.format = 'aegis-encrypted';
  return result;
}

export function exportAegisPlainJson(entries: OtpEntryInput[]): string {
  const aegisEntries: AegisEntry[] = [];
  for (let i = 0; i < entries.length; i++) {
    const e = entries[i];
    aegisEntries.push({
      type: e.type.toLowerCase(),
      name: e.accountName,
      issuer: e.issuer,
      note: e.note || '',
      groups: e.groupName ? [e.groupName] : [],
      info: {
        secret: normalizeBase32(e.secret),
        algo: e.algorithm,
        digits: e.digits,
        period: e.period,
        counter: e.counter
      }
    });
  }

  const root: AegisRoot = {
    version: 1,
    header: {
      slots: null,
      params: null
    },
    db: {
      version: 2,
      entries: aegisEntries
    }
  };

  return JSON.stringify(root, null, 2);
}
