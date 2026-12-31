/**
 * Deterministic two-way vault merger for cross-device cloud sync.
 *
 * Guarantees:
 * - Zero silent data loss when merging two devices.
 * - Deduplicates identical secrets scanned independently on two devices.
 * - HOTP counter monotonically advances via Math.max(local, remote).
 * - Preserves 30-day Recycle Bin soft-deletes and 90-day permanent-delete tombstones.
 * - Unions custom groups without dropping active account group references.
 */

import { buildSecretFingerprint } from '../migration/Deduplicator';
import type { OtpAccount } from '../models/OtpModels';
import { CLOUD_SYNC_SCHEMA_VERSION } from './VaultSyncPayload';
import type { CloudVaultSnapshot, DeletedTombstone } from './VaultSyncPayload';

const RECYCLE_RETENTION_MS = 30 * 24 * 60 * 60 * 1000;
const TOMBSTONE_RETENTION_MS = 90 * 24 * 60 * 60 * 1000;

export interface VaultMergeResult {
  merged: CloudVaultSnapshot;
  localChanged: boolean;
  remoteNeedsPush: boolean;
}

function effectiveTimestamp(acc: OtpAccount): number {
  const deletedTs = acc.deletedAt !== null ? acc.deletedAt : 0;
  return acc.updatedAt >= deletedTs ? acc.updatedAt : deletedTs;
}

function cloneAccount(acc: OtpAccount): OtpAccount {
  return {
    id: acc.id,
    type: acc.type,
    issuer: acc.issuer,
    accountName: acc.accountName,
    secret: acc.secret,
    algorithm: acc.algorithm,
    digits: acc.digits,
    period: acc.period,
    counter: acc.counter,
    groupName: acc.groupName,
    note: acc.note,
    iconKey: acc.iconKey,
    isPinned: acc.isPinned,
    sortOrder: acc.sortOrder,
    createdAt: acc.createdAt,
    updatedAt: acc.updatedAt,
    deletedAt: acc.deletedAt
  };
}

function mergeAccountPair(a: OtpAccount, b: OtpAccount): OtpAccount {
  const tsA = effectiveTimestamp(a);
  const tsB = effectiveTimestamp(b);
  const winner = tsB > tsA ? b : a;
  const loser = tsB > tsA ? a : b;
  const merged = cloneAccount(winner);

  if (merged.type === 'HOTP') {
    merged.counter = Math.max(a.counter, b.counter);
  }
  const minCreated =
    a.createdAt > 0 && b.createdAt > 0
      ? Math.min(a.createdAt, b.createdAt)
      : Math.max(a.createdAt, b.createdAt);
  merged.createdAt = minCreated;

  // Preserve non-empty note or custom icon if winner left it blank
  if (!merged.note && loser.note) {
    merged.note = loser.note;
  }
  if ((!merged.iconKey || merged.iconKey === 'default') && loser.iconKey && loser.iconKey !== 'default') {
    merged.iconKey = loser.iconKey;
  }
  return merged;
}

function accountsEqual(a: OtpAccount, b: OtpAccount): boolean {
  return (
    a.id === b.id &&
    a.type === b.type &&
    a.issuer === b.issuer &&
    a.accountName === b.accountName &&
    a.secret === b.secret &&
    a.algorithm === b.algorithm &&
    a.digits === b.digits &&
    a.period === b.period &&
    a.counter === b.counter &&
    a.groupName === b.groupName &&
    a.note === b.note &&
    a.iconKey === b.iconKey &&
    a.isPinned === b.isPinned &&
    a.sortOrder === b.sortOrder &&
    a.createdAt === b.createdAt &&
    a.updatedAt === b.updatedAt &&
    a.deletedAt === b.deletedAt
  );
}

function snapshotsFunctionallyEqual(a: CloudVaultSnapshot, b: CloudVaultSnapshot): boolean {
  if (a.defaultGroupDismissed !== b.defaultGroupDismissed) {
    return false;
  }
  if (a.groups.length !== b.groups.length) {
    return false;
  }
  for (let i = 0; i < a.groups.length; i++) {
    if (a.groups[i] !== b.groups[i]) {
      return false;
    }
  }
  if (a.accounts.length !== b.accounts.length) {
    return false;
  }
  const mapB = new Map<string, OtpAccount>();
  for (let i = 0; i < b.accounts.length; i++) {
    mapB.set(b.accounts[i].id, b.accounts[i]);
  }
  for (let i = 0; i < a.accounts.length; i++) {
    const other = mapB.get(a.accounts[i].id);
    if (!other || !accountsEqual(a.accounts[i], other)) {
      return false;
    }
  }
  return true;
}

