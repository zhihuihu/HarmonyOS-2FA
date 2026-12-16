/**
 * 1Password CSV importer.
 * Recognizes OTP columns (e.g., "one-time password", "otp", "totp") or cells containing otpauth:// URIs.
 */

import { isValidBase32, normalizeBase32 } from '../crypto/Encoding';
import { resolveBrandVisual } from '../models/BrandIcons';
import type { ImportParseResult, OtpEntryInput } from '../models/OtpModels';
import { parseOtpAuthUri } from '../protocol/OtpAuthUri';
import { parseCsv } from './CsvParser';

export function parseOnePasswordCsv(rawCsv: string): ImportParseResult {
  const rows = parseCsv(rawCsv);
  if (rows.length < 2) {
    return { format: '1password-csv', entries: [], warnings: [], requiresPassword: false };
  }

  const header = rows[0].map((h: string) => h.trim().toLowerCase());
  const titleIdx = header.indexOf('title');
  const userIdx = header.indexOf('username');
  const notesIdx = header.indexOf('notes');

  const otpColIndices: number[] = [];
  for (let i = 0; i < header.length; i++) {
    const col = header[i];
    if (col.includes('one-time') || col === 'otp' || col === 'totp' || col.includes('otpauth')) {
      otpColIndices.push(i);
    }
  }

  const entries: OtpEntryInput[] = [];
  const warnings: string[] = [];

  for (let r = 1; r < rows.length; r++) {
    const row = rows[r];
    const title = titleIdx >= 0 ? (row[titleIdx] || '').trim() : '';
    const username = userIdx >= 0 ? (row[userIdx] || '').trim() : '';
    const note = notesIdx >= 0 ? (row[notesIdx] || '').trim() : '';

    let rawOtp = '';
    for (let c = 0; c < otpColIndices.length; c++) {
      const val = (row[otpColIndices[c]] || '').trim();
      if (val) {
        rawOtp = val;
        break;
      }
    }

    // Fallback scan for otpauth:// anywhere in the row
    if (!rawOtp) {
      for (let c = 0; c < row.length; c++) {
        const val = (row[c] || '').trim();
        if (val.toLowerCase().startsWith('otpauth://')) {
          rawOtp = val;
          break;
        }
      }
    }

    if (!rawOtp) {
      continue;
    }

    try {
      if (rawOtp.toLowerCase().startsWith('otpauth://')) {
        const parsed = parseOtpAuthUri(rawOtp);
        if (!parsed.issuer && title) {
          parsed.issuer = title;
        }
        if (!parsed.accountName && username) {
          parsed.accountName = username;
        }
        parsed.note = note;
        parsed.iconKey = resolveBrandVisual(parsed.issuer, parsed.accountName).iconKey;
        entries.push(parsed);
      } else {
        const secret = normalizeBase32(rawOtp);
        if (isValidBase32(secret)) {
          const visual = resolveBrandVisual(title, username);
          entries.push({
            type: 'TOTP',
            issuer: title,
            accountName: username,
            secret,
            algorithm: 'SHA1',
            digits: 6,
            period: 30,
            counter: 0,
            groupName: '默认分组',
            note,
            iconKey: visual.iconKey
          });
        } else {
          warnings.push(`第 ${r + 1} 行 1Password CSV 包含无法识别的 OTP 字段`);
        }
      }
    } catch (err) {
      warnings.push(`第 ${r + 1} 行解析失败: ${(err as Error).message}`);
    }
  }

  return {
    format: '1password-csv',
    entries,
    warnings,
    requiresPassword: false
  };
}
