import test from 'node:test';
import assert from 'node:assert/strict';

import { NodeCryptoProvider } from './node-crypto-provider';
import {
  base64Encode,
  concatBytes,
  hexEncode,
  utf8ToBytes
} from '../core/src/main/ets/crypto/Encoding';
import { scryptSync } from '../core/src/main/ets/crypto/Scrypt';
import {
  exportEncryptedTextBackup,
  importEncryptedTextBackup
} from '../core/src/main/ets/migration/EncryptedTextBackup';
import { exportUriListText } from '../core/src/main/ets/migration/UriListAdapter';
import { exportAegisPlainJson } from '../core/src/main/ets/migration/AegisAdapter';
import { autoImportText } from '../core/src/main/ets/migration/AutoImporter';
import { exportPlainTextBackup } from '../core/src/main/ets/migration/ZeroKeyBackupPayload';
import { buildImportApplyPlan, diffImportEntries } from '../core/src/main/ets/migration/Deduplicator';
import { createDefaultEntry } from '../core/src/main/ets/models/OtpModels';
import type { OtpAccount, OtpEntryInput } from '../core/src/main/ets/models/OtpModels';

const cryptoProvider = new NodeCryptoProvider();

const SAMPLE_ENTRIES: OtpEntryInput[] = [
  {
    ...createDefaultEntry('JBSWY3DPEHPK3PXP'),
    issuer: 'GitHub',
    accountName: 'zhihuihu',
    groupName: '开发',
    note: '主力 GitHub 账号'
  },
  {
    ...createDefaultEntry('HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ'),
    type: 'STEAM',
    issuer: 'Steam',
    accountName: 'gamer',
    digits: 5,
    groupName: '游戏'
  }
];

test('ZeroKey Encrypted Text Backup round-trip, wrong password, and auto-detect', async () => {
  const armored = await exportEncryptedTextBackup(SAMPLE_ENTRIES, 'MyStrongPass!2026', cryptoProvider, 5000);
  assert.ok(armored.startsWith('-----BEGIN ZEROKEY 2FA BACKUP-----'));
  assert.ok(armored.endsWith('-----END ZEROKEY 2FA BACKUP-----'));

  // Auto-detect without password should request password
  const probe = await autoImportText(armored, cryptoProvider);
  assert.equal(probe.format, 'zerokey-encrypted');
  assert.equal(probe.requiresPassword, true);

  // Decrypt with correct password
  const restored = await autoImportText(armored, cryptoProvider, 'MyStrongPass!2026');
  assert.equal(restored.requiresPassword, false);
  assert.equal(restored.entries.length, 2);
  assert.equal(restored.entries[0].issuer, 'GitHub');
  assert.equal(restored.entries[0].groupName, '开发');
  assert.equal(restored.entries[0].note, '主力 GitHub 账号');
  assert.equal(restored.entries[1].type, 'STEAM');

  // Wrong password must fail
  await assert.rejects(
    () => importEncryptedTextBackup(armored, 'WrongPass', cryptoProvider),
    /解密失败/
  );
});

test('ZeroKey plaintext JSON restores all account types and metadata without a password', async () => {
  const entries: OtpEntryInput[] = [
    ...SAMPLE_ENTRIES,
    {
      ...createDefaultEntry('MZXW6YTBOI======'),
      type: 'HOTP',
      issuer: '离线示例',
      accountName: 'counter@example.test',
      algorithm: 'SHA256',
      digits: 8,
      counter: 12345,
      groupName: '工作',
      iconKey: 'github',
      note: '旧备份备注\n-----BEGIN ZEROKEY 2FA BACKUP-----\n-----END ZEROKEY 2FA BACKUP-----\notpauth://'
    }
  ];
  const exported = exportPlainTextBackup(entries);
  const restored = await autoImportText(exported, cryptoProvider);
  assert.equal(restored.format, 'zerokey-plain');
  assert.equal(restored.requiresPassword, false);
  assert.deepEqual(restored.entries, entries);
  await assert.rejects(() => autoImportText(exported.replace('"version": 1', '"version": 2'), cryptoProvider),
    /版本不受支持/);
  await assert.rejects(() => autoImportText(exported.replace('JBSWY3DPEHPK3PXP', 'INVALID!'), cryptoProvider),
    /第 1 个账号信息无效/);
});

test('Plaintext URI list export and auto-import', async () => {
  const text = exportUriListText(SAMPLE_ENTRIES);
  const res = await autoImportText(text, cryptoProvider);
  assert.equal(res.format, 'otpauth-uri');
  assert.equal(res.entries.length, 2);
  assert.equal(res.entries[0].issuer, 'GitHub');
  assert.equal(res.entries[1].type, 'STEAM');
});

