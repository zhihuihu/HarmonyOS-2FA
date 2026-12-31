import { relationalStore } from '@kit.ArkData';
import { common, Want } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  base64Decode,
  base64Encode,
  bytesToUtf8,
  CLOUD_SYNC_SCHEMA_VERSION,
  CLOUD_VAULT_ID,
  decodeCloudVaultPayload,
  encodeCloudVaultPayload,
  inspectCloudPayloadMode,
  utf8ToBytes
} from '@zerokey/core';
import type {
  CloudPayloadDecodeResult,
  CloudSyncEncMode,
  CloudVaultSnapshot
} from '@zerokey/core';
import { HuksKeyService } from './HuksKeyService';
import { NativeCryptoProvider } from './NativeCryptoProvider';

const CLOUD_DB_NAME = 'zhihu_cloud_sync.db';
const TABLE_ENCRYPTED_VAULT = 'EncryptedVault';
const CLOUD_PREF = 'zhihu_cloud_sync_meta';

const KEY_ENABLED = 'cloud_sync_enabled';
const KEY_ENC_MODE = 'cloud_sync_enc_mode';
const KEY_REVISION = 'cloud_sync_revision';
const KEY_LAST_SYNC_AT = 'cloud_sync_last_sync_at';
const KEY_PASS_CIPHER = 'cloud_sync_pass_cipher';
const KEY_PASS_IV = 'cloud_sync_pass_iv';
const KEY_PASS_TAG = 'cloud_sync_pass_tag';
const AAD_PASS = 'zhihu2fa-local-sync-pass-v1';

// IMPORTANT: Huawei Cloud Space RDB sync requires NO `NOT NULL` constraints on any column,
// and exact column & table name match with HDC Console `zhihu_cloud_sync` -> `EncryptedVault`.
const CREATE_CLOUD_TABLE_SQL = `
CREATE TABLE IF NOT EXISTS ${TABLE_ENCRYPTED_VAULT} (
  vaultId TEXT PRIMARY KEY,
  encMode TEXT,
  schemaVer INTEGER,
  revision INTEGER,
  updatedAt INTEGER,
  accountCount INTEGER,
  cipherPayload TEXT
);`;

export type CloudSyncHealth =
  | 'idle'
  | 'syncing'
  | 'synced'
  | 'needs_passphrase'
  | 'system_disabled'
  | 'unsupported'
  | 'error';

export interface CloudSyncRecordRow {
  vaultId: string;
  encMode: string;
  schemaVer: number;
  revision: number;
  updatedAt: number;
  accountCount: number;
  cipherPayload: string;
}

export interface CloudSyncConfigState {
  enabled: boolean;
  encMode: CloudSyncEncMode;
  health: CloudSyncHealth;
  revision: number;
  lastSyncAt: number;
  remoteAccountCount: number;
  remoteUpdatedAt: number;
  lastError: string;
  supported: boolean;
}

export interface CloudPullResult {
  health: CloudSyncHealth;
  row: CloudSyncRecordRow | null;
  decoded: CloudPayloadDecodeResult | null;
  errorMessage: string;
}

/**
 * Dedicated Huawei Cloud Space structured RDB sync service.
 * - Uses SecurityLevel.S2 + encrypt:true in an isolated database (`zhihu_cloud_sync.db`)
 *   so local S4 + HUKS `zerokey_vault.db` remains untouched.
 * - Supports both 'cloud_auto' (Huawei Encrypted String) and 'passphrase_e2ee' (client AES-256-GCM).
 * - Gracefully degrades on HarmonyOS < 6.1.0 where RDB cloudSync is unavailable.
 */
export class CloudSyncService {
  private readonly crypto: NativeCryptoProvider;
  private readonly huks: HuksKeyService;
  private appContext: common.Context | null = null;
  private rdbStore: relationalStore.RdbStore | null = null;
  private observerRegistered: boolean = false;
  private onRemoteChangeCallback: (() => void) | null = null;
  private cloudObserver: ((accounts: Array<string>) => void) | null = null;

  private config: CloudSyncConfigState = {
    enabled: false,
    encMode: 'cloud_auto',
    health: 'idle',
    revision: 0,
    lastSyncAt: 0,
    remoteAccountCount: 0,
    remoteUpdatedAt: 0,
    lastError: '',
    supported: true
  };

  constructor(crypto: NativeCryptoProvider, huks: HuksKeyService) {
    this.crypto = crypto;
    this.huks = huks;
  }

