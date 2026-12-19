import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import {
  base64Decode,
  base64Encode,
  bytesToUtf8,
  normalizeBase32,
  resolveBrandVisual,
  utf8ToBytes
} from '@zerokey/core';
import type { OtpAccount, OtpAlgorithm, OtpEntryInput, OtpType } from '@zerokey/core';
import { HuksKeyService } from './HuksKeyService';
import { NativeCryptoProvider } from './NativeCryptoProvider';

const DB_NAME = 'zerokey_vault.db';
const TABLE_ACCOUNTS = 'otp_accounts';
const RECYCLE_RETENTION_MS = 30 * 24 * 60 * 60 * 1000;

const CREATE_TABLE_SQL = `
CREATE TABLE IF NOT EXISTS ${TABLE_ACCOUNTS} (
  id TEXT PRIMARY KEY,
  type TEXT NOT NULL,
  issuer TEXT NOT NULL,
  account_name TEXT NOT NULL,
  secret_cipher TEXT NOT NULL,
  secret_iv TEXT NOT NULL,
  secret_tag TEXT NOT NULL,
  algorithm TEXT NOT NULL,
  digits INTEGER NOT NULL,
  period INTEGER NOT NULL,
  counter INTEGER NOT NULL,
  group_name TEXT NOT NULL,
  note TEXT NOT NULL,
  icon_key TEXT NOT NULL,
  is_pinned INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted_at INTEGER
);`;

interface EncryptedSecret {
  cipher: string;
  iv: string;
  tag: string;
}

/**
 * Local-only encrypted RDB repository with per-row AES-256-GCM secret encryption + 30-day Recycle Bin.
 */
export class VaultRepository {
  private readonly crypto: NativeCryptoProvider;
  private readonly huksService: HuksKeyService;
  private rdbStore: relationalStore.RdbStore | null = null;
  private appContext: common.Context | null = null;

  constructor(crypto: NativeCryptoProvider, huksService: HuksKeyService) {
    this.crypto = crypto;
    this.huksService = huksService;
  }

  async init(context: common.Context): Promise<void> {
    this.appContext = context;
    const config: relationalStore.StoreConfig = {
      name: DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S4,
      encrypt: true
    };
    this.rdbStore = await relationalStore.getRdbStore(context, config);
    await this.rdbStore.executeSql(CREATE_TABLE_SQL);
    await this.purgeExpiredTrash();
  }

  private async getDek(): Promise<Uint8Array> {
    if (!this.appContext) {
      throw new Error('VaultRepository not initialized');
    }
    return this.huksService.getOrCreateDataKey(this.appContext);
  }

  private async generateId(): Promise<string> {
    const bytes = await this.crypto.randomBytes(16);
    let hex = '';
    const chars = '0123456789abcdef';
    for (let i = 0; i < bytes.length; i++) {
      hex += chars.charAt((bytes[i] >>> 4) & 0x0F);
      hex += chars.charAt(bytes[i] & 0x0F);
    }
    return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
  }

  private async encryptSecret(secret: string): Promise<EncryptedSecret> {
    const dek = await this.getDek();
    const iv = await this.crypto.randomBytes(12);
    const res = await this.crypto.aesGcmEncrypt(dek, utf8ToBytes(normalizeBase32(secret)), iv);
    const out: EncryptedSecret = {
      cipher: base64Encode(res.ciphertext),
      iv: base64Encode(res.iv),
      tag: base64Encode(res.authTag)
    };
    return out;
  }

  private async decryptSecret(cipher: string, iv: string, tag: string): Promise<string> {
    const dek = await this.getDek();
    const plain = await this.crypto.aesGcmDecrypt(
      dek,
      base64Decode(cipher),
      base64Decode(iv),
      base64Decode(tag)
    );
    return bytesToUtf8(plain);
  }

