/**
 * Cloud sync vault snapshot codec supporting dual encryption modes:
 * - 'cloud_auto': relies on Huawei Cloud Space Encrypted String field encryption.
 * - 'passphrase_e2ee': adds client-side PBKDF2-HMAC-SHA256 + AES-256-GCM zero-knowledge encryption.
 *
 * Written in strict ArkTS-compatible TypeScript with zero platform dependencies.
 */

import type { CryptoProvider } from '../crypto/CryptoProvider';
import { base64Decode, base64Encode, bytesToUtf8, utf8ToBytes } from '../crypto/Encoding';
import type { OtpAccount, OtpAlgorithm, OtpType } from '../models/OtpModels';

export type CloudSyncEncMode = 'cloud_auto' | 'passphrase_e2ee';

export const CLOUD_SYNC_SCHEMA_VERSION = 1;
export const CLOUD_VAULT_ID = 'primary_vault';
export const MIN_CLOUD_SYNC_PASSPHRASE_LENGTH = 8;
const CLOUD_E2EE_AAD = 'zhihu2fa-cloud-sync-v1';
const DEFAULT_CLOUD_PBKDF2_ITERATIONS = 200000;

export interface DeletedTombstone {
  id: string;
  deletedAt: number;
}

export interface CloudVaultSnapshot {
  schemaVer: number;
  exportedAt: number;
  accounts: OtpAccount[];
  groups: string[];
  defaultGroupDismissed: boolean;
  tombstones: DeletedTombstone[];
}

interface CloudAutoEnvelope {
  v: number;
  mode: 'cloud_auto';
  snapshot: CloudVaultSnapshot;
}

interface CloudE2eeEnvelope {
  v: number;
  mode: 'passphrase_e2ee';
  kdf: string;
  iter: number;
  salt: string;
  iv: string;
  tag: string;
  ct: string;
}

interface GenericEnvelopeHeader {
  v?: number;
  mode?: string;
}

export type CloudPayloadDecodeStatus =
  | 'ok'
  | 'needs_passphrase'
  | 'wrong_passphrase'
  | 'corrupted';

export interface CloudPayloadDecodeResult {
  status: CloudPayloadDecodeStatus;
  mode: CloudSyncEncMode | 'unknown';
  snapshot: CloudVaultSnapshot | null;
}

function sanitizeAccount(raw: OtpAccount): OtpAccount | null {
  if (!raw || typeof raw.id !== 'string' || !raw.id || typeof raw.secret !== 'string' || !raw.secret) {
    return null;
  }
  const typeVal: OtpType =
    raw.type === 'HOTP' || raw.type === 'STEAM' || raw.type === 'TOTP' ? raw.type : 'TOTP';
  const algVal: OtpAlgorithm =
    raw.algorithm === 'SHA256' || raw.algorithm === 'SHA512' || raw.algorithm === 'SHA1'
      ? raw.algorithm
      : 'SHA1';
  return {
    id: raw.id,
    type: typeVal,
    issuer: typeof raw.issuer === 'string' ? raw.issuer : '',
    accountName: typeof raw.accountName === 'string' ? raw.accountName : '',
    secret: raw.secret,
    algorithm: algVal,
    digits: typeof raw.digits === 'number' && raw.digits > 0 ? raw.digits : (typeVal === 'STEAM' ? 5 : 6),
    period: typeof raw.period === 'number' && raw.period > 0 ? raw.period : 30,
    counter: typeof raw.counter === 'number' && raw.counter >= 0 ? raw.counter : 0,
    groupName: typeof raw.groupName === 'string' ? raw.groupName : '',
    note: typeof raw.note === 'string' ? raw.note : '',
    iconKey: typeof raw.iconKey === 'string' ? raw.iconKey : 'default',
    isPinned: Boolean(raw.isPinned),
    sortOrder: typeof raw.sortOrder === 'number' ? raw.sortOrder : 0,
    createdAt: typeof raw.createdAt === 'number' ? raw.createdAt : 0,
    updatedAt: typeof raw.updatedAt === 'number' ? raw.updatedAt : 0,
    deletedAt: typeof raw.deletedAt === 'number' ? raw.deletedAt : null
  };
}

function sanitizeSnapshot(raw: CloudVaultSnapshot): CloudVaultSnapshot {
  const accounts: OtpAccount[] = [];
  if (raw && Array.isArray(raw.accounts)) {
    for (let i = 0; i < raw.accounts.length; i++) {
      const cleaned = sanitizeAccount(raw.accounts[i]);
      if (cleaned !== null) {
        accounts.push(cleaned);
      }
    }
  }
  const groups: string[] = [];
  if (raw && Array.isArray(raw.groups)) {
    for (let i = 0; i < raw.groups.length; i++) {
      const g = raw.groups[i];
      if (typeof g === 'string' && g.trim().length > 0 && groups.indexOf(g.trim()) < 0) {
        groups.push(g.trim());
      }
    }
  }
  const tombstones: DeletedTombstone[] = [];
  if (raw && Array.isArray(raw.tombstones)) {
    for (let i = 0; i < raw.tombstones.length; i++) {
      const t = raw.tombstones[i];
      if (t && typeof t.id === 'string' && t.id.length > 0 && typeof t.deletedAt === 'number') {
        tombstones.push({ id: t.id, deletedAt: t.deletedAt });
      }
    }
  }
  return {
    schemaVer: typeof raw?.schemaVer === 'number' ? raw.schemaVer : CLOUD_SYNC_SCHEMA_VERSION,
    exportedAt: typeof raw?.exportedAt === 'number' ? raw.exportedAt : 0,
    accounts,
    groups,
    defaultGroupDismissed: Boolean(raw?.defaultGroupDismissed),
    tombstones
  };
}

