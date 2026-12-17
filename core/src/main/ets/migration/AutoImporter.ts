/**
 * Smart automatic format detector & unified importer for pasted clipboard text or loaded files.
 */

import type { CryptoProvider } from '../crypto/CryptoProvider';
import { isValidBase32, normalizeBase32 } from '../crypto/Encoding';
import { createDefaultEntry } from '../models/OtpModels';
import type { ImportParseResult } from '../models/OtpModels';
import { isAegisJson, parseAegisJson } from './AegisAdapter';
import { isBitwardenJson, parseBitwardenCsv, parseBitwardenJson } from './BitwardenAdapter';
import { importEncryptedTextBackup, isZeroKeyEncryptedBackup } from './EncryptedTextBackup';
import { parseGenericJson } from './GenericJsonAdapter';
import { parseOnePasswordCsv } from './OnePasswordAdapter';
import { isTwoFasJson, parseTwoFasJson } from './TwoFasAdapter';
import { parseUriListText } from './UriListAdapter';
import { importPlainTextBackup, isZeroKeyBackupPayload } from './ZeroKeyBackupPayload';

export async function autoImportText(
  rawContent: string,
  crypto: CryptoProvider,
  password?: string
): Promise<ImportParseResult> {
  const trimmed = rawContent.replace(/^\uFEFF/, '').trim();
  if (!trimmed) {
    return {
      format: 'unknown',
      entries: [],
      warnings: ['输入内容为空'],
      requiresPassword: false
    };
  }

  // Match structured JSON (object or top-level array) before inspecting raw text.
  if (
    (trimmed.startsWith('{') && trimmed.endsWith('}')) ||
    (trimmed.startsWith('[') && trimmed.endsWith(']'))
  ) {
    let parsedJson: unknown = null;
    try {
      parsedJson = JSON.parse(trimmed) as unknown;
    } catch {
      parsedJson = null;
    }
    if (parsedJson !== null && typeof parsedJson === 'object') {
      if (!Array.isArray(parsedJson)) {
        const parsedObj = parsedJson as object;
        if (isZeroKeyBackupPayload(parsedObj)) {
          return importPlainTextBackup(parsedObj);
        }
        if (isAegisJson(parsedObj)) {
          return parseAegisJson(trimmed, password, crypto);
        }
        if (isTwoFasJson(parsedObj)) {
          return parseTwoFasJson(trimmed, password, crypto);
        }
        if (isBitwardenJson(parsedObj)) {
          const bwResult = parseBitwardenJson(trimmed);
          if (bwResult.entries.length > 0) {
            return bwResult;
          }
          const genericFallback = parseGenericJson(parsedJson);
          if (genericFallback !== null) {
            return genericFallback;
          }
          return bwResult;
        }
      }
      const genericResult = parseGenericJson(parsedJson);
      if (genericResult !== null) {
        return genericResult;
      }
    }
  }

  if (isZeroKeyEncryptedBackup(trimmed)) {
    return importEncryptedTextBackup(trimmed, password, crypto);
  }

  // 3. otpauth:// or otpauth-migration:// URI list (single or multiline)
  const lower = trimmed.toLowerCase();
  if (lower.includes('otpauth://') || lower.includes('otpauth-migration://')) {
    // Distinguish CSV containing otpauth:// from pure URI list
    const firstLine = trimmed.split(/\r?\n/)[0].toLowerCase();
    if (firstLine.includes(',') && firstLine.includes('login_totp')) {
      return parseBitwardenCsv(trimmed);
    }
    if (firstLine.includes(',') && (firstLine.includes('title') || firstLine.includes('one-time'))) {
      return parseOnePasswordCsv(trimmed);
    }
    return parseUriListText(trimmed);
  }

  // 4. CSV exports without otpauth:// prefix (bare Base32 secrets)
  const firstLineLower = trimmed.split(/\r?\n/)[0].toLowerCase();
  if (firstLineLower.includes(',')) {
    if (firstLineLower.includes('login_totp')) {
      return parseBitwardenCsv(trimmed);
    }
    if (
      firstLineLower.includes('title') &&
      (firstLineLower.includes('one-time') || firstLineLower.includes('otp') || firstLineLower.includes('username'))
    ) {
      return parseOnePasswordCsv(trimmed);
    }
  }

  // 5. Raw single Base32 secret string (16..128 chars)
  const normalized = normalizeBase32(trimmed);
  if (normalized.length >= 16 && normalized.length <= 128 && isValidBase32(normalized)) {
    const entry = createDefaultEntry(normalized);
    return {
      format: 'raw-secret',
      entries: [entry],
      warnings: ['识别为纯密钥，请补充服务名称和账号名'],
      requiresPassword: false
    };
  }

  return {
    format: 'unknown',
    entries: [],
    warnings: ['未能识别该数据格式，支持：本应用备份、otpauth://、Google迁移码、Aegis、2FAS、Bitwarden、1Password 及通用 JSON'],
    requiresPassword: false
  };
}