  async listAll(includeDeleted: boolean = false): Promise<OtpAccount[]> {
    if (!this.rdbStore) {
      return [];
    }
    const predicates = new relationalStore.RdbPredicates(TABLE_ACCOUNTS);
    if (!includeDeleted) {
      predicates.isNull('deleted_at');
    }
    predicates.orderByDesc('is_pinned').orderByAsc('sort_order').orderByDesc('created_at');

    const resultSet = await this.rdbStore.query(predicates);
    const list: OtpAccount[] = [];
    try {
      while (resultSet.goToNextRow()) {
        const cipher = resultSet.getString(resultSet.getColumnIndex('secret_cipher'));
        const iv = resultSet.getString(resultSet.getColumnIndex('secret_iv'));
        const tag = resultSet.getString(resultSet.getColumnIndex('secret_tag'));
        const secret = await this.decryptSecret(cipher, iv, tag);
        const deletedIdx = resultSet.getColumnIndex('deleted_at');
        const deletedAt = resultSet.isColumnNull(deletedIdx) ? null : resultSet.getLong(deletedIdx);

        list.push({
          id: resultSet.getString(resultSet.getColumnIndex('id')),
          type: resultSet.getString(resultSet.getColumnIndex('type')) as OtpType,
          issuer: resultSet.getString(resultSet.getColumnIndex('issuer')),
          accountName: resultSet.getString(resultSet.getColumnIndex('account_name')),
          secret,
          algorithm: resultSet.getString(resultSet.getColumnIndex('algorithm')) as OtpAlgorithm,
          digits: resultSet.getLong(resultSet.getColumnIndex('digits')),
          period: resultSet.getLong(resultSet.getColumnIndex('period')),
          counter: resultSet.getLong(resultSet.getColumnIndex('counter')),
          groupName: resultSet.getString(resultSet.getColumnIndex('group_name')),
          note: resultSet.getString(resultSet.getColumnIndex('note')),
          iconKey: resultSet.getString(resultSet.getColumnIndex('icon_key')),
          isPinned: resultSet.getLong(resultSet.getColumnIndex('is_pinned')) === 1,
          sortOrder: resultSet.getLong(resultSet.getColumnIndex('sort_order')),
          createdAt: resultSet.getLong(resultSet.getColumnIndex('created_at')),
          updatedAt: resultSet.getLong(resultSet.getColumnIndex('updated_at')),
          deletedAt
        });
      }
    } finally {
      resultSet.close();
    }
    return list;
  }

  async insertAccount(entry: OtpEntryInput): Promise<OtpAccount> {
    if (!this.rdbStore) {
      throw new Error('VaultRepository not initialized');
    }
    const id = await this.generateId();
    const now = Date.now();
    const enc = await this.encryptSecret(entry.secret);
    const visual = resolveBrandVisual(entry.issuer, entry.accountName);
    const groupName = entry.groupName ? entry.groupName.trim() : '';
    const note = entry.note || '';
    const iconKey = entry.iconKey || visual.iconKey;

    const bucket: relationalStore.ValuesBucket = {
      id,
      type: entry.type,
      issuer: entry.issuer.trim(),
      account_name: entry.accountName.trim(),
      secret_cipher: enc.cipher,
      secret_iv: enc.iv,
      secret_tag: enc.tag,
      algorithm: entry.algorithm,
      digits: entry.digits,
      period: entry.period,
      counter: entry.counter,
      group_name: groupName,
      note,
      icon_key: iconKey,
      is_pinned: 0,
      sort_order: 0,
      created_at: now,
      updated_at: now,
      deleted_at: null
    };

    await this.rdbStore.insert(TABLE_ACCOUNTS, bucket);
    return {
      id,
      type: entry.type,
      issuer: entry.issuer.trim(),
      accountName: entry.accountName.trim(),
      secret: normalizeBase32(entry.secret),
      algorithm: entry.algorithm,
      digits: entry.digits,
      period: entry.period,
      counter: entry.counter,
      groupName,
      note,
      iconKey,
      isPinned: false,
      sortOrder: 0,
      createdAt: now,
      updatedAt: now,
      deletedAt: null
    };
  }

