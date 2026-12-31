import test from 'node:test';
import assert from 'node:assert/strict';

import { NodeCryptoProvider } from './node-crypto-provider';
import {
  CLOUD_SYNC_SCHEMA_VERSION,
  decodeCloudVaultPayload,
  encodeCloudVaultPayload,
  inspectCloudPayloadMode
} from '../core/src/main/ets/sync/VaultSyncPayload';
import type { CloudVaultSnapshot } from '../core/src/main/ets/sync/VaultSyncPayload';
import { mergeCloudVaultSnapshots } from '../core/src/main/ets/sync/VaultSyncMerger';
import type { OtpAccount } from '../core/src/main/ets/models/OtpModels';

const cryptoProvider = new NodeCryptoProvider();

function makeAccount(overrides: Partial<OtpAccount>): OtpAccount {
  return {
    id: overrides.id || 'acc-1',
    type: overrides.type || 'TOTP',
    issuer: overrides.issuer || 'GitHub',
    accountName: overrides.accountName || 'dev@example.com',
    secret: overrides.secret || 'JBSWY3DPEHPK3PXP',
    algorithm: overrides.algorithm || 'SHA1',
    digits: overrides.digits ?? 6,
    period: overrides.period ?? 30,
    counter: overrides.counter ?? 0,
    groupName: overrides.groupName ?? '开发',
    note: overrides.note ?? '',
    iconKey: overrides.iconKey ?? 'github',
    isPinned: overrides.isPinned ?? false,
    sortOrder: overrides.sortOrder ?? 0,
    createdAt: overrides.createdAt ?? 1000,
    updatedAt: overrides.updatedAt ?? 2000,
    deletedAt: overrides.deletedAt !== undefined ? overrides.deletedAt : null
  };
}

function makeSnapshot(overrides: Partial<CloudVaultSnapshot> = {}): CloudVaultSnapshot {
  return {
    schemaVer: CLOUD_SYNC_SCHEMA_VERSION,
    exportedAt: overrides.exportedAt ?? 5000,
    accounts: overrides.accounts ?? [],
    groups: overrides.groups ?? [],
    defaultGroupDismissed: overrides.defaultGroupDismissed ?? false,
    tombstones: overrides.tombstones ?? []
  };
}

test('Cloud Sync payload round-trip in cloud_auto mode', async () => {
  const snapshot = makeSnapshot({
    accounts: [makeAccount({ id: 'a1', issuer: 'GitHub', isPinned: true })],
    groups: ['开发', '工作']
  });

  const encoded = await encodeCloudVaultPayload(snapshot, 'cloud_auto', cryptoProvider);
  assert.equal(inspectCloudPayloadMode(encoded), 'cloud_auto');

  const decoded = await decodeCloudVaultPayload(encoded, cryptoProvider);
  assert.equal(decoded.status, 'ok');
  assert.equal(decoded.mode, 'cloud_auto');
  assert.equal(decoded.snapshot?.accounts.length, 1);
  assert.equal(decoded.snapshot?.accounts[0].issuer, 'GitHub');
  assert.equal(decoded.snapshot?.accounts[0].isPinned, true);
  assert.deepEqual(decoded.snapshot?.groups, ['开发', '工作']);
});

test('Cloud Sync payload round-trip in passphrase_e2ee mode with wrong/missing passphrase checks', async () => {
  const snapshot = makeSnapshot({
    accounts: [
      makeAccount({ id: 'a1', issuer: 'OpenAI', secret: 'HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ' }),
      makeAccount({ id: 'a2', type: 'STEAM', issuer: 'Steam', digits: 5 })
    ],
    groups: ['开发', '娱乐']
  });

  await assert.rejects(
    () => encodeCloudVaultPayload(snapshot, 'passphrase_e2ee', cryptoProvider, 'short', 2000),
    /不能少于 8 位/
  );

  const encoded = await encodeCloudVaultPayload(snapshot, 'passphrase_e2ee', cryptoProvider, 'SyncSecret#2026', 2000);
  assert.equal(inspectCloudPayloadMode(encoded), 'passphrase_e2ee');
  assert.ok(!encoded.includes('HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ'), 'E2EE ciphertext must not leak raw secret');

  // Missing passphrase prompts unlock
  const needsPass = await decodeCloudVaultPayload(encoded, cryptoProvider);
  assert.equal(needsPass.status, 'needs_passphrase');
  assert.equal(needsPass.mode, 'passphrase_e2ee');

  // Wrong passphrase fails cleanly
  const wrongPass = await decodeCloudVaultPayload(encoded, cryptoProvider, 'WrongPassphrase');
  assert.equal(wrongPass.status, 'wrong_passphrase');

  // Correct passphrase decrypts full snapshot
  const ok = await decodeCloudVaultPayload(encoded, cryptoProvider, 'SyncSecret#2026');
  assert.equal(ok.status, 'ok');
  assert.equal(ok.snapshot?.accounts.length, 2);
  assert.equal(ok.snapshot?.accounts[0].secret, 'HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ');
  assert.equal(ok.snapshot?.accounts[1].type, 'STEAM');
});