export function inspectCloudPayloadMode(rawPayload: string): CloudSyncEncMode | 'unknown' {
  if (!rawPayload || rawPayload.trim().length === 0) {
    return 'unknown';
  }
  try {
    const parsed = JSON.parse(rawPayload) as GenericEnvelopeHeader;
    if (parsed.mode === 'cloud_auto') {
      return 'cloud_auto';
    }
    if (parsed.mode === 'passphrase_e2ee') {
      return 'passphrase_e2ee';
    }
    return 'unknown';
  } catch {
    return 'unknown';
  }
}

export async function encodeCloudVaultPayload(
  snapshot: CloudVaultSnapshot,
  mode: CloudSyncEncMode,
  crypto: CryptoProvider,
  passphrase?: string,
  iterations: number = DEFAULT_CLOUD_PBKDF2_ITERATIONS
): Promise<string> {
  const cleaned = sanitizeSnapshot(snapshot);
  if (mode === 'cloud_auto') {
    const env: CloudAutoEnvelope = {
      v: CLOUD_SYNC_SCHEMA_VERSION,
      mode: 'cloud_auto',
      snapshot: cleaned
    };
    return JSON.stringify(env);
  }

  if (!passphrase || passphrase.length < MIN_CLOUD_SYNC_PASSPHRASE_LENGTH) {
    throw new Error(`同步口令长度不能少于 ${MIN_CLOUD_SYNC_PASSPHRASE_LENGTH} 位`);
  }

  const salt = await crypto.randomBytes(16);
  const iv = await crypto.randomBytes(12);
  const key = await crypto.pbkdf2Sha256(utf8ToBytes(passphrase), salt, iterations, 32);
  const plainBytes = utf8ToBytes(JSON.stringify(cleaned));
  const encrypted = await crypto.aesGcmEncrypt(key, plainBytes, iv, utf8ToBytes(CLOUD_E2EE_AAD));

  const env: CloudE2eeEnvelope = {
    v: CLOUD_SYNC_SCHEMA_VERSION,
    mode: 'passphrase_e2ee',
    kdf: 'PBKDF2-SHA256',
    iter: iterations,
    salt: base64Encode(salt),
    iv: base64Encode(iv),
    tag: base64Encode(encrypted.authTag),
    ct: base64Encode(encrypted.ciphertext)
  };
  return JSON.stringify(env);
}

export async function decodeCloudVaultPayload(
  rawPayload: string,
  crypto: CryptoProvider,
  passphrase?: string
): Promise<CloudPayloadDecodeResult> {
  if (!rawPayload || rawPayload.trim().length === 0) {
    return { status: 'corrupted', mode: 'unknown', snapshot: null };
  }

  let header: GenericEnvelopeHeader;
  try {
    header = JSON.parse(rawPayload) as GenericEnvelopeHeader;
  } catch {
    return { status: 'corrupted', mode: 'unknown', snapshot: null };
  }

  if (header.mode === 'cloud_auto') {
    try {
      const env = JSON.parse(rawPayload) as CloudAutoEnvelope;
      if (env.v !== CLOUD_SYNC_SCHEMA_VERSION || !env.snapshot) {
        return { status: 'corrupted', mode: 'cloud_auto', snapshot: null };
      }
      return {
        status: 'ok',
        mode: 'cloud_auto',
        snapshot: sanitizeSnapshot(env.snapshot)
      };
    } catch {
      return { status: 'corrupted', mode: 'cloud_auto', snapshot: null };
    }
  }

  if (header.mode === 'passphrase_e2ee') {
    if (!passphrase || passphrase.length === 0) {
      return { status: 'needs_passphrase', mode: 'passphrase_e2ee', snapshot: null };
    }
    try {
      const env = JSON.parse(rawPayload) as CloudE2eeEnvelope;
      if (env.v !== CLOUD_SYNC_SCHEMA_VERSION || env.kdf !== 'PBKDF2-SHA256') {
        return { status: 'corrupted', mode: 'passphrase_e2ee', snapshot: null };
      }
      const salt = base64Decode(env.salt);
      const iv = base64Decode(env.iv);
      const tag = base64Decode(env.tag);
      const ct = base64Decode(env.ct);
      const key = await crypto.pbkdf2Sha256(utf8ToBytes(passphrase), salt, env.iter, 32);
      const plainBytes = await crypto.aesGcmDecrypt(key, ct, iv, tag, utf8ToBytes(CLOUD_E2EE_AAD));
      const parsed = JSON.parse(bytesToUtf8(plainBytes)) as CloudVaultSnapshot;
      return {
        status: 'ok',
        mode: 'passphrase_e2ee',
        snapshot: sanitizeSnapshot(parsed)
      };
    } catch {
      return { status: 'wrong_passphrase', mode: 'passphrase_e2ee', snapshot: null };
    }
  }

  return { status: 'corrupted', mode: 'unknown', snapshot: null };
}
