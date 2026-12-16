/**
 * Bitwarden / Vaultwarden JSON and CSV importer.
 */

import { isValidBase32, normalizeBase32 } from '../crypto/Encoding';
import { resolveBrandVisual } from '../models/BrandIcons';
import type { ImportParseResult, OtpEntryInput } from '../models/OtpModels';
import { parseOtpAuthUri } from '../protocol/OtpAuthUri';
import { parseCsv } from './CsvParser';

interface BitwardenFolder {
  id: string;
  name: string;
}

interface BitwardenLogin {
  username?: string | null;
  totp?: string | null;
}

interface BitwardenItem {
  name?: string;
  folderId?: string | null;
  notes?: string | null;
  login?: BitwardenLogin | null;
}

interface BitwardenRoot {
  encrypted?: boolean;
  folders?: BitwardenFolder[];
  items?: BitwardenItem[];
}

function parseTotpField(
  rawTotp: string,
  fallbackIssuer: string,
  fallbackAccount: string,
  groupName: string,
  note: string
): OtpEntryInput | null {
  const trimmed = rawTotp.trim();
  if (!trimmed) {
    return null;
  }

  if (trimmed.toLowerCase().startsWith('otpauth://')) {
    const parsed = parseOtpAuthUri(trimmed);
    if (!parsed.issuer && fallbackIssuer) {
      parsed.issuer = fallbackIssuer;
    }
    if (!parsed.accountName && fallbackAccount) {
      parsed.accountName = fallbackAccount;
    }
    parsed.groupName = groupName || parsed.groupName;
    parsed.note = note || parsed.note;
    parsed.iconKey = resolveBrandVisual(parsed.issuer, parsed.accountName).iconKey;
    return parsed;
  }

  // Handle Bitwarden steam://SECRET format
  if (trimmed.toLowerCase().startsWith('steam://')) {
    const secret = normalizeBase32(trimmed.slice('steam://'.length));
    if (!isValidBase32(secret)) {
      return null;
    }
    return {
      type: 'STEAM',
      issuer: fallbackIssuer || 'Steam',
      accountName: fallbackAccount,
      secret,
      algorithm: 'SHA1',
      digits: 5,
      period: 30,
      counter: 0,
      groupName: groupName || '默认分组',
      note,
      iconKey: 'steam'
    };
  }

  const secret = normalizeBase32(trimmed);
  if (!isValidBase32(secret)) {
    return null;
  }
  const visual = resolveBrandVisual(fallbackIssuer, fallbackAccount);
  return {
    type: 'TOTP',
    issuer: fallbackIssuer,
    accountName: fallbackAccount,
    secret,
    algorithm: 'SHA1',
    digits: 6,
    period: 30,
    counter: 0,
    groupName: groupName || '默认分组',
    note,
    iconKey: visual.iconKey
  };
}

export function isBitwardenJson(jsonObj: object): boolean {
  const root = jsonObj as BitwardenRoot;
  return Array.isArray(root.items);
}

export function parseBitwardenJson(rawJson: string): ImportParseResult {
  const root = JSON.parse(rawJson) as BitwardenRoot;
  if (root.encrypted) {
    throw new Error('暂不支持导入加密版 Bitwarden JSON，请在 Bitwarden 中选择未加密 JSON/CSV 导出');
  }

  const folderMap = new Map<string, string>();
  if (root.folders) {
    for (let i = 0; i < root.folders.length; i++) {
      folderMap.set(root.folders[i].id, root.folders[i].name);
    }
  }

  const entries: OtpEntryInput[] = [];
  const warnings: string[] = [];
  const items = root.items || [];

  for (let i = 0; i < items.length; i++) {
    const item = items[i];
    if (!item.login || !item.login.totp) {
      continue;
    }
    const groupName = (item.folderId && folderMap.get(item.folderId)) || '默认分组';
    try {
      const parsed = parseTotpField(
        item.login.totp,
        (item.name || '').trim(),
        (item.login.username || '').trim(),
        groupName,
        (item.notes || '').trim()
      );
      if (parsed) {
        entries.push(parsed);
      } else {
        warnings.push(`跳过无效 Bitwarden TOTP 条目: ${item.name || ''}`);
      }
    } catch (err) {
      warnings.push(`解析 Bitwarden 条目失败 (${item.name || ''}): ${(err as Error).message}`);
    }
  }

  return {
    format: 'bitwarden-json',
    entries,
    warnings,
    requiresPassword: false
  };
}

export function parseBitwardenCsv(rawCsv: string): ImportParseResult {
  const rows = parseCsv(rawCsv);
  if (rows.length < 2) {
    return { format: 'bitwarden-csv', entries: [], warnings: [], requiresPassword: false };
  }

  const header = rows[0].map((h: string) => h.trim().toLowerCase());
  const folderIdx = header.indexOf('folder');
  const nameIdx = header.indexOf('name');
  const userIdx = header.indexOf('login_username');
  const totpIdx = header.indexOf('login_totp');
  const notesIdx = header.indexOf('notes');

  if (totpIdx < 0) {
    throw new Error('CSV 中未找到 login_totp 列');
  }

  const entries: OtpEntryInput[] = [];
  const warnings: string[] = [];

  for (let i = 1; i < rows.length; i++) {
    const row = rows[i];
    const totpVal = (row[totpIdx] || '').trim();
    if (!totpVal) {
      continue;
    }
    const issuer = nameIdx >= 0 ? (row[nameIdx] || '').trim() : '';
    const account = userIdx >= 0 ? (row[userIdx] || '').trim() : '';
    const groupName = (folderIdx >= 0 && row[folderIdx] ? row[folderIdx].trim() : '') || '默认分组';
    const note = notesIdx >= 0 ? (row[notesIdx] || '').trim() : '';

    try {
      const parsed = parseTotpField(totpVal, issuer, account, groupName, note);
      if (parsed) {
        entries.push(parsed);
      } else {
        warnings.push(`第 ${i + 1} 行 Bitwarden CSV TOTP 无效`);
      }
    } catch (err) {
      warnings.push(`第 ${i + 1} 行解析失败: ${(err as Error).message}`);
    }
  }

  return {
    format: 'bitwarden-csv',
    entries,
    warnings,
    requiresPassword: false
  };
}
