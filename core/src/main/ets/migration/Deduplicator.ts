/**
 * Import deduplication and conflict resolution engine.
 * - 'new': brand new account (selected by default)
 * - 'exact_duplicate': same secret fingerprint and same metadata (skipped)
 * - 'metadata_conflict': same secret fingerprint but different issuer/account/group (pending, skipped by default)
 * - 'name_conflict': same issuer+accountName but different secret fingerprint (possible re-bind; pending, skipped by default)
 * - Protects HOTP counter from rolling back during metadata updates.
 */

import { normalizeBase32 } from '../crypto/Encoding';
import type {
  ConflictResolution,
  DedupStatus,
  ImportDiffSummary,
  ImportPreviewItem,
  OtpAccount,
  OtpEntryInput
} from '../models/OtpModels';

export function buildSecretFingerprint(entry: OtpEntryInput): string {
  return `${entry.type}|${normalizeBase32(entry.secret)}|${entry.algorithm}|${entry.digits}|${entry.period}`;
}

function buildNameKey(entry: OtpEntryInput): string {
  const issuer = entry.issuer.trim().toLowerCase();
  const account = entry.accountName.trim().toLowerCase();
  if (!issuer && !account) {
    return '';
  }
  return `${issuer}\u0000${account}`;
}

function isSameMetadata(a: OtpEntryInput, b: OtpEntryInput): boolean {
  return (
    a.issuer.trim() === b.issuer.trim() &&
    a.accountName.trim() === b.accountName.trim() &&
    (a.groupName || '默认分组').trim() === (b.groupName || '默认分组').trim()
  );
}

export function diffImportEntries(
  incomingEntries: OtpEntryInput[],
  existingAccounts: OtpAccount[]
): ImportDiffSummary {
  const existingByFp = new Map<string, OtpAccount>();
  const existingByName = new Map<string, OtpAccount>();

  for (let i = 0; i < existingAccounts.length; i++) {
    const acc = existingAccounts[i];
    if (acc.deletedAt !== null) {
      continue;
    }
    existingByFp.set(buildSecretFingerprint(acc), acc);
    const nk = buildNameKey(acc);
    if (nk && !existingByName.has(nk)) {
      existingByName.set(nk, acc);
    }
  }

  const seenInBatch = new Set<string>();
  const items: ImportPreviewItem[] = [];
  let newCount = 0;
  let duplicateCount = 0;
  let conflictCount = 0;
  let batchDuplicateCount = 0;

  for (let i = 0; i < incomingEntries.length; i++) {
    const incoming = incomingEntries[i];
    const fp = buildSecretFingerprint(incoming);
    const nk = buildNameKey(incoming);

    if (seenInBatch.has(fp)) {
      items.push({
        index: i,
        incoming,
        status: 'exact_duplicate',
        existingAccount: existingByFp.get(fp),
        selected: false,
        resolution: 'skip'
      });
      duplicateCount++;
      batchDuplicateCount++;
      continue;
    }
    seenInBatch.add(fp);

    const existingSameFp = existingByFp.get(fp);
    const existingSameName = nk ? existingByName.get(nk) : undefined;

    let status: DedupStatus;
    let selected: boolean;
    let resolution: ConflictResolution;
    let matchedExisting: OtpAccount | undefined;

    if (existingSameFp) {
      matchedExisting = existingSameFp;
      if (isSameMetadata(incoming, existingSameFp)) {
        status = 'exact_duplicate';
        selected = false;
        resolution = 'skip';
        duplicateCount++;
      } else {
        status = 'metadata_conflict';
        selected = false;
        resolution = 'skip';
        conflictCount++;
      }
    } else if (existingSameName) {
      matchedExisting = existingSameName;
      status = 'name_conflict';
      selected = false;
      resolution = 'skip';
      conflictCount++;
    } else {
      status = 'new';
      selected = true;
      resolution = 'keep_both';
      newCount++;
    }

    items.push({
      index: i,
      incoming,
      status,
      existingAccount: matchedExisting,
      selected,
      resolution
    });
  }

  return {
    items,
    newCount,
    duplicateCount,
    conflictCount,
    batchDuplicateCount
  };
}

export interface AppliedImportPlan {
  toInsert: OtpEntryInput[];
  toUpdate: OtpAccount[];
  skippedCount: number;
}

export function buildImportApplyPlan(previewItems: ImportPreviewItem[], nowMs: number = Date.now()): AppliedImportPlan {
  const toInsert: OtpEntryInput[] = [];
  const toUpdate: OtpAccount[] = [];
  let skippedCount = 0;

  for (let i = 0; i < previewItems.length; i++) {
    const item = previewItems[i];
    if (!item.selected || item.resolution === 'skip') {
      skippedCount++;
      continue;
    }

    if (item.status === 'new' || item.resolution === 'keep_both') {
      toInsert.push(item.incoming);
    } else if (item.resolution === 'overwrite' && item.existingAccount) {
      // Metadata update: preserve ID, pin, sortOrder, createdAt, and never roll back HOTP counter!
      const safeCounter =
        item.existingAccount.type === 'HOTP'
          ? Math.max(item.existingAccount.counter, item.incoming.counter)
          : item.incoming.counter;

      const updated: OtpAccount = {
        id: item.existingAccount.id,
        type: item.existingAccount.type,
        issuer: item.incoming.issuer,
        accountName: item.incoming.accountName,
        secret: normalizeBase32(item.existingAccount.secret),
        algorithm: item.existingAccount.algorithm,
        digits: item.existingAccount.digits,
        period: item.existingAccount.period,
        counter: safeCounter,
        groupName: item.incoming.groupName || item.existingAccount.groupName,
        note: item.incoming.note !== undefined && item.incoming.note !== '' ? item.incoming.note : item.existingAccount.note,
        iconKey: item.incoming.iconKey && item.incoming.iconKey !== 'default'
          ? item.incoming.iconKey
          : item.existingAccount.iconKey,
        isPinned: item.existingAccount.isPinned,
        sortOrder: item.existingAccount.sortOrder,
        createdAt: item.existingAccount.createdAt,
        updatedAt: nowMs,
        deletedAt: null
      };
      toUpdate.push(updated);
    } else if (item.resolution === 'replace_secret' && item.existingAccount) {
      // Explicit secret replacement for name_conflict (re-bound 2FA)
      const replaced: OtpAccount = {
        id: item.existingAccount.id,
        type: item.incoming.type,
        issuer: item.incoming.issuer || item.existingAccount.issuer,
        accountName: item.incoming.accountName || item.existingAccount.accountName,
        secret: normalizeBase32(item.incoming.secret),
        algorithm: item.incoming.algorithm,
        digits: item.incoming.digits,
        period: item.incoming.period,
        counter: item.incoming.counter,
        groupName: item.incoming.groupName || item.existingAccount.groupName,
        note: item.incoming.note || item.existingAccount.note,
        iconKey: item.incoming.iconKey && item.incoming.iconKey !== 'default'
          ? item.incoming.iconKey
          : item.existingAccount.iconKey,
        isPinned: item.existingAccount.isPinned,
        sortOrder: item.existingAccount.sortOrder,
        createdAt: item.existingAccount.createdAt,
        updatedAt: nowMs,
        deletedAt: null
      };
      toUpdate.push(replaced);
    } else {
      skippedCount++;
    }
  }

  return { toInsert, toUpdate, skippedCount };
}
