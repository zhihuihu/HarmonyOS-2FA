import test from 'node:test';
import assert from 'node:assert/strict';

import { buildOtpAuthUri, parseOtpAuthUri } from '../core/src/main/ets/protocol/OtpAuthUri';
import {
  decodeGoogleMigrationUri,
  encodeGoogleMigrationUris,
  GoogleMigrationBatchCollector
} from '../core/src/main/ets/protocol/GoogleMigration';
import { createDefaultEntry } from '../core/src/main/ets/models/OtpModels';
import type { OtpEntryInput } from '../core/src/main/ets/models/OtpModels';

test('otpauth:// URI parse & build round-trip (TOTP, HOTP, Steam, Chinese labels)', () => {
  const totpUri =
    'otpauth://totp/%E9%98%BF%E9%87%8C%E4%BA%91:zhihui%40example.com?secret=jbsw-y3dp-ehpk-3pxp&issuer=%E9%98%BF%E9%87%8C%E4%BA%91&algorithm=SHA256&digits=8&period=60';
  const parsed = parseOtpAuthUri(totpUri);
  assert.equal(parsed.type, 'TOTP');
  assert.equal(parsed.issuer, '阿里云');
  assert.equal(parsed.accountName, 'zhihui@example.com');
  assert.equal(parsed.secret, 'JBSWY3DPEHPK3PXP');
  assert.equal(parsed.algorithm, 'SHA256');
  assert.equal(parsed.digits, 8);
  assert.equal(parsed.period, 60);
  assert.equal(parsed.iconKey, 'aliyun');

  const rebuilt = buildOtpAuthUri(parsed);
  const reparsed = parseOtpAuthUri(rebuilt);
  assert.deepEqual(reparsed, parsed);

  const steamUri = 'otpauth://totp/Steam:gamer123?secret=JBSWY3DPEHPK3PXP&encoder=steam';
  const steam = parseOtpAuthUri(steamUri);
  assert.equal(steam.type, 'STEAM');
  assert.equal(steam.digits, 5);
  assert.equal(steam.issuer, 'Steam');
  assert.equal(steam.accountName, 'gamer123');
});

test('Google Authenticator Protobuf migration multi-QR chunked encode & batch collector', () => {
  const entries: OtpEntryInput[] = [];
  for (let i = 0; i < 23; i++) {
    entries.push({
      ...createDefaultEntry('JBSWY3DPEHPK3PXP'),
      type: i % 5 === 0 ? 'HOTP' : 'TOTP',
      issuer: `Service-${i}`,
      accountName: `user${i}@example.com`,
      algorithm: i % 3 === 0 ? 'SHA256' : 'SHA1',
      digits: i % 4 === 0 ? 8 : 6,
      counter: i % 5 === 0 ? i + 1 : 0
    });
  }
  // Add one Steam token to verify warning & skip behavior
  entries.push({
    ...createDefaultEntry('HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ'),
    type: 'STEAM',
    issuer: 'Steam',
    accountName: 'player',
    digits: 5
  });

  const exported = encodeGoogleMigrationUris(entries, 10, 424242);
  assert.equal(exported.uris.length, 3);
  assert.equal(exported.skippedWarnings.length, 1);

  const collector = new GoogleMigrationBatchCollector();

  // Scan chunk 2 first (out-of-order scanning!)
  const p1 = collector.addUri(exported.uris[2]);
  assert.equal(p1.batchSize, 3);
  assert.equal(p1.scannedCount, 1);
  assert.equal(p1.isComplete, false);
  assert.equal(p1.isDuplicateChunk, false);

  // Scan chunk 2 again -> duplicate ignored
  const pDup = collector.addUri(exported.uris[2]);
  assert.equal(pDup.isDuplicateChunk, true);
  assert.equal(pDup.scannedCount, 1);

  // Scan chunks 0 and 1
  collector.addUri(exported.uris[0]);
  const pDone = collector.addUri(exported.uris[1]);
  assert.equal(pDone.isComplete, true);
  assert.equal(pDone.scannedCount, 3);

  const collected = collector.getAllEntries();
  assert.equal(collected.length, 23);
  assert.equal(collected[0].issuer, 'Service-0');
  assert.equal(collected[0].type, 'HOTP');
  assert.equal(collected[0].counter, 1);
  assert.equal(collected[22].issuer, 'Service-22');
  assert.equal(collected[22].accountName, 'user22@example.com');

  // Single chunk direct decode check
  const single = decodeGoogleMigrationUri(exported.uris[0]);
  assert.equal(single.entries.length, 10);
  assert.equal(single.batchIndex, 0);
  assert.equal(single.batchId, 424242);
});

test('Google Migration maxUriLength keeps every QR URI within ScanKit 512-char limit', () => {
  const entries: OtpEntryInput[] = [];
  for (let i = 0; i < 15; i++) {
    entries.push({
      ...createDefaultEntry('JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP'),
      type: 'TOTP',
      issuer: `Enterprise-Service-${i}`,
      accountName: `member.account.${i}@company.example.com`,
      algorithm: 'SHA1',
      digits: 6
    });
  }

  const exported = encodeGoogleMigrationUris(entries, 10, 778899, 460);
  assert.ok(exported.uris.length >= 3);
  for (const uri of exported.uris) {
    assert.ok(uri.length <= 460, `Expected URI length <= 460, got ${uri.length}`);
  }

  const collector = new GoogleMigrationBatchCollector();
  let lastProgress = collector.addUri(exported.uris[0]);
  for (let i = 1; i < exported.uris.length; i++) {
    lastProgress = collector.addUri(exported.uris[i]);
  }
  assert.equal(lastProgress.isComplete, true);
  assert.equal(lastProgress.batchSize, exported.uris.length);
  const decoded = collector.getAllEntries();
  assert.equal(decoded.length, 15);
  assert.equal(decoded[0].issuer, 'Enterprise-Service-0');
  assert.equal(decoded[14].issuer, 'Enterprise-Service-14');
});