test('Aegis plaintext and encrypted (Scrypt + AES-256-GCM) JSON import', async () => {
  // Plaintext round-trip
  const plainJson = exportAegisPlainJson(SAMPLE_ENTRIES);
  const plainRes = await autoImportText(plainJson, cryptoProvider);
  assert.equal(plainRes.format, 'aegis-plain');
  assert.equal(plainRes.entries.length, 2);
  assert.equal(plainRes.entries[0].groupName, '开发');

  // Construct an authentic Aegis encrypted vault (N=16, r=8, p=1 for fast test)
  const password = 'aegis-secret-password';
  const salt = await cryptoProvider.randomBytes(32);
  const masterKey = await cryptoProvider.randomBytes(32);
  const slotNonce = await cryptoProvider.randomBytes(12);
  const dbNonce = await cryptoProvider.randomBytes(12);

  const slotKey = scryptSync(utf8ToBytes(password), salt, 16, 8, 1, 32);
  const wrappedMaster = await cryptoProvider.aesGcmEncrypt(slotKey, masterKey, slotNonce);

  const dbObj = JSON.parse(plainJson).db;
  const encDb = await cryptoProvider.aesGcmEncrypt(masterKey, utf8ToBytes(JSON.stringify(dbObj)), dbNonce);

  const encryptedAegis = JSON.stringify({
    version: 1,
    header: {
      slots: [
        {
          type: 1,
          uuid: 'slot-1',
          key: hexEncode(wrappedMaster.ciphertext),
          key_params: {
            nonce: hexEncode(slotNonce),
            tag: hexEncode(wrappedMaster.authTag)
          },
          n: 16,
          r: 8,
          p: 1,
          salt: hexEncode(salt)
        }
      ],
      params: {
        nonce: hexEncode(dbNonce),
        tag: hexEncode(encDb.authTag)
      }
    },
    db: base64Encode(encDb.ciphertext)
  });

  const probe = await autoImportText(encryptedAegis, cryptoProvider);
  assert.equal(probe.format, 'aegis-encrypted');
  assert.equal(probe.requiresPassword, true);

  const decRes = await autoImportText(encryptedAegis, cryptoProvider, password);
  assert.equal(decRes.format, 'aegis-encrypted');
  assert.equal(decRes.entries.length, 2);
  assert.equal(decRes.entries[0].secret, 'JBSWY3DPEHPK3PXP');
});

test('2FAS plaintext and encrypted (.2fas) import', async () => {
  const services = [
    {
      name: 'Cloudflare',
      secret: 'JBSWY3DPEHPK3PXP',
      groupId: 'g1',
      otp: { account: 'ops@example.com', issuer: 'Cloudflare', digits: 6, period: 30, algorithm: 'SHA1', tokenType: 'TOTP' }
    }
  ];
  const groups = [{ id: 'g1', name: '运维' }];

  const plainTwoFas = JSON.stringify({ schemaVersion: 4, services, groups });
  const plainRes = await autoImportText(plainTwoFas, cryptoProvider);
  assert.equal(plainRes.format, '2fas-plain');
  assert.equal(plainRes.entries.length, 1);
  assert.equal(plainRes.entries[0].groupName, '运维');

  // Encrypted 2FAS (.2fas)
  const pass = 'twofas-pass';
  const salt = await cryptoProvider.randomBytes(32);
  const iv = await cryptoProvider.randomBytes(12);
  const key = await cryptoProvider.pbkdf2Sha256(utf8ToBytes(pass), salt, 10000, 32);
  const enc = await cryptoProvider.aesGcmEncrypt(key, utf8ToBytes(JSON.stringify(services)), iv);
  const combined = concatBytes([enc.ciphertext, enc.authTag]);

  const encTwoFas = JSON.stringify({
    schemaVersion: 4,
    servicesEncrypted: `${base64Encode(combined)}:${base64Encode(salt)}:${base64Encode(iv)}`,
    groups
  });

  const encRes = await autoImportText(encTwoFas, cryptoProvider, pass);
  assert.equal(encRes.format, '2fas-encrypted');
  assert.equal(encRes.entries.length, 1);
  assert.equal(encRes.entries[0].issuer, 'Cloudflare');
  assert.equal(encRes.entries[0].groupName, '运维');
});

