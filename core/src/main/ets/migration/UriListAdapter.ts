/**
 * Plaintext URI list adapter (one otpauth:// or otpauth-migration:// per line).
 * Compatible with Ente Auth, FreeOTP+, Stratum/Authenticator Pro, and clipboard text export.
 */

import type { ImportParseResult, OtpEntryInput } from '../models/OtpModels';
import { buildOtpAuthUri, parseOtpAuthUri } from '../protocol/OtpAuthUri';
import { decodeGoogleMigrationUri } from '../protocol/GoogleMigration';

export function exportUriListText(entries: OtpEntryInput[]): string {
  const lines: string[] = [];
  for (let i = 0; i < entries.length; i++) {
    lines.push(buildOtpAuthUri(entries[i]));
  }
  return lines.join('\n');
}

export function parseUriListText(rawText: string): ImportParseResult {
  const lines = rawText.split(/\r?\n/);
  const entries: OtpEntryInput[] = [];
  const warnings: string[] = [];
  let hasGoogleMigration = false;
  let batchId: number | undefined;
  let batchIndex: number | undefined;
  let batchSize: number | undefined;

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (!line || line.startsWith('#')) {
      continue;
    }
    const lower = line.toLowerCase();
    if (lower.startsWith('otpauth-migration://')) {
      hasGoogleMigration = true;
      try {
        const chunk = decodeGoogleMigrationUri(line);
        for (let j = 0; j < chunk.entries.length; j++) {
          entries.push(chunk.entries[j]);
        }
        for (let j = 0; j < chunk.warnings.length; j++) {
          warnings.push(chunk.warnings[j]);
        }
        batchId = chunk.batchId;
        batchIndex = chunk.batchIndex;
        batchSize = chunk.batchSize;
      } catch (err) {
        warnings.push(`第 ${i + 1} 行 Google 迁移链接解析失败: ${(err as Error).message}`);
      }
    } else if (lower.startsWith('otpauth://')) {
      try {
        entries.push(parseOtpAuthUri(line));
      } catch (err) {
        warnings.push(`第 ${i + 1} 行 URI 解析失败: ${(err as Error).message}`);
      }
    }
  }

  return {
    format: hasGoogleMigration ? 'google-migration' : 'otpauth-uri',
    entries,
    warnings,
    requiresPassword: false,
    batchId,
    batchIndex,
    batchSize
  };
}