  getState(): CloudSyncConfigState {
    return {
      enabled: this.config.enabled,
      encMode: this.config.encMode,
      health: this.config.health,
      revision: this.config.revision,
      lastSyncAt: this.config.lastSyncAt,
      remoteAccountCount: this.config.remoteAccountCount,
      remoteUpdatedAt: this.config.remoteUpdatedAt,
      lastError: this.config.lastError,
      supported: this.config.supported
    };
  }

  setRemoteChangeHandler(handler: () => void): void {
    this.onRemoteChangeCallback = handler;
  }

  async init(context: common.Context): Promise<CloudSyncConfigState> {
    this.appContext = context;
    await this.loadPrefs();
    await this.ensureCloudStore();
    return this.getState();
  }

  private async loadPrefs(): Promise<void> {
    if (!this.appContext) {
      return;
    }
    try {
      const pref = await preferences.getPreferences(this.appContext, CLOUD_PREF);
      const enabled = (await pref.get(KEY_ENABLED, false)) as boolean;
      const modeRaw = (await pref.get(KEY_ENC_MODE, 'cloud_auto')) as string;
      const encMode: CloudSyncEncMode = modeRaw === 'passphrase_e2ee' ? 'passphrase_e2ee' : 'cloud_auto';
      const revision = (await pref.get(KEY_REVISION, 0)) as number;
      const lastSyncAt = (await pref.get(KEY_LAST_SYNC_AT, 0)) as number;
      this.config.enabled = enabled;
      this.config.encMode = encMode;
      this.config.revision = revision;
      this.config.lastSyncAt = lastSyncAt;
      this.config.health = enabled ? (lastSyncAt > 0 ? 'synced' : 'idle') : 'idle';
    } catch {
      // Keep safe defaults
    }
  }

  private async persistPrefs(): Promise<void> {
    if (!this.appContext) {
      return;
    }
    try {
      const pref = await preferences.getPreferences(this.appContext, CLOUD_PREF);
      await pref.put(KEY_ENABLED, this.config.enabled);
      await pref.put(KEY_ENC_MODE, this.config.encMode);
      await pref.put(KEY_REVISION, this.config.revision);
      await pref.put(KEY_LAST_SYNC_AT, this.config.lastSyncAt);
      await pref.flush();
    } catch {
      // Best effort
    }
  }

  private classifyCloudError(err: BusinessError): CloudSyncHealth {
    const code = err && err.code !== undefined ? err.code : -1;
    const msg = err && err.message ? err.message.toLowerCase() : '';
    // 801 = capability not supported on this OS/device
    if (code === 801 || msg.includes('not support') || msg.includes('capability')) {
      return 'unsupported';
    }
    // Common ArkData / HiCloud codes when Huawei ID not logged in or system cloud sync switch is OFF
    if (
      code === 201 ||
      code === 14800014 ||
      code === 14800015 ||
      code === 14800028 ||
      code === 14800029 ||
      msg.includes('cloud') && (msg.includes('disable') || msg.includes('switch') || msg.includes('account'))
    ) {
      return 'system_disabled';
    }
    return 'error';
  }

  private async ensureCloudStore(): Promise<boolean> {
    if (!this.appContext) {
      return false;
    }
    if (this.rdbStore !== null) {
      return this.config.supported;
    }
    try {
      const storeConfig: relationalStore.StoreConfig = {
        name: CLOUD_DB_NAME,
        securityLevel: relationalStore.SecurityLevel.S2,
        encrypt: true
      };
      this.rdbStore = await relationalStore.getRdbStore(this.appContext, storeConfig);
      await this.rdbStore.executeSql(CREATE_CLOUD_TABLE_SQL);

      const distConfig: relationalStore.DistributedConfig = {
        autoSync: true
      };
      await this.rdbStore.setDistributedTables(
        [TABLE_ENCRYPTED_VAULT],
        relationalStore.DistributedType.DISTRIBUTED_CLOUD,
        distConfig
      );
      this.registerCloudObserver();
      this.config.supported = true;
      return true;
    } catch (err) {
      const biz = err as BusinessError;
      const health = this.classifyCloudError(biz);
      hilog.warn(0x0000, 'ZeroKey', 'CloudSync RDB setup failed: code=%{public}d msg=%{public}s',
        biz && biz.code !== undefined ? biz.code : -1,
        biz && biz.message ? biz.message : 'unknown');
      if (health === 'unsupported') {
        this.config.supported = false;
        this.config.health = 'unsupported';
      } else if (health === 'system_disabled') {
        this.config.supported = true;
        if (this.config.enabled) {
          this.config.health = 'system_disabled';
        }
      }
      return false;
    }
  }