test('Cloud Sync merger resolves conflicts by updatedAt, deduplicates same secret, advances HOTP, and honors tombstones', () => {
  const now = 1_700_000_000_000;
  const local = makeSnapshot({
    accounts: [
      makeAccount({ id: 'shared-1', issuer: 'GitHub Old', updatedAt: now - 50_000, createdAt: now - 90_000 }),
      makeAccount({ id: 'hotp-1', type: 'HOTP', secret: 'MZXW6YTBOI======', counter: 15, updatedAt: now - 50_000 }),
      makeAccount({ id: 'dup-local', issuer: 'Cloudflare', secret: 'NB2HI4DTHIXS6===', updatedAt: now - 40_000, createdAt: now - 80_000 }),
      makeAccount({ id: 'to-delete', issuer: 'Temp', secret: 'KRUGS4ZANFZSAYJA', updatedAt: now - 50_000 }),
      makeAccount({ id: 'expired-trash', issuer: 'OldTrash', secret: 'ONXWY43UNFRWK===', deletedAt: now - 35 * 24 * 3600 * 1000 })
    ],
    groups: ['开发']
  });

  const remote = makeSnapshot({
    accounts: [
      makeAccount({ id: 'shared-1', issuer: 'GitHub New', updatedAt: now - 20_000, createdAt: now - 70_000, isPinned: true }),
      makeAccount({ id: 'hotp-1', type: 'HOTP', secret: 'MZXW6YTBOI======', counter: 9, updatedAt: now - 10_000 }),
      makeAccount({ id: 'dup-remote', issuer: 'Cloudflare Prod', secret: 'NB2HI4DTHIXS6===', updatedAt: now - 25_000, createdAt: now - 60_000 }),
      makeAccount({ id: 'remote-only', issuer: 'Apple', secret: 'ORSXG5CTON2GK===', groupName: '个人', updatedAt: now - 30_000 })
    ],
    groups: ['工作'],
    tombstones: [
      { id: 'to-delete', deletedAt: now - 15_000 },
      { id: 'ancient-tombstone', deletedAt: now - 95 * 24 * 3600 * 1000 }
    ]
  });

  const res = mergeCloudVaultSnapshots(local, remote, now);
  assert.equal(res.localChanged, true);
  assert.equal(res.remoteNeedsPush, true);

  const map = new Map(res.merged.accounts.map((a) => [a.id, a]));

  // Newer updatedAt wins metadata & pin state; createdAt keeps earliest
  const shared = map.get('shared-1');
  assert.ok(shared);
  assert.equal(shared.issuer, 'GitHub New');
  assert.equal(shared.isPinned, true);
  assert.equal(shared.createdAt, now - 90_000);

  // HOTP counter monotonically advances even though remote updatedAt was newer with smaller counter
  const hotp = map.get('hotp-1');
  assert.ok(hotp);
  assert.equal(hotp.counter, 15);

  // Independent duplicate secrets merged into 1 record keeping earliest ID and newest metadata
  assert.equal(map.has('dup-remote'), false);
  const dedup = map.get('dup-local');
  assert.ok(dedup);
  assert.equal(dedup.issuer, 'Cloudflare Prod');

  // Tombstoned account & expired recycle-bin account are removed; 95-day tombstone pruned
  assert.equal(map.has('to-delete'), false);
  assert.equal(map.has('expired-trash'), false);
  assert.equal(res.merged.tombstones.some((t) => t.id === 'to-delete'), true);
  assert.equal(res.merged.tombstones.some((t) => t.id === 'ancient-tombstone'), false);

  // Remote-only account pulled in & custom groups unioned
  assert.ok(map.has('remote-only'));
  assert.ok(res.merged.groups.includes('开发'));
  assert.ok(res.merged.groups.includes('工作'));
  assert.ok(res.merged.groups.includes('个人'));
});
