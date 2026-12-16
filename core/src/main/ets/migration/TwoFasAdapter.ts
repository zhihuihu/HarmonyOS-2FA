/**
 * 2FAS Auth (.2fas) JSON adapter (both plaintext and PBKDF2-HMAC-SHA256 + AES-256-GCM encrypted backups).
 */

import type { CryptoProvider } from '../crypto/CryptoProvider';
import {
  base64Decode,
  bytesToUtf8,
  isValidBase32,
  normalizeBase32,
  utf8ToBytes
} from '../crypto/Encoding';
import { resolveBrandVisual } from '../models/BrandIcons';
import type { ImportParseResult, OtpAlgorithm, OtpEntryInput, OtpType } from '../models/OtpModels';

interface TwoFasOtp {
  account?: string;
  issuer?: string;
  digits?: number;
  period?: number;
  algorithm?: string;
  counter?: number;
  tokenType?: string;
}

interface TwoFasService {
  name?: string;
  secret: string;
  otp?: TwoFasOtp;
  groupId?: string;
}

interface TwoFasGroup {
  id: string;
  name: string;
}

interface TwoFasRoot {
  schemaVersion?: number;
  appVersionName?: string;
  services?: TwoFasService[];
  servicesEncrypted?: string;
  groups?: TwoFasGroup[];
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

function mapTwoFasServices(services: TwoFasService[], groups: TwoFasGroup[] | undefined): ImportParseResult {
  const groupMap = new Map<string, string>();
  if (groups) {
    for (let i = 0; i < groups.length; i++) {
      groupMap.set(groups[i].id, groups[i].name);
    }
  }

  const entries: OtpEntryInput[] = [];
  const warnings: string[] = [];

  for (let i = 0; i < services.length; i++) {
    const svc = services[i];
    const secret = normalizeBase32(svc.secret || '');
    if (!isValidBase32(secret)) {
      warnings.push(`跳过无效密钥的 2FAS 条目: ${svc.name || ''}`);
      continue;
    }

    const otp = svc.otp || {};
    const rawType = (otp.tokenType || 'TOTP').toUpperCase();
    let type: OtpType = 'TOTP';
    if (rawType === 'HOTP') {
      type = 'HOTP';
    } else if (rawType === 'STEAM') {
      type = 'STEAM';
    }

    const issuer = (otp.issuer || svc.name || '').trim();
    const accountName = (otp.account || '').trim();
    const groupName = (svc.groupId && groupMap.get(svc.groupId)) || '默认分组';
    const visual = resolveBrandVisual(issuer, accountName);

    entries.push({
      type,
      issuer,
      accountName,
      secret,
      algorithm: mapAlgorithm(otp.algorithm),
      digits: otp.digits || (type === 'STEAM' ? 5 : 6),
      period: otp.period || 30,
      counter: otp.counter || 0,
      groupName,
      note: '',
      iconKey: visual.iconKey
    });
  }

  return {
    format: '2fas-plain',
    entries,
    warnings,
    requiresPassword: false
  };
}

export function isTwoFasJson(jsonObj: object): boolean {
  const root = jsonObj as TwoFasRoot;
  return (
    typeof root.schemaVersion === 'number' &&
    (Array.isArray(root.services) || typeof root.servicesEncrypted === 'string')
  );
}

export async function parseTwoFasJson(
  rawJson: string,
  password: string | undefined,
  crypto: CryptoProvider
): Promise<ImportParseResult> {
  const root = JSON.parse(rawJson) as TwoFasRoot;

  if (root.servicesEncrypted && root.servicesEncrypted.length > 0) {
    if (!password) {
      return {
        format: '2fas-encrypted',
        entries: [],
        warnings: [],
        requiresPassword: true
      };
    }

    // 2FAS encrypted payload format: "<base64(ciphertext+16byteTag)>:<base64(salt)>:<base64(iv)>"
    const parts = root.servicesEncrypted.split(':');
    if (parts.length !== 3) {
      throw new Error('2FAS 加密数据格式异常');
    }

    const combined = base64Decode(parts[0]);
    const salt = base64Decode(parts[1]);
    const iv = base64Decode(parts[2]);

    if (combined.length <= 16) {
      throw new Error('2FAS 密文长度不足');
    }

    const ciphertext = combined.slice(0, combined.length - 16);
    const authTag = combined.slice(combined.length - 16);
    const key = await crypto.pbkdf2Sha256(utf8ToBytes(password), salt, 10000, 32);

    let plainBytes: Uint8Array;
    try {
      plainBytes = await crypto.aesGcmDecrypt(key, ciphertext, iv, authTag);
    } catch {
      throw new Error('2FAS 加密备份解密失败：密码错误');
    }

    const services = JSON.parse(bytesToUtf8(plainBytes)) as TwoFasService[];
    const res = mapTwoFasServices(services, root.groups);
    res.format = '2fas-encrypted';
    return res;
  }

  return mapTwoFasServices(root.services || [], root.groups);
}