  private registerCloudObserver(): void {
    if (!this.rdbStore || this.observerRegistered) {
      return;
    }
    try {
      this.cloudObserver = (_accounts: Array<string>) => {
        if (this.config.enabled && this.onRemoteChangeCallback) {
          this.onRemoteChangeCallback();
        }
      };
      this.rdbStore.on('dataChange', relationalStore.SubscribeType.SUBSCRIBE_TYPE_CLOUD, this.cloudObserver);
      this.observerRegistered = true;
    } catch (err) {
      hilog.warn(0x0000, 'ZeroKey', 'CloudSync dataChange observer registration skipped');
    }
  }

  async saveLocalPassphrase(passphrase: string): Promise<void> {
    if (!this.appContext) {
      return;
    }
    const dek = await this.huks.getOrCreateDataKey(this.appContext);
    const iv = await this.crypto.randomBytes(12);
    const enc = await this.crypto.aesGcmEncrypt(
      dek,
      utf8ToBytes(passphrase),
      iv,
      utf8ToBytes(AAD_PASS)
    );
    const pref = await preferences.getPreferences(this.appContext, CLOUD_PREF);
    await pref.put(KEY_PASS_CIPHER, base64Encode(enc.ciphertext));
    await pref.put(KEY_PASS_IV, base64Encode(enc.iv));
    await pref.put(KEY_PASS_TAG, base64Encode(enc.authTag));
    await pref.flush();
  }

  async loadLocalPassphrase(): Promise<string> {
    if (!this.appContext) {
      return '';
    }
    try {
      const pref = await preferences.getPreferences(this.appContext, CLOUD_PREF);
      const cipherB64 = (await pref.get(KEY_PASS_CIPHER, '')) as string;
      const ivB64 = (await pref.get(KEY_PASS_IV, '')) as string;
      const tagB64 = (await pref.get(KEY_PASS_TAG, '')) as string;
      if (!cipherB64 || !ivB64 || !tagB64) {
        return '';
      }
      const dek = await this.huks.getOrCreateDataKey(this.appContext);
      const plain = await this.crypto.aesGcmDecrypt(
        dek,
        base64Decode(cipherB64),
        base64Decode(ivB64),
        base64Decode(tagB64),
        utf8ToBytes(AAD_PASS)
      );
      return bytesToUtf8(plain);
    } catch {
      return '';
    }
  }

  async clearLocalPassphrase(): Promise<void> {
    if (!this.appContext) {
      return;
    }
    try {
      const pref = await preferences.getPreferences(this.appContext, CLOUD_PREF);
      await pref.delete(KEY_PASS_CIPHER);
      await pref.delete(KEY_PASS_IV);
      await pref.delete(KEY_PASS_TAG);
      await pref.flush();
    } catch {
      // Ignore
    }
  }

  async setEnabledAndMode(enabled: boolean, encMode: CloudSyncEncMode): Promise<void> {
    this.config.enabled = enabled;
    this.config.encMode = encMode;
    if (!enabled) {
      this.config.health = this.config.supported ? 'idle' : 'unsupported';
      this.config.lastError = '';
    }
    hilog.info(0x0000, 'ZeroKey', 'CloudSync setEnabledAndMode enabled=%{public}s mode=%{public}s',
      String(enabled), encMode);
    await this.persistPrefs();
  }

  setHealth(health: CloudSyncHealth, lastError: string = ''): void {
    this.config.health = health;
    this.config.lastError = lastError;
  }

  async readLocalCloudRow(): Promise<CloudSyncRecordRow | null> {
    if (!this.rdbStore) {
      await this.ensureCloudStore();
    }
    if (!this.rdbStore) {
      return null;
    }
    const predicates = new relationalStore.RdbPredicates(TABLE_ENCRYPTED_VAULT);
    predicates.equalTo('vaultId', CLOUD_VAULT_ID);
    const rs = await this.rdbStore.query(predicates);
    try {
      if (!rs.goToNextRow()) {
        return null;
      }
      const getStr = (col: string): string => {
        const idx = rs.getColumnIndex(col);
        return idx >= 0 && !rs.isColumnNull(idx) ? rs.getString(idx) : '';
      };
      const getNum = (col: string): number => {
        const idx = rs.getColumnIndex(col);
        return idx >= 0 && !rs.isColumnNull(idx) ? rs.getLong(idx) : 0;
      };
      return {
        vaultId: getStr('vaultId') || CLOUD_VAULT_ID,
        encMode: getStr('encMode') || 'cloud_auto',
        schemaVer: getNum('schemaVer') || CLOUD_SYNC_SCHEMA_VERSION,
        revision: getNum('revision'),
        updatedAt: getNum('updatedAt'),
        accountCount: getNum('accountCount'),
        cipherPayload: getStr('cipherPayload')
      };
    } finally {
      rs.close();
    }
  }