  /**
   * Restores a full account record (preserving original ID, timestamps, pin state, and trash state)
   * into the freshly initialized local RDB after app reinstall.
   */
  async restoreAccountRecord(account: OtpAccount): Promise<void> {
    if (!this.rdbStore) {
      throw new Error('VaultRepository not initialized');
    }
    const enc = await this.encryptSecret(account.secret);
    const visual = resolveBrandVisual(account.issuer, account.accountName);
    const bucket: relationalStore.ValuesBucket = {
      id: account.id,
      type: account.type,
      issuer: account.issuer.trim(),
      account_name: account.accountName.trim(),
      secret_cipher: enc.cipher,
      secret_iv: enc.iv,
      secret_tag: enc.tag,
      algorithm: account.algorithm,
      digits: account.digits,
      period: account.period,
      counter: account.counter,
      group_name: account.groupName ? account.groupName.trim() : '',
      note: account.note || '',
      icon_key: account.iconKey || visual.iconKey,
      is_pinned: account.isPinned ? 1 : 0,
      sort_order: account.sortOrder,
      created_at: account.createdAt,
      updated_at: account.updatedAt,
      deleted_at: account.deletedAt
    };
    await this.rdbStore.insert(TABLE_ACCOUNTS, bucket);
  }

  async updateAccount(account: OtpAccount, rewriteSecret: boolean = true): Promise<void> {
    if (!this.rdbStore) {
      return;
    }
    const bucket: relationalStore.ValuesBucket = {
      type: account.type,
      issuer: account.issuer.trim(),
      account_name: account.accountName.trim(),
      algorithm: account.algorithm,
      digits: account.digits,
      period: account.period,
      counter: account.counter,
      group_name: account.groupName ? account.groupName.trim() : '',
      note: account.note || '',
      icon_key: account.iconKey || 'default',
      is_pinned: account.isPinned ? 1 : 0,
      sort_order: account.sortOrder,
      updated_at: Date.now()
    };
    if (rewriteSecret) {
      const enc = await this.encryptSecret(account.secret);
      bucket['secret_cipher'] = enc.cipher;
      bucket['secret_iv'] = enc.iv;
      bucket['secret_tag'] = enc.tag;
    }
    const predicates = new relationalStore.RdbPredicates(TABLE_ACCOUNTS);
    predicates.equalTo('id', account.id);
    await this.rdbStore.update(bucket, predicates);
  }

  async incrementHotpCounter(id: string, nextCounter: number): Promise<void> {
    if (!this.rdbStore) {
      return;
    }
    const predicates = new relationalStore.RdbPredicates(TABLE_ACCOUNTS);
    predicates.equalTo('id', id);
    await this.rdbStore.update({ counter: nextCounter, updated_at: Date.now() }, predicates);
  }

  async softDelete(id: string): Promise<void> {
    if (!this.rdbStore) {
      return;
    }
    const predicates = new relationalStore.RdbPredicates(TABLE_ACCOUNTS);
    predicates.equalTo('id', id);
    await this.rdbStore.update({ deleted_at: Date.now(), is_pinned: 0 }, predicates);
  }

  async restore(id: string): Promise<void> {
    if (!this.rdbStore) {
      return;
    }
    const predicates = new relationalStore.RdbPredicates(TABLE_ACCOUNTS);
    predicates.equalTo('id', id);
    await this.rdbStore.update({ deleted_at: null, updated_at: Date.now() }, predicates);
  }

  async permanentDelete(id: string): Promise<void> {
    if (!this.rdbStore) {
      return;
    }
    const predicates = new relationalStore.RdbPredicates(TABLE_ACCOUNTS);
    predicates.equalTo('id', id);
    await this.rdbStore.delete(predicates);
  }

  async deleteAllAccounts(): Promise<void> {
    if (!this.rdbStore) {
      return;
    }
    const predicates = new relationalStore.RdbPredicates(TABLE_ACCOUNTS);
    await this.rdbStore.delete(predicates);
  }

  async renameGroup(oldGroupName: string, newGroupName: string): Promise<void> {
    if (!this.rdbStore) {
      return;
    }
    const predicates = new relationalStore.RdbPredicates(TABLE_ACCOUNTS);
    predicates.equalTo('group_name', oldGroupName);
    await this.rdbStore.update({ group_name: newGroupName, updated_at: Date.now() }, predicates);
  }

  async purgeExpiredTrash(): Promise<void> {
    if (!this.rdbStore) {
      return;
    }
    const cutoff = Date.now() - RECYCLE_RETENTION_MS;
    const predicates = new relationalStore.RdbPredicates(TABLE_ACCOUNTS);
    predicates.isNotNull('deleted_at').lessThan('deleted_at', cutoff);
    await this.rdbStore.delete(predicates);
  }
}
