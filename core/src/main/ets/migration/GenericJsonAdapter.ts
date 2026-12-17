/**
 * Flexible generic JSON authenticator importer.
 * Supports Authen, andOTP, Raivo OTP, Stratum / Authenticator Pro, FreeOTP+,
 * and arbitrary third-party JSON exports containing account lists or single entries.
 */

import { base32Encode, isValidBase32, normalizeBase32 } from '../crypto/Encoding';
import { resolveBrandVisual } from '../models/BrandIcons';
import type { ImportParseResult, OtpAlgorithm, OtpEntryInput, OtpType } from '../models/OtpModels';
import { parseOtpAuthUri } from '../protocol/OtpAuthUri';

type JsonRecord = Record<string, unknown>;

const CONTAINER_KEYS: string[] = [
  'accounts',
  'entries',
  'items',
  'tokens',
  'authenticators',
  'services',
  'credentials',
  'secrets',
  'otps',
  'otp',
  'codes',
  'records',
  'list',
  'data',
  'vault',
  'db'
];

const NESTED_DETAIL_KEYS: string[] = ['info', 'otp', 'config', 'params', 'login', 'detail'];

function isRecord(val: unknown): val is JsonRecord {
  return typeof val === 'object' && val !== null && !Array.isArray(val);
}

function getFieldCI(obj: JsonRecord, aliases: string[]): unknown {
  const keys = Object.keys(obj);
  for (let a = 0; a < aliases.length; a++) {
    const target = aliases[a].toLowerCase();
    for (let k = 0; k < keys.length; k++) {
      if (keys[k].toLowerCase() === target) {
        const value = obj[keys[k]];
        if (value !== undefined && value !== null) {
          return value;
        }
      }
    }
  }
  return undefined;
}

function getStringCI(sources: JsonRecord[], aliases: string[]): string {
  for (let i = 0; i < sources.length; i++) {
    const val = getFieldCI(sources[i], aliases);
    if (typeof val === 'string') {
      const trimmed = val.trim();
      if (trimmed.length > 0) {
        return trimmed;
      }
    }
  }
  return '';
}

function getNumberCI(sources: JsonRecord[], aliases: string[]): number | undefined {
  for (let i = 0; i < sources.length; i++) {
    const val = getFieldCI(sources[i], aliases);
    if (typeof val === 'number' && !isNaN(val)) {
      return val;
    }
    if (typeof val === 'string' && val.trim().length > 0) {
      const parsed = Number(val.trim());
      if (!isNaN(parsed)) {
        return parsed;
      }
    }
  }
  return undefined;
}

function getRawCI(sources: JsonRecord[], aliases: string[]): unknown {
  for (let i = 0; i < sources.length; i++) {
    const val = getFieldCI(sources[i], aliases);
    if (val !== undefined && val !== null) {
      return val;
    }
  }
  return undefined;
}

function mapOtpType(raw: unknown): OtpType | null {
  if (raw === undefined || raw === null) {
    return 'TOTP';
  }
  if (typeof raw === 'number') {
    // Stratum / Authenticator Pro & Google numeric conventions: 1=HOTP, 2=TOTP, 4=Steam
    if (raw === 1) {
      return 'HOTP';
    }
    if (raw === 4) {
      return 'STEAM';
    }
    return 'TOTP';
  }
  const upper = String(raw).trim().toUpperCase();
  if (!upper || upper === 'TOTP' || upper === 'TIME' || upper === 'GOOGLE' || upper === 'STANDARD') {
    return 'TOTP';
  }
  if (upper === 'HOTP' || upper === 'COUNTER') {
    return 'HOTP';
  }
  if (upper === 'STEAM' || upper === 'STEAM_TOTP' || upper === 'STEAMGUARD') {
    return 'STEAM';
  }
  if (upper === 'MOTP' || upper === 'YANDEX') {
    return null;
  }
  return 'TOTP';
}

function mapAlgorithm(raw: unknown): OtpAlgorithm {
  if (raw === undefined || raw === null) {
    return 'SHA1';
  }
  if (typeof raw === 'number') {
    // Stratum / Authenticator Pro numeric enum: 0=SHA1, 1=SHA256, 2=SHA512
    if (raw === 1) {
      return 'SHA256';
    }
    if (raw === 2) {
      return 'SHA512';
    }
    return 'SHA1';
  }
  const upper = String(raw).trim().toUpperCase().replace(/-/g, '');
  if (upper === 'SHA256' || upper === 'HMACSHA256') {
    return 'SHA256';
  }
  if (upper === 'SHA512' || upper === 'HMACSHA512') {
    return 'SHA512';
  }
  return 'SHA1';
}