test('Bitwarden JSON, Bitwarden CSV, 1Password CSV, and Raw Base32 Secret', async () => {
  const bwJson = JSON.stringify({
    encrypted: false,
    folders: [{ id: 'f1', name: '云服务' }],
    items: [
      {
        name: 'AWS Root',
        folderId: 'f1',
        login: { username: 'admin@corp.com', totp: 'JBSWY3DPEHPK3PXP' }
      },
      {
        name: 'Steam Account',
        login: { username: 'p1', totp: 'steam://HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ' }
      }
    ]
  });
  const bwJsonRes = await autoImportText(bwJson, cryptoProvider);
  assert.equal(bwJsonRes.format, 'bitwarden-json');
  assert.equal(bwJsonRes.entries.length, 2);
  assert.equal(bwJsonRes.entries[0].groupName, '云服务');
  assert.equal(bwJsonRes.entries[1].type, 'STEAM');

  const bwCsv = [
    'folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp',
    '开发,,login,GitLab,"note, with comma",,,https://gitlab.com,dev@ex.com,pass,otpauth://totp/GitLab:dev%40ex.com?secret=JBSWY3DPEHPK3PXP&issuer=GitLab'
  ].join('\n');
  const bwCsvRes = await autoImportText(bwCsv, cryptoProvider);
  assert.equal(bwCsvRes.format, 'bitwarden-csv');
  assert.equal(bwCsvRes.entries.length, 1);
  assert.equal(bwCsvRes.entries[0].issuer, 'GitLab');
  assert.equal(bwCsvRes.entries[0].note, 'note, with comma');

  const opCsv = [
    'Title,Username,Password,One-Time Password,Notes',
    'Discord,alice#1234,secret,otpauth://totp/Discord:alice?secret=JBSWY3DPEHPK3PXP&issuer=Discord,my chat'
  ].join('\n');
  const opRes = await autoImportText(opCsv, cryptoProvider);
  assert.equal(opRes.format, '1password-csv');
  assert.equal(opRes.entries.length, 1);
  assert.equal(opRes.entries[0].issuer, 'Discord');

  const rawRes = await autoImportText('JBSW Y3DP EHPK 3PXP', cryptoProvider);
  assert.equal(rawRes.format, 'raw-secret');
  assert.equal(rawRes.entries.length, 1);
  assert.equal(rawRes.entries[0].secret, 'JBSWY3DPEHPK3PXP');
});

test('Deduplicator detects new, exact duplicates, metadata conflicts, name conflicts, and protects HOTP counter', () => {
  const existing: OtpAccount[] = [
    {
      ...SAMPLE_ENTRIES[0],
      id: 'acc-1',
      type: 'HOTP',
      counter: 12,
      groupName: '开发',
      note: '',
      iconKey: 'github',
      isPinned: true,
      sortOrder: 0,
      createdAt: 1000,
      updatedAt: 1000,
      deletedAt: null
    }
  ];

  const incoming: OtpEntryInput[] = [
    // Exact duplicate
    { ...SAMPLE_ENTRIES[0], type: 'HOTP', counter: 5 },
    // Same secret, different issuer/account (metadata_conflict) with older HOTP counter 3
    { ...SAMPLE_ENTRIES[0], type: 'HOTP', counter: 3, issuer: 'GitHub Enterprise', accountName: 'work' },
    // Same issuer+accountName, different secret (name_conflict - re-bound 2FA)
    { ...SAMPLE_ENTRIES[0], type: 'TOTP', secret: 'MFRGGZDFMZTWQ2LK' },
    // Brand new
    { ...SAMPLE_ENTRIES[1] }
  ];

  const diff = diffImportEntries(incoming, existing);
  assert.equal(diff.duplicateCount, 2);
  assert.equal(diff.batchDuplicateCount, 1);
  assert.equal(diff.conflictCount, 1);
  assert.equal(diff.newCount, 1);
  assert.equal(diff.items[0].status, 'exact_duplicate');
  assert.equal(diff.items[1].status, 'exact_duplicate');
  assert.equal(diff.items[2].status, 'name_conflict');
  assert.equal(diff.items[3].status, 'new');

  // Notice: first duplicate consumed the fingerprint in batch, so test metadata_conflict directly in clean batch
  const diff2 = diffImportEntries([incoming[1], incoming[2], incoming[3]], existing);
  assert.equal(diff2.items[0].status, 'metadata_conflict');
  assert.equal(diff2.items[1].status, 'name_conflict');
  assert.equal(diff2.items[2].status, 'new');
  assert.equal(diff2.items[0].selected, false);
  assert.equal(diff2.items[1].selected, false);
  assert.equal(diff2.items[2].selected, true);

  // User explicitly chooses overwrite on metadata_conflict -> HOTP counter must NOT roll back from 12 to 3!
  diff2.items[0].selected = true;
  diff2.items[0].resolution = 'overwrite';
  // User explicitly chooses keep_both on name_conflict -> added as new account
  diff2.items[1].selected = true;
  diff2.items[1].resolution = 'keep_both';

  const plan = buildImportApplyPlan(diff2.items, 9999);
  assert.equal(plan.toInsert.length, 2);
  assert.equal(plan.toUpdate.length, 1);
  assert.equal(plan.toUpdate[0].issuer, 'GitHub Enterprise');
  assert.equal(plan.toUpdate[0].counter, 12);
  assert.equal(plan.toUpdate[0].isPinned, true);
});