export function mergeCloudVaultSnapshots(
  local: CloudVaultSnapshot,
  remote: CloudVaultSnapshot,
  nowMs: number = Date.now()
): VaultMergeResult {
  // 1. Merge permanent-delete tombstones (prune entries older than 90 days)
  const tombstoneMap = new Map<string, number>();
  const tombstoneCutoff = nowMs - TOMBSTONE_RETENTION_MS;
  const allTombstones = local.tombstones.concat(remote.tombstones);
  for (let i = 0; i < allTombstones.length; i++) {
    const t = allTombstones[i];
    if (t.deletedAt < tombstoneCutoff) {
      continue;
    }
    const prev = tombstoneMap.get(t.id);
    if (prev === undefined || t.deletedAt > prev) {
      tombstoneMap.set(t.id, t.deletedAt);
    }
  }

  // 2. Collect accounts keyed by ID first
  const byId = new Map<string, OtpAccount>();
  const allAccounts = local.accounts.concat(remote.accounts);
  for (let i = 0; i < allAccounts.length; i++) {
    const acc = allAccounts[i];
    // Respect permanent deletion tombstone if newer than account's last edit
    const tombTs = tombstoneMap.get(acc.id);
    if (tombTs !== undefined && tombTs >= effectiveTimestamp(acc)) {
      continue;
    }
    // Drop expired recycle-bin entries (> 30 days)
    if (acc.deletedAt !== null && nowMs - acc.deletedAt > RECYCLE_RETENTION_MS) {
      continue;
    }

    const existing = byId.get(acc.id);
    if (existing === undefined) {
      byId.set(acc.id, cloneAccount(acc));
    } else {
      byId.set(acc.id, mergeAccountPair(existing, acc));
    }
  }

  // 3. Deduplicate independent accounts with identical secret fingerprint across two devices
  const byFingerprint = new Map<string, OtpAccount>();
  byId.forEach((acc: OtpAccount) => {
    const fp = buildSecretFingerprint(acc);
    const existing = byFingerprint.get(fp);
    if (existing === undefined) {
      byFingerprint.set(fp, acc);
    } else {
      const merged = mergeAccountPair(existing, acc);
      // Keep deterministic ID: prefer the older createdAt (or lexicographically smaller ID)
      if (existing.createdAt !== acc.createdAt) {
        merged.id = existing.createdAt < acc.createdAt ? existing.id : acc.id;
      } else {
        merged.id = existing.id < acc.id ? existing.id : acc.id;
      }
      byFingerprint.set(fp, merged);
    }
  });

  const mergedAccounts: OtpAccount[] = [];
  byFingerprint.forEach((acc: OtpAccount) => {
    mergedAccounts.push(acc);
  });
  mergedAccounts.sort((a: OtpAccount, b: OtpAccount) => {
    if (a.isPinned !== b.isPinned) {
      return a.isPinned ? -1 : 1;
    }
    if (a.sortOrder !== b.sortOrder) {
      return a.sortOrder - b.sortOrder;
    }
    return b.createdAt - a.createdAt;
  });

  // 4. Union custom groups + any groups referenced by active accounts
  const mergedGroups: string[] = [];
  const pushGroup = (name: string): void => {
    const cleaned = name.trim();
    if (cleaned.length > 0 && cleaned !== '默认分组' && mergedGroups.indexOf(cleaned) < 0) {
      mergedGroups.push(cleaned);
    }
  };
  for (let i = 0; i < local.groups.length; i++) {
    pushGroup(local.groups[i]);
  }
  for (let i = 0; i < remote.groups.length; i++) {
    pushGroup(remote.groups[i]);
  }
  for (let i = 0; i < mergedAccounts.length; i++) {
    if (mergedAccounts[i].deletedAt === null) {
      pushGroup(mergedAccounts[i].groupName);
    }
  }

  const mergedTombstones: DeletedTombstone[] = [];
  tombstoneMap.forEach((deletedAt: number, id: string) => {
    mergedTombstones.push({ id, deletedAt });
  });

  // If either device is brand-new empty, adopt the non-empty device's defaultGroupDismissed flag
  const localEmpty = local.accounts.length === 0 && local.groups.length === 0;
  const remoteEmpty = remote.accounts.length === 0 && remote.groups.length === 0;
  let defaultGroupDismissed: boolean;
  if (localEmpty && !remoteEmpty) {
    defaultGroupDismissed = remote.defaultGroupDismissed;
  } else if (remoteEmpty && !localEmpty) {
    defaultGroupDismissed = local.defaultGroupDismissed;
  } else {
    defaultGroupDismissed = local.defaultGroupDismissed && remote.defaultGroupDismissed;
  }

  const merged: CloudVaultSnapshot = {
    schemaVer: CLOUD_SYNC_SCHEMA_VERSION,
    exportedAt: nowMs,
    accounts: mergedAccounts,
    groups: mergedGroups,
    defaultGroupDismissed,
    tombstones: mergedTombstones
  };

  return {
    merged,
    localChanged: !snapshotsFunctionallyEqual(local, merged),
    remoteNeedsPush: !snapshotsFunctionallyEqual(remote, merged)
  };
}