function extractByteArraySecret(raw: unknown): string | null {
  if (!Array.isArray(raw) || raw.length === 0) {
    return null;
  }
  const bytes = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) {
    const num = raw[i];
    if (typeof num !== 'number' || !isFinite(num) || num < -128 || num > 255) {
      return null;
    }
    bytes[i] = num < 0 ? (num + 256) & 0xff : num & 0xff;
  }
  return base32Encode(bytes);
}

function extractGroupName(sources: JsonRecord[]): string {
  const direct = getStringCI(sources, ['groupName', 'group_name', 'group', 'category', 'folder', 'folderName']);
  if (direct) {
    return direct;
  }
  const arr = getRawCI(sources, ['groups', 'tags', 'categories']);
  if (Array.isArray(arr)) {
    for (let i = 0; i < arr.length; i++) {
      const item = arr[i];
      if (typeof item === 'string' && item.trim().length > 0) {
        return item.trim();
      }
      if (isRecord(item)) {
        const name = getStringCI([item], ['name', 'title', 'label']);
        if (name) {
          return name;
        }
      }
    }
  }
  return '默认分组';
}

function collectSources(item: JsonRecord): JsonRecord[] {
  const sources: JsonRecord[] = [item];
  for (let i = 0; i < NESTED_DETAIL_KEYS.length; i++) {
    const nested = getFieldCI(item, [NESTED_DETAIL_KEYS[i]]);
    if (isRecord(nested)) {
      sources.push(nested);
    }
  }
  return sources;
}

function parseSingleJsonAccount(item: JsonRecord): OtpEntryInput | null {
  const sources = collectSources(item);

  // 1. Check if item contains a full otpauth:// URI
  const uriCandidate = getStringCI(sources, ['uri', 'otpauth', 'otpauthUri', 'otpauth_uri', 'url', 'otp', 'totp']);
  if (uriCandidate.toLowerCase().startsWith('otpauth://')) {
    const parsed = parseOtpAuthUri(uriCandidate);
    const extraIssuer = getStringCI(sources, ['issuer', 'issuerExt', 'issuerInt', 'service', 'serviceName', 'title']);
    const extraAccount = getStringCI(sources, [
      'accountName',
      'account_name',
      'account',
      'username',
      'user',
      'email',
      'name',
      'label'
    ]);
    const extraGroup = extractGroupName(sources);
    const extraNote = getStringCI(sources, ['note', 'notes', 'remark', 'description', 'memo']);

    if (!parsed.issuer && extraIssuer) {
      parsed.issuer = extraIssuer;
    }
    if (!parsed.accountName && extraAccount) {
      parsed.accountName = extraAccount;
    }
    if (extraGroup && extraGroup !== '默认分组') {
      parsed.groupName = extraGroup;
    }
    if (extraNote) {
      parsed.note = extraNote;
    }
    parsed.iconKey = resolveBrandVisual(parsed.issuer, parsed.accountName).iconKey;
    return parsed;
  }

  // 2. Extract secret (Base32 string, steam:// URI, otpauth:// URI, or FreeOTP+ byte array)
  const rawSecret = getRawCI(sources, [
    'secret',
    'secretKey',
    'secret_key',
    'otpSecret',
    'otp_secret',
    'totpSecret',
    'totp_secret',
    'key',
    'seed',
    'base32',
    'token'
  ]);

  let secret = '';
  let forcedSteam = false;
  if (typeof rawSecret === 'string') {
    const trimmedSecret = rawSecret.trim();
    if (!trimmedSecret) {
      return null;
    }
    if (trimmedSecret.toLowerCase().startsWith('otpauth://')) {
      return parseOtpAuthUri(trimmedSecret);
    }
    if (trimmedSecret.toLowerCase().startsWith('steam://')) {
      forcedSteam = true;
      secret = normalizeBase32(trimmedSecret.slice('steam://'.length));
    } else {
      secret = normalizeBase32(trimmedSecret);
    }
  } else {
    const fromBytes = extractByteArraySecret(rawSecret);
    if (!fromBytes) {
      return null;
    }
    secret = fromBytes;
  }

  if (!isValidBase32(secret)) {
    return null;
  }

  const rawType = getRawCI(sources, ['type', 'otpType', 'otp_type', 'tokenType', 'token_type', 'kind', 'mode']);
  const otpType: OtpType | null = forcedSteam ? 'STEAM' : mapOtpType(rawType);
  if (otpType === null) {
    return null;
  }

  let issuer = getStringCI(sources, [
    'issuer',
    'issuerExt',
    'issuerInt',
    'service',
    'serviceName',
    'service_name',
    'provider',
    'site',
    'website',
    'domain',
    'title',
    'origin'
  ]);
  let accountName = getStringCI(sources, [
    'accountName',
    'account_name',
    'account',
    'username',
    'userName',
    'user_name',
    'user',
    'email',
    'login',
    'name',
    'label'
  ]);

  // Split "Issuer:account" label when issuer is missing
  if (!issuer && accountName.indexOf(':') > 0) {
    const colonIdx = accountName.indexOf(':');
    issuer = accountName.slice(0, colonIdx).trim();
    accountName = accountName.slice(colonIdx + 1).trim();
  }
  if (!issuer) {
    issuer = accountName || '未命名账号';
  }

  const algorithm = mapAlgorithm(getRawCI(sources, ['algorithm', 'algo', 'hash', 'digest', 'hmac']));
  const rawDigits = getNumberCI(sources, ['digits', 'digit', 'length', 'codeLength', 'code_length']);
  const digits = otpType === 'STEAM'
    ? 5
    : (rawDigits !== undefined && rawDigits >= 5 && rawDigits <= 10 ? Math.floor(rawDigits) : 6);
  const rawPeriod = getNumberCI(sources, ['period', 'interval', 'timer', 'step', 'timeout', 'timeStep', 'time_step', 'duration']);
  const period = rawPeriod !== undefined && rawPeriod > 0 ? Math.floor(rawPeriod) : 30;
  const rawCounter = getNumberCI(sources, ['counter', 'hotpCounter', 'hotp_counter']);
  const counter = rawCounter !== undefined && rawCounter >= 0 ? Math.floor(rawCounter) : 0;

  const groupName = extractGroupName(sources);
  const note = getStringCI(sources, ['note', 'notes', 'remark', 'description', 'memo']);
  const explicitIcon = getStringCI(sources, ['iconKey', 'icon_key']);
  const iconKey = explicitIcon && explicitIcon !== 'default'
    ? explicitIcon
    : resolveBrandVisual(issuer, accountName).iconKey;

  return {
    type: otpType,
    issuer,
    accountName,
    secret,
    algorithm,
    digits,
    period,
    counter,
    groupName,
    note,
    iconKey
  };
}