test('Generic JSON importer supports Authen, andOTP/Raivo arrays, Stratum, FreeOTP+ byte arrays, BOM, and generic items', async () => {
  // 1. User-provided Authen JSON format (with UTF-8 BOM)
  const authenJson = '\uFEFF' + JSON.stringify({
    version: 1,
    app: 'Authen',
    exportTime: '2026-12-16T10:33:36.040Z',
    accounts: [
      {
        id: '17827166180546z2qyey',
        issuer: 'jump server aaa',
        accountName: 'aaaaa.com',
        secret: 'aaa'
      },
      {
        id: '2',
        issuer: 'GitHub',
        accountName: 'dev@example.com',
        secret: 'JBSWY3DPEHPK3PXP',
        period: 30,
        digits: 6
      }
    ]
  });
  const authenRes = await autoImportText(authenJson, cryptoProvider);
  assert.equal(authenRes.format, 'generic-json');
  assert.equal(authenRes.entries.length, 2);
  assert.equal(authenRes.entries[0].issuer, 'jump server aaa');
  assert.equal(authenRes.entries[0].accountName, 'aaaaa.com');
  assert.equal(authenRes.entries[0].secret, 'AAA');
  assert.equal(authenRes.entries[1].issuer, 'GitHub');
  assert.equal(authenRes.entries[1].iconKey, 'github');

  // 2. Top-level JSON array (andOTP / Raivo OTP style)
  const arrayJson = JSON.stringify([
    {
      secret: 'JBSWY3DPEHPK3PXP',
      label: 'Cloudflare:ops@ex.com',
      digits: 6,
      type: 'TOTP',
      algorithm: 'SHA256',
      timer: 30,
      tags: ['运维']
    }
  ]);
  const arrayRes = await autoImportText(arrayJson, cryptoProvider);
  assert.equal(arrayRes.format, 'generic-json');
  assert.equal(arrayRes.entries.length, 1);
  assert.equal(arrayRes.entries[0].issuer, 'Cloudflare');
  assert.equal(arrayRes.entries[0].accountName, 'ops@ex.com');
  assert.equal(arrayRes.entries[0].algorithm, 'SHA256');
  assert.equal(arrayRes.entries[0].groupName, '运维');

  // 3. Stratum / Authenticator Pro (PascalCase + numeric enums)
  const stratumJson = JSON.stringify({
    Authenticators: [
      {
        Type: 4,
        Issuer: 'Steam',
        Username: 'player1',
        Secret: 'HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ',
        Algorithm: 0,
        Digits: 5,
        Period: 30
      }
    ]
  });
  const stratumRes = await autoImportText(stratumJson, cryptoProvider);
  assert.equal(stratumRes.format, 'generic-json');
  assert.equal(stratumRes.entries.length, 1);
  assert.equal(stratumRes.entries[0].type, 'STEAM');
  assert.equal(stratumRes.entries[0].digits, 5);

  // 4. FreeOTP+ byte array secret (signed int8 bytes for "Hello!" -> JBSWY3DPEE)
  const freeOtpJson = JSON.stringify({
    tokens: [
      {
        issuerExt: 'GitLab',
        label: 'alice',
        secret: [72, 101, 108, 108, 111, 33],
        type: 'TOTP',
        algo: 'SHA1',
        digits: 6,
        period: 30
      }
    ]
  });
  const freeOtpRes = await autoImportText(freeOtpJson, cryptoProvider);
  assert.equal(freeOtpRes.format, 'generic-json');
  assert.equal(freeOtpRes.entries.length, 1);
  assert.equal(freeOtpRes.entries[0].issuer, 'GitLab');
  assert.equal(freeOtpRes.entries[0].secret, 'JBSWY3DPEE');

  // 5. Generic { items: [...] } should NOT be swallowed by Bitwarden adapter
  const genericItemsJson = JSON.stringify({
    items: [
      {
        issuer: 'JumpServer',
        account: 'root@prod',
        secret: 'JBSWY3DPEHPK3PXP'
      }
    ]
  });
  const itemsRes = await autoImportText(genericItemsJson, cryptoProvider);
  assert.equal(itemsRes.format, 'generic-json');
  assert.equal(itemsRes.entries.length, 1);
  assert.equal(itemsRes.entries[0].issuer, 'JumpServer');
  assert.equal(itemsRes.entries[0].accountName, 'root@prod');
});