  private async upsertLocalCloudRow(row: CloudSyncRecordRow): Promise<void> {
    if (!this.rdbStore) {
      await this.ensureCloudStore();
    }
    if (!this.rdbStore) {
      throw new Error('云同步数据库未就绪');
    }
    const bucket: relationalStore.ValuesBucket = {
      vaultId: row.vaultId,
      encMode: row.encMode,
      schemaVer: row.schemaVer,
      revision: row.revision,
      updatedAt: row.updatedAt,
      accountCount: row.accountCount,
      cipherPayload: row.cipherPayload
    };
    const existing = await this.readLocalCloudRow();
    if (existing === null) {
      await this.rdbStore.insert(TABLE_ENCRYPTED_VAULT, bucket);
    } else {
      const predicates = new relationalStore.RdbPredicates(TABLE_ENCRYPTED_VAULT);
      predicates.equalTo('vaultId', CLOUD_VAULT_ID);
      await this.rdbStore.update(bucket, predicates);
    }
  }

  private runRdbCloudSync(mode: relationalStore.SyncMode): Promise<void> {
    return new Promise<void>((resolve, reject) => {
      if (!this.rdbStore) {
        reject(new Error('云同步数据库未初始化'));
        return;
      }
      try {
        this.rdbStore.cloudSync(
          mode,
          [TABLE_ENCRYPTED_VAULT],
          (_progress: relationalStore.ProgressDetails) => {
            // Progress updates observed silently
          },
          (err: BusinessError) => {
            if (err) {
              reject(err);
            } else {
              resolve();
            }
          }
        );
      } catch (err) {
        reject(err as Error);
      }
    });
  }

  /**
   * Pulls the latest cloud record from Huawei Cloud Space and attempts to decode it.
   */
  async pullAndDecode(overridePassphrase?: string): Promise<CloudPullResult> {
    const ready = await this.ensureCloudStore();
    if (!ready) {
      return {
        health: this.config.supported ? 'system_disabled' : 'unsupported',
        row: null,
        decoded: null,
        errorMessage: this.config.supported ? '请在系统云空间开启知护2FA开关' : '当前系统暂不支持华为云同步'
      };
    }

    try {
      await this.runRdbCloudSync(relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST);
    } catch (err) {
      const biz = err as BusinessError;
      const health = this.classifyCloudError(biz);
      this.config.health = health;
      this.config.lastError = biz && biz.message ? biz.message : '拉取云端数据失败';
      return {
        health,
        row: null,
        decoded: null,
        errorMessage: this.config.lastError
      };
    }

    const row = await this.readLocalCloudRow();
    if (!row || !row.cipherPayload) {
      return {
        health: 'synced',
        row: null,
        decoded: null,
        errorMessage: ''
      };
    }

    this.config.remoteAccountCount = row.accountCount;
    this.config.remoteUpdatedAt = row.updatedAt;

    const detectedMode = inspectCloudPayloadMode(row.cipherPayload);
    let pass = overridePassphrase;
    if (detectedMode === 'passphrase_e2ee' && !pass) {
      pass = await this.loadLocalPassphrase();
    }

    const decoded = await decodeCloudVaultPayload(row.cipherPayload, this.crypto, pass);
    if (decoded.status === 'needs_passphrase' || decoded.status === 'wrong_passphrase') {
      this.config.health = 'needs_passphrase';
      this.config.encMode = 'passphrase_e2ee';
      await this.persistPrefs();
      return {
        health: 'needs_passphrase',
        row,
        decoded,
        errorMessage: decoded.status === 'wrong_passphrase' ? '同步口令不正确，请重试' : ''
      };
    }

    if (decoded.status === 'corrupted') {
      this.config.health = 'error';
      this.config.lastError = '云端数据格式异常';
      return {
        health: 'error',
        row,
        decoded,
        errorMessage: '云端数据格式异常'
      };
    }

    if (row.revision > this.config.revision) {
      this.config.revision = row.revision;
    }
    return {
      health: 'synced',
      row,
      decoded,
      errorMessage: ''
    };
  }

