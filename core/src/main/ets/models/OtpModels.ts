/**
 * Core domain models for ZeroKey 2FA (零钥 2FA).
 * Written in strict ArkTS-compatible TypeScript with zero platform dependencies.
 */

export type OtpType = 'TOTP' | 'HOTP' | 'STEAM';

export type OtpAlgorithm = 'SHA1' | 'SHA256' | 'SHA512';

export interface OtpEntryInput {
  type: OtpType;
  issuer: string;
  accountName: string;
  /** Canonical uppercase Base32 secret (no whitespace, no padding required) */
  secret: string;
  algorithm: OtpAlgorithm;
  digits: number;
  period: number;
  counter: number;
  groupName?: string;
  note?: string;
  iconKey?: string;
}

export interface OtpAccount extends OtpEntryInput {
  id: string;
  groupName: string;
  note: string;
  iconKey: string;
  isPinned: boolean;
  sortOrder: number;
  createdAt: number;
  updatedAt: number;
  /** Non-null unix timestamp (ms) when soft-deleted into Recycle Bin */
  deletedAt: number | null;
}

export interface OtpCodeSnapshot {
  code: string;
  formattedCode: string;
  nextCode: string;
  formattedNextCode: string;
  remainingSeconds: number;
  period: number;
  progress: number;
  counter: number;
}

export type ImportSourceFormat =
  | 'zerokey-encrypted'
  | 'zerokey-plain'
  | 'otpauth-uri'
  | 'google-migration'
  | 'aegis-plain'
  | 'aegis-encrypted'
  | '2fas-plain'
  | '2fas-encrypted'
  | 'bitwarden-json'
  | 'bitwarden-csv'
  | '1password-csv'
  | 'generic-json'
  | 'raw-secret'
  | 'unknown';

export interface ImportParseResult {
  format: ImportSourceFormat;
  entries: OtpEntryInput[];
  warnings: string[];
  requiresPassword: boolean;
  /** For Google Migration multi-QR scanning */
  batchId?: number;
  batchIndex?: number;
  batchSize?: number;
}

export type DedupStatus = 'new' | 'exact_duplicate' | 'metadata_conflict' | 'name_conflict';

export type ConflictResolution = 'skip' | 'overwrite' | 'keep_both' | 'replace_secret';

export interface ImportPreviewItem {
  index: number;
  incoming: OtpEntryInput;
  status: DedupStatus;
  existingAccount?: OtpAccount;
  selected: boolean;
  resolution: ConflictResolution;
}

export interface ImportDiffSummary {
  items: ImportPreviewItem[];
  newCount: number;
  duplicateCount: number;
  conflictCount: number;
  batchDuplicateCount: number;
}

export function createDefaultEntry(secret: string): OtpEntryInput {
  return {
    type: 'TOTP',
    issuer: '',
    accountName: '',
    secret,
    algorithm: 'SHA1',
    digits: 6,
    period: 30,
    counter: 0,
    groupName: '默认分组',
    note: '',
    iconKey: 'default'
  };
}