function findAccountArray(root: unknown, depth: number = 0): JsonRecord[] | null {
  if (Array.isArray(root)) {
    const records: JsonRecord[] = [];
    for (let i = 0; i < root.length; i++) {
      if (isRecord(root[i])) {
        records.push(root[i] as JsonRecord);
      }
    }
    return records.length > 0 ? records : null;
  }

  if (!isRecord(root) || depth > 2) {
    return null;
  }

  // Prefer well-known container keys first
  for (let i = 0; i < CONTAINER_KEYS.length; i++) {
    const candidate = getFieldCI(root, [CONTAINER_KEYS[i]]);
    if (Array.isArray(candidate) && candidate.length > 0) {
      const records = findAccountArray(candidate, depth + 1);
      if (records && records.length > 0) {
        return records;
      }
    }
  }

  // Recurse into well-known nested objects (e.g. { data: { accounts: [...] } })
  for (let i = 0; i < CONTAINER_KEYS.length; i++) {
    const candidate = getFieldCI(root, [CONTAINER_KEYS[i]]);
    if (isRecord(candidate)) {
      const nested = findAccountArray(candidate, depth + 1);
      if (nested && nested.length > 0) {
        return nested;
      }
    }
  }

  // Fallback: inspect any array property on the root object that contains objects
  const allKeys = Object.keys(root);
  for (let i = 0; i < allKeys.length; i++) {
    const val = root[allKeys[i]];
    if (Array.isArray(val) && val.length > 0 && isRecord(val[0])) {
      const records = findAccountArray(val, depth + 1);
      if (records && records.length > 0) {
        return records;
      }
    }
  }

  // Finally check if the root object itself is a single account entry
  if (parseSingleJsonAccount(root) !== null) {
    return [root];
  }

  return null;
}

/**
 * Attempts to parse any third-party or custom JSON export into OtpEntryInput items.
 * Returns null if the JSON does not contain recognizable OTP accounts.
 */
export function parseGenericJson(parsed: unknown): ImportParseResult | null {
  const rawItems = findAccountArray(parsed);
  if (!rawItems || rawItems.length === 0) {
    return null;
  }

  const entries: OtpEntryInput[] = [];
  const warnings: string[] = [];

  for (let i = 0; i < rawItems.length; i++) {
    try {
      const entry = parseSingleJsonAccount(rawItems[i]);
      if (entry) {
        entries.push(entry);
      } else {
        warnings.push(`跳过第 ${i + 1} 条无法识别或密钥无效的记录`);
      }
    } catch (err) {
      warnings.push(`跳过第 ${i + 1} 条记录：${(err as Error).message}`);
    }
  }

  if (entries.length === 0) {
    return null;
  }

  return {
    format: 'generic-json',
    entries,
    warnings,
    requiresPassword: false
  };
}