  /**
   * Encodes and pushes the merged snapshot to Huawei Cloud Space.
   */
  async pushSnapshot(
    snapshot: CloudVaultSnapshot,
    mode: CloudSyncEncMode,
    passphrase?: string
  ): Promise<CloudSyncHealth> {
    const ready = await this.ensureCloudStore();
    if (!ready) {
      return this.config.supported ? 'system_disabled' : 'unsupported';
    }

    const effectivePass = mode === 'passphrase_e2ee'
      ? (passphrase || (await this.loadLocalPassphrase()))
      : undefined;

    const cipherPayload = await encodeCloudVaultPayload(snapshot, mode, this.crypto, effectivePass);
    const now = Date.now();
    const nextRevision = this.config.revision + 1;
    let activeCount = 0;
    for (let i = 0; i < snapshot.accounts.length; i++) {
      if (snapshot.accounts[i].deletedAt === null) {
        activeCount++;
      }
    }

    await this.upsertLocalCloudRow({
      vaultId: CLOUD_VAULT_ID,
      encMode: mode,
      schemaVer: CLOUD_SYNC_SCHEMA_VERSION,
      revision: nextRevision,
      updatedAt: now,
      accountCount: activeCount,
      cipherPayload
    });

    try {
      await this.runRdbCloudSync(relationalStore.SyncMode.SYNC_MODE_TIME_FIRST);
      this.config.encMode = mode;
      this.config.revision = nextRevision;
      this.config.lastSyncAt = now;
      this.config.remoteAccountCount = activeCount;
      this.config.remoteUpdatedAt = now;
      this.config.health = 'synced';
      this.config.lastError = '';
      await this.persistPrefs();
      return 'synced';
    } catch (err) {
      const biz = err as BusinessError;
      const health = this.classifyCloudError(biz);
      this.config.health = health;
      this.config.lastError = biz && biz.message ? biz.message : '云端同步失败';
      return health;
    }
  }

  /**
   * Deletes the cloud snapshot row and pushes the deletion to Huawei Cloud Space.
   */
  async clearCloudCopy(): Promise<void> {
    const ready = await this.ensureCloudStore();
    if (!ready || !this.rdbStore) {
      return;
    }
    try {
      const predicates = new relationalStore.RdbPredicates(TABLE_ENCRYPTED_VAULT);
      predicates.equalTo('vaultId', CLOUD_VAULT_ID);
      await this.rdbStore.delete(predicates);
      await this.runRdbCloudSync(relationalStore.SyncMode.SYNC_MODE_TIME_FIRST);
    } catch (err) {
      hilog.warn(0x0000, 'ZeroKey', 'clearCloudCopy cloudSync warning');
    }
    this.config.revision = 0;
    this.config.lastSyncAt = 0;
    this.config.remoteAccountCount = 0;
    this.config.remoteUpdatedAt = 0;
    await this.clearLocalPassphrase();
    await this.persistPrefs();
  }

  async wipeLocalMetaOnly(): Promise<void> {
    this.config.enabled = false;
    this.config.encMode = 'cloud_auto';
    this.config.revision = 0;
    this.config.lastSyncAt = 0;
    this.config.remoteAccountCount = 0;
    this.config.remoteUpdatedAt = 0;
    this.config.health = this.config.supported ? 'idle' : 'unsupported';
    this.config.lastError = '';
    if (this.appContext) {
      try {
        const pref = await preferences.getPreferences(this.appContext, CLOUD_PREF);
        await pref.clear();
        await pref.flush();
      } catch {
        // Ignore
      }
    }
    if (this.rdbStore) {
      try {
        const predicates = new relationalStore.RdbPredicates(TABLE_ENCRYPTED_VAULT);
        await this.rdbStore.delete(predicates);
      } catch {
        // Ignore
      }
    }
  }

  async openSystemCloudSettings(uiContext: common.UIAbilityContext): Promise<boolean> {
    const wants: Want[] = [
      {
        bundleName: 'com.huawei.hmos.settings',
        abilityName: 'com.huawei.hmos.settings.MainAbility',
        uri: 'cloud_space'
      },
      {
        bundleName: 'com.huawei.hmos.settings',
        abilityName: 'com.huawei.hmos.settings.MainAbility'
      }
    ];
    for (let i = 0; i < wants.length; i++) {
      try {
        await uiContext.startAbility(wants[i]);
        return true;
      } catch {
        // Try fallback Settings main ability
      }
    }
    return false;
  }
}
