import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import {
  CLOUD_SYNC_SCHEMA_VERSION,
  mergeCloudVaultSnapshots
} from '@zerokey/core';
import type {
  CloudSyncEncMode,
  CloudVaultSnapshot,
  DeletedTombstone,
  OtpAccount,
  OtpEntryInput
} from '@zerokey/core';
import { AuthService } from './AuthService';
import { CloudSyncConfigState, CloudSyncHealth, CloudSyncService } from './CloudSyncService';
import { HuaweiAccountProfile, HuaweiAccountService, HuaweiSignInResult } from './HuaweiAccountService';
import { HuksKeyService } from './HuksKeyService';
import { NativeCryptoProvider } from './NativeCryptoProvider';
import { PersistentAssetStore } from './PersistentAssetStore';
import { ScanService } from './ScanService';
import { TransferService } from './TransferService';
import { VaultRepository } from './VaultRepository';
import { normalizeUiStyle, UiStyle } from '../theme/AppTheme';

const SETTINGS_PREF = 'zerokey_user_settings';
const KEY_CUSTOM_GROUPS = 'custom_groups_v1';
const KEY_DEFAULT_GROUP_DISMISSED = 'default_group_dismissed_v1';
const KEY_DELETED_TOMBSTONES = 'deleted_tombstones_v1';
export const DEFAULT_GROUP_NAME = '默认分组';

export type VaultLoadState = 'loading' | 'ready' | 'error';

export interface AppSettings {
  biometricLockEnabled: boolean;
  lockTimeoutSeconds: number;
  privacyModeEnabled: boolean;
  uiStyle: UiStyle;
}

export interface InMemoryImportSession {
  mode: 'source' | 'single_confirm' | 'batch_preview';
  rawPayload: string;
  singleEntry: OtpEntryInput | null;
}

const DEFAULT_SETTINGS: AppSettings = {
  biometricLockEnabled: false,
  lockTimeoutSeconds: 60,
  privacyModeEnabled: false,
  uiStyle: 'classic'
};

/**
 * Application-wide singleton coordinator bridging HarmonyOS kits, RDB vault,
 * global lock boundary, and memory-only import sessions.
 */
export class VaultStore {
  private static instance: VaultStore | null = null;

  readonly crypto: NativeCryptoProvider = new NativeCryptoProvider();
  readonly huks: HuksKeyService = new HuksKeyService(this.crypto);
  readonly repo: VaultRepository = new VaultRepository(this.crypto, this.huks);
  readonly auth: AuthService = new AuthService(this.crypto);
  readonly scan: ScanService = new ScanService();
  readonly transfer: TransferService = new TransferService();
  readonly assetStore: PersistentAssetStore = new PersistentAssetStore();
  readonly huaweiAccount: HuaweiAccountService = new HuaweiAccountService();
  readonly cloudSync: CloudSyncService = new CloudSyncService(this.crypto, this.huks);

  private context: common.Context | null = null;
  private mainWindow: window.Window | null = null;
  private settings: AppSettings = {
    biometricLockEnabled: DEFAULT_SETTINGS.biometricLockEnabled,
    lockTimeoutSeconds: DEFAULT_SETTINGS.lockTimeoutSeconds,
    privacyModeEnabled: DEFAULT_SETTINGS.privacyModeEnabled,
    uiStyle: DEFAULT_SETTINGS.uiStyle
  };
  private accounts: OtpAccount[] = [];
  private trashAccounts: OtpAccount[] = [];
  private savedGroups: string[] = [];
  private defaultGroupDismissed: boolean = false;
  private deletedTombstones: DeletedTombstone[] = [];
  private initialized: boolean = false;
  private backgroundAtMs: number = 0;
  private externalSystemFlowActive: boolean = false;
  private externalSystemFlowEndTimer: number = -1;
  private importSession: InMemoryImportSession | null = null;
  private lastAddedAccountId: string = '';
  private lockCycleEpoch: number = 0;
  private lastAutoPromptedLockEpoch: number = -1;
  private revisionSeq: number = 0;
  private cloudRevisionSeq: number = 0;
  private cloudSyncTimer: number = -1;
  private isCloudSyncRunning: boolean = false;
  private lastRenamedFrom: string = '';
  private lastRenamedTo: string = '';

  private bumpVaultRevision(): void {
    this.revisionSeq++;
    AppStorage.setOrCreate<number>('vaultRevision', this.revisionSeq);
  }

  private bumpCloudSyncRevision(): void {
    this.cloudRevisionSeq++;
    AppStorage.setOrCreate<number>('cloudSyncRevision', this.cloudRevisionSeq);
  }

  consumeLastGroupRename(): [string, string] | null {
    if (!this.lastRenamedFrom || !this.lastRenamedTo) {
      return null;
    }
    const pair: [string, string] = [this.lastRenamedFrom, this.lastRenamedTo];
    this.lastRenamedFrom = '';
    this.lastRenamedTo = '';
    return pair;
  }

  static getInstance(): VaultStore {
    if (VaultStore.instance === null) {
      VaultStore.instance = new VaultStore();
    }
    return VaultStore.instance;
  }

  async init(context: common.Context): Promise<void> {
    this.context = context;
    if (this.initialized) {
      return;
    }
    AppStorage.setOrCreate<string>('vaultLoadState', 'loading');
    AppStorage.setOrCreate<string>('vaultLoadError', '');
    AppStorage.setOrCreate<number>('sensitiveClearEpoch', 0);

    try {
      await this.loadSettings();
      await this.repo.init(context);
      await this.refreshAccounts();
      await this.reconcilePersistentAssets();
      await this.huaweiAccount.init(context);
      await this.cloudSync.init(context);
      this.cloudSync.setRemoteChangeHandler(() => {
        this.syncWithHuaweiCloud(false);
      });
      this.initialized = true;
      if (this.settings.biometricLockEnabled) {
        this.lockCycleEpoch++;
      }
      AppStorage.setOrCreate<boolean>('isVaultLocked', this.settings.biometricLockEnabled);
      AppStorage.setOrCreate<string>('vaultLoadState', 'ready');
      this.bumpCloudSyncRevision();

      // Non-blocking background refresh of Huawei ID profile & cloud sync
      this.huaweiAccount.trySilentRefresh(context).then(() => {
        this.bumpCloudSyncRevision();
      }).catch(() => {});
      if (this.cloudSync.getState().enabled && this.cloudSync.getState().supported) {
        this.syncWithHuaweiCloud(false);
      }
    } catch (err) {
      const biz = err as BusinessError;
      const codeStr = biz && biz.code !== undefined ? `(${biz.code}) ` : '';
      const msgStr = biz && biz.message ? biz.message : '本地密钥库读取失败';
      hilog.error(0x0000, 'ZeroKey', 'VaultStore init failed: %{public}s%{public}s', codeStr, msgStr);
      AppStorage.setOrCreate<string>('vaultLoadState', 'error');
      AppStorage.setOrCreate<string>('vaultLoadError', `${codeStr}${msgStr}`);
    }
  }

  async retryInit(): Promise<void> {
    if (!this.context) {
      return;
    }
    this.initialized = false;
    await this.init(this.context);
  }

  attachMainWindow(win: window.Window): void {
    this.mainWindow = win;
    this.applyWindowPrivacyMode(this.settings.privacyModeEnabled);
  }

  applyWindowPrivacyMode(enabled: boolean): void {
    if (!this.mainWindow) {
      return;
    }
    try {
      this.mainWindow.setWindowPrivacyMode(enabled);
    } catch {
      // Ignore on devices/emulators that restrict privacy mode API
    }
  }

  /**
   * Marks temporary transition to system ScanKit / PhotoPicker / DocumentPicker / UserAuth
   * so returning to foreground does not falsely clear session or trigger lock.
   */
  beginExternalSystemFlow(): void {
    if (this.externalSystemFlowEndTimer !== -1) {
      clearTimeout(this.externalSystemFlowEndTimer);
      this.externalSystemFlowEndTimer = -1;
    }
    this.externalSystemFlowActive = true;
  }

  endExternalSystemFlow(): void {
    if (this.externalSystemFlowEndTimer !== -1) {
      clearTimeout(this.externalSystemFlowEndTimer);
    }
    this.externalSystemFlowEndTimer = setTimeout(() => {
      this.externalSystemFlowEndTimer = -1;
      this.externalSystemFlowActive = false;
    }, 600);
  }

  private bumpSensitiveClearEpoch(): void {
    const cur = AppStorage.get<number>('sensitiveClearEpoch') || 0;
    AppStorage.setOrCreate<number>('sensitiveClearEpoch', cur + 1);
  }

  onEnterBackground(): void {
    this.backgroundAtMs = Date.now();
    AppStorage.setOrCreate<boolean>('isBackgroundBlur', true);
    if (!this.externalSystemFlowActive) {
      this.bumpSensitiveClearEpoch();
    }
  }

  onEnterForeground(): void {
    AppStorage.setOrCreate<boolean>('isBackgroundBlur', false);
    if (this.externalSystemFlowActive) {
      return;
    }
    if (this.settings.biometricLockEnabled) {
      const elapsedSec = (Date.now() - this.backgroundAtMs) / 1000;
      if (this.backgroundAtMs > 0 && elapsedSec >= this.settings.lockTimeoutSeconds) {
        this.huks.clearMemoryCache();
        this.clearImportSession();
        this.bumpSensitiveClearEpoch();
        this.lockCycleEpoch++;
        AppStorage.setOrCreate<boolean>('isVaultLocked', true);
      }
    }
    const cloudSt = this.cloudSync.getState();
    if (
      this.initialized &&
      cloudSt.enabled &&
      cloudSt.supported &&
      cloudSt.health !== 'needs_passphrase' &&
      Date.now() - cloudSt.lastSyncAt > 60_000
    ) {
      this.syncWithHuaweiCloud(false);
    }
  }

  tryClaimAutoUnlockPrompt(): boolean {
    if (!AppStorage.get<boolean>('isVaultLocked') || AppStorage.get<boolean>('isBackgroundBlur')) {
      return false;
    }
    if (this.lastAutoPromptedLockEpoch === this.lockCycleEpoch) {
      return false;
    }
    this.lastAutoPromptedLockEpoch = this.lockCycleEpoch;
    return true;
  }

  // Memory-only import session handoff (secrets never placed in router params)
  setImportSession(session: InMemoryImportSession): void {
    this.importSession = session;
  }

  consumeImportSession(): InMemoryImportSession | null {
    const s = this.importSession;
    this.importSession = null;
    return s;
  }

  clearImportSession(): void {
    this.importSession = null;
  }

  setLastAddedAccountId(id: string): void {
    this.lastAddedAccountId = id;
  }

  consumeLastAddedAccountId(): string {
    const id = this.lastAddedAccountId;
    this.lastAddedAccountId = '';
    return id;
  }

  getSettings(): AppSettings {
    return {
      biometricLockEnabled: this.settings.biometricLockEnabled,
      lockTimeoutSeconds: this.settings.lockTimeoutSeconds,
      privacyModeEnabled: this.settings.privacyModeEnabled,
      uiStyle: this.settings.uiStyle
    };
  }

  async updateSettings(next: AppSettings): Promise<void> {
    const normalizedStyle = normalizeUiStyle(next.uiStyle);
    const saved: AppSettings = {
      biometricLockEnabled: next.biometricLockEnabled,
      lockTimeoutSeconds: next.lockTimeoutSeconds,
      privacyModeEnabled: next.privacyModeEnabled,
      uiStyle: normalizedStyle
    };
    if (this.context) {
      const pref = await preferences.getPreferences(this.context, SETTINGS_PREF);
      await pref.put('biometricLockEnabled', saved.biometricLockEnabled);
      await pref.put('lockTimeoutSeconds', saved.lockTimeoutSeconds);
      await pref.put('privacyModeEnabled', saved.privacyModeEnabled);
      await pref.put('uiStyle', saved.uiStyle);
      await pref.flush();
    }
    this.settings = saved;
    AppStorage.setOrCreate<string>('uiStyle', saved.uiStyle);
    this.applyWindowPrivacyMode(saved.privacyModeEnabled);
    this.bumpVaultRevision();
  }

  private async loadSettings(): Promise<void> {
    if (!this.context) {
      return;
    }
    const pref = await preferences.getPreferences(this.context, SETTINGS_PREF);
    const rawStyle = (await pref.get('uiStyle', DEFAULT_SETTINGS.uiStyle)) as string;
    this.settings = {
      biometricLockEnabled: (await pref.get('biometricLockEnabled', DEFAULT_SETTINGS.biometricLockEnabled)) as boolean,
      lockTimeoutSeconds: (await pref.get('lockTimeoutSeconds', DEFAULT_SETTINGS.lockTimeoutSeconds)) as number,
      privacyModeEnabled: (await pref.get('privacyModeEnabled', DEFAULT_SETTINGS.privacyModeEnabled)) as boolean,
      uiStyle: normalizeUiStyle(rawStyle)
    };
    AppStorage.setOrCreate<string>('uiStyle', this.settings.uiStyle);
    this.applyWindowPrivacyMode(this.settings.privacyModeEnabled);
    const rawGroups = (await pref.get(KEY_CUSTOM_GROUPS, '[]')) as string;
    try {
      const parsed = JSON.parse(rawGroups) as string[];
      this.savedGroups = Array.isArray(parsed) ? parsed : [];
    } catch {
      this.savedGroups = [];
    }
    this.defaultGroupDismissed = (await pref.get(KEY_DEFAULT_GROUP_DISMISSED, false)) as boolean;
    const rawTombstones = (await pref.get(KEY_DELETED_TOMBSTONES, '[]')) as string;
    try {
      const parsedT = JSON.parse(rawTombstones) as DeletedTombstone[];
      this.deletedTombstones = Array.isArray(parsedT) ? parsedT : [];
    } catch {
      this.deletedTombstones = [];
    }
  }

  private async persistTombstones(): Promise<void> {
    if (!this.context) {
      return;
    }
    const cutoff = Date.now() - 90 * 24 * 60 * 60 * 1000;
    this.deletedTombstones = this.deletedTombstones.filter((t: DeletedTombstone) => t.deletedAt >= cutoff);
    const pref = await preferences.getPreferences(this.context, SETTINGS_PREF);
    await pref.put(KEY_DELETED_TOMBSTONES, JSON.stringify(this.deletedTombstones));
    await pref.flush();
  }

  async refreshAccounts(): Promise<void> {
    const all = await this.repo.listAll(true);
    const active: OtpAccount[] = [];
    const trashed: OtpAccount[] = [];
    for (let i = 0; i < all.length; i++) {
      if (all[i].deletedAt === null) {
        active.push(all[i]);
      } else {
        trashed.push(all[i]);
      }
    }
    this.accounts = active;
    this.trashAccounts = trashed;
    this.bumpVaultRevision();
  }

  getActiveAccounts(): OtpAccount[] {
    return this.accounts.slice();
  }

  getTrashAccounts(): OtpAccount[] {
    return this.trashAccounts.slice();
  }

  findById(id: string): OtpAccount | undefined {
    for (let i = 0; i < this.accounts.length; i++) {
      if (this.accounts[i].id === id) {
        return this.accounts[i];
      }
    }
    return undefined;
  }

  private async reconcilePersistentAssets(): Promise<void> {
    const localAll = this.accounts.concat(this.trashAccounts);
    const isFreshEmptyVault =
      localAll.length === 0 && this.savedGroups.length === 0 && !this.defaultGroupDismissed;

    if (isFreshEmptyVault) {
      const persisted = await this.assetStore.loadAll();
      const hasPersistedAccounts = persisted.accounts.length > 0;
      const hasPersistedGroups =
        persisted.hasMeta && (persisted.groups.length > 0 || persisted.defaultGroupDismissed);
      if (!hasPersistedAccounts && !hasPersistedGroups) {
        return;
      }

      const now = Date.now();
      const retentionMs = 30 * 24 * 60 * 60 * 1000;
      let restoredCount = 0;
      for (let i = 0; i < persisted.accounts.length; i++) {
        const acc = persisted.accounts[i];
        if (acc.deletedAt !== null && now - acc.deletedAt > retentionMs) {
          await this.assetStore.removeAccount(acc.id);
          continue;
        }
        try {
          await this.repo.restoreAccountRecord(acc);
          restoredCount++;
        } catch (err) {
          hilog.warn(0x0000, 'ZeroKey', 'Restore account %{public}s failed', acc.id);
        }
      }

      if (persisted.hasMeta) {
        this.savedGroups = persisted.groups;
        this.defaultGroupDismissed = persisted.defaultGroupDismissed;
        await this.persistSavedGroupsToPrefsOnly();
      }
      await this.refreshAccounts();
      hilog.info(0x0000, 'ZeroKey', 'Restored %{public}d accounts from AssetStore after reinstall', restoredCount);
      return;
    }

    // Backfill existing local vault into AssetStore so previously created accounts survive future uninstalls
    await this.assetStore.syncAll(localAll, this.savedGroups, this.defaultGroupDismissed);
    hilog.info(0x0000, 'ZeroKey', 'Synced %{public}d accounts to AssetStore', localAll.length);
  }

  private async persistSavedGroupsToPrefsOnly(): Promise<void> {
    if (!this.context) {
      return;
    }
    const pref = await preferences.getPreferences(this.context, SETTINGS_PREF);
    await pref.put(KEY_CUSTOM_GROUPS, JSON.stringify(this.savedGroups));
    await pref.put(KEY_DEFAULT_GROUP_DISMISSED, this.defaultGroupDismissed);
    await pref.flush();
  }

  private async persistSavedGroups(): Promise<void> {
    await this.persistSavedGroupsToPrefsOnly();
    await this.assetStore.saveMeta(this.savedGroups, this.defaultGroupDismissed);
  }

  getAllGroups(): string[] {
    const set = new Set<string>();
    if (!this.defaultGroupDismissed) {
      set.add(DEFAULT_GROUP_NAME);
    }
    for (let i = 0; i < this.savedGroups.length; i++) {
      const g = this.savedGroups[i].trim();
      if (g) {
        set.add(g);
      }
    }
    for (let i = 0; i < this.accounts.length; i++) {
      const g = (this.accounts[i].groupName || '').trim();
      if (g) {
        set.add(g);
      }
    }
    const list: string[] = [];
    set.forEach((g: string) => list.push(g));
    return list;
  }

  getDefaultGroupForNewAccount(): string {
    if (!this.defaultGroupDismissed) {
      return DEFAULT_GROUP_NAME;
    }
    const all = this.getAllGroups();
    return all.length > 0 ? all[0] : '';
  }

  getDeleteFallbackGroup(groupName: string): string {
    if (groupName !== DEFAULT_GROUP_NAME && !this.defaultGroupDismissed) {
      return DEFAULT_GROUP_NAME;
    }
    return '';
  }

  getGroupAccountCount(groupName: string): number {
    let count = 0;
    for (let i = 0; i < this.accounts.length; i++) {
      if ((this.accounts[i].groupName || '').trim() === groupName) {
        count++;
      }
    }
    return count;
  }

  async createGroup(name: string): Promise<boolean> {
    const cleaned = name.trim();
    if (!cleaned) {
      return false;
    }
    const existing = this.getAllGroups();
    if (existing.indexOf(cleaned) >= 0) {
      return false;
    }
    if (cleaned === DEFAULT_GROUP_NAME) {
      this.defaultGroupDismissed = false;
    } else {
      this.savedGroups.push(cleaned);
    }
    await this.persistSavedGroups();
    this.bumpVaultRevision();
    this.scheduleDebouncedCloudSync();
    return true;
  }

  async renameGroup(oldName: string, newName: string): Promise<boolean> {
    const cleaned = newName.trim();
    if (!cleaned || cleaned === oldName) {
      return false;
    }
    const existing = this.getAllGroups();
    if (existing.indexOf(cleaned) >= 0) {
      return false;
    }
    if (oldName === DEFAULT_GROUP_NAME) {
      this.defaultGroupDismissed = true;
      if (this.savedGroups.indexOf(cleaned) < 0) {
        this.savedGroups.unshift(cleaned);
      }
    } else {
      const idx = this.savedGroups.indexOf(oldName);
      if (cleaned === DEFAULT_GROUP_NAME) {
        this.defaultGroupDismissed = false;
        if (idx >= 0) {
          this.savedGroups.splice(idx, 1);
        }
      } else if (idx >= 0) {
        this.savedGroups[idx] = cleaned;
      } else if (this.savedGroups.indexOf(cleaned) < 0) {
        this.savedGroups.push(cleaned);
      }
    }
    await this.persistSavedGroups();
    await this.repo.renameGroup(oldName, cleaned);
    this.lastRenamedFrom = oldName;
    this.lastRenamedTo = cleaned;
    await this.refreshAccounts();
    await this.assetStore.syncAll(this.accounts.concat(this.trashAccounts), this.savedGroups, this.defaultGroupDismissed);
    this.scheduleDebouncedCloudSync();
    return true;
  }

  async deleteGroup(name: string): Promise<boolean> {
    const fallback = this.getDeleteFallbackGroup(name);
    if (name === DEFAULT_GROUP_NAME) {
      this.defaultGroupDismissed = true;
    }
    this.savedGroups = this.savedGroups.filter((g: string) => g !== name);
    await this.persistSavedGroups();
    await this.repo.renameGroup(name, fallback);
    await this.refreshAccounts();
    await this.assetStore.syncAll(this.accounts.concat(this.trashAccounts), this.savedGroups, this.defaultGroupDismissed);
    this.scheduleDebouncedCloudSync();
    return true;
  }

  async moveAccountToGroup(account: OtpAccount, targetGroup: string): Promise<void> {
    const cleaned = targetGroup.trim();
    if (cleaned === DEFAULT_GROUP_NAME) {
      this.defaultGroupDismissed = false;
      await this.persistSavedGroups();
    } else if (cleaned && this.savedGroups.indexOf(cleaned) < 0) {
      this.savedGroups.push(cleaned);
      await this.persistSavedGroups();
    }
    account.groupName = cleaned;
    await this.repo.updateAccount(account, false);
    await this.assetStore.upsertAccount(account);
    await this.refreshAccounts();
    this.scheduleDebouncedCloudSync();
  }

  async addAccount(entry: OtpEntryInput): Promise<OtpAccount> {
    const inserted = await this.repo.insertAccount(entry);
    await this.assetStore.upsertAccount(inserted);
    await this.refreshAccounts();
    this.scheduleDebouncedCloudSync();
    return inserted;
  }

  async saveAccount(account: OtpAccount, rewriteSecret: boolean = true): Promise<void> {
    await this.repo.updateAccount(account, rewriteSecret);
    await this.assetStore.upsertAccount(account);
    await this.refreshAccounts();
    this.scheduleDebouncedCloudSync();
  }

  async togglePin(account: OtpAccount): Promise<void> {
    account.isPinned = !account.isPinned;
    await this.repo.updateAccount(account, false);
    await this.assetStore.upsertAccount(account);
    await this.refreshAccounts();
    this.scheduleDebouncedCloudSync();
  }

  async stepHotp(account: OtpAccount): Promise<void> {
    const nextCounter = account.counter + 1;
    await this.repo.incrementHotpCounter(account.id, nextCounter);
    account.counter = nextCounter;
    await this.assetStore.upsertAccount(account);
    await this.refreshAccounts();
    this.scheduleDebouncedCloudSync();
  }

  async moveToTrash(id: string): Promise<void> {
    await this.repo.softDelete(id);
    await this.refreshAccounts();
    for (let i = 0; i < this.trashAccounts.length; i++) {
      if (this.trashAccounts[i].id === id) {
        await this.assetStore.upsertAccount(this.trashAccounts[i]);
        break;
      }
    }
    this.scheduleDebouncedCloudSync();
  }

  async restoreFromTrash(id: string): Promise<void> {
    await this.repo.restore(id);
    await this.refreshAccounts();
    for (let i = 0; i < this.accounts.length; i++) {
      if (this.accounts[i].id === id) {
        await this.assetStore.upsertAccount(this.accounts[i]);
        break;
      }
    }
    this.scheduleDebouncedCloudSync();
  }

  async deleteForever(id: string): Promise<void> {
    await this.repo.permanentDelete(id);
    await this.assetStore.removeAccount(id);
    this.deletedTombstones.push({ id, deletedAt: Date.now() });
    await this.persistTombstones();
    await this.refreshAccounts();
    this.scheduleDebouncedCloudSync();
  }

  // ==================== Huawei Account & Cloud Sync ====================

  getHuaweiAccountProfile(): HuaweiAccountProfile {
    return this.huaweiAccount.getProfile();
  }

  getCloudSyncState(): CloudSyncConfigState {
    return this.cloudSync.getState();
  }

  getCloudSyncSummaryText(): string {
    const st = this.cloudSync.getState();
    if (!st.supported) {
      return '系统不支持';
    }
    if (!st.enabled) {
      return '未开启';
    }
    if (st.health === 'needs_passphrase') {
      return '待解锁';
    }
    if (st.health === 'system_disabled') {
      return '系统未开';
    }
    if (st.health === 'syncing') {
      return '同步中';
    }
    if (st.lastSyncAt > 0) {
      return st.encMode === 'passphrase_e2ee' ? '已同步 · 独立口令' : '已同步 · 自动加密';
    }
    return '已开启';
  }

  async refreshHuaweiAccountSilently(context?: common.Context): Promise<HuaweiAccountProfile> {
    const profile = await this.huaweiAccount.trySilentRefresh(context);
    this.bumpCloudSyncRevision();
    return profile;
  }

  async signInHuaweiAccount(context?: common.Context): Promise<HuaweiSignInResult> {
    this.beginExternalSystemFlow();
    try {
      const result = await this.huaweiAccount.signIn(context);
      this.bumpCloudSyncRevision();
      return result;
    } finally {
      this.endExternalSystemFlow();
    }
  }

  private buildLocalSnapshot(): CloudVaultSnapshot {
    return {
      schemaVer: CLOUD_SYNC_SCHEMA_VERSION,
      exportedAt: Date.now(),
      accounts: this.accounts.concat(this.trashAccounts),
      groups: this.savedGroups.slice(),
      defaultGroupDismissed: this.defaultGroupDismissed,
      tombstones: this.deletedTombstones.slice()
    };
  }

  private async applyMergedSnapshotToLocal(merged: CloudVaultSnapshot): Promise<void> {
    await this.repo.deleteAllAccounts();
    for (let i = 0; i < merged.accounts.length; i++) {
      await this.repo.restoreAccountRecord(merged.accounts[i]);
    }
    this.savedGroups = merged.groups.slice();
    this.defaultGroupDismissed = merged.defaultGroupDismissed;
    this.deletedTombstones = merged.tombstones.slice();
    await this.persistSavedGroupsToPrefsOnly();
    await this.persistTombstones();
    await this.assetStore.wipeAll();
    await this.assetStore.syncAll(merged.accounts, this.savedGroups, this.defaultGroupDismissed);
    await this.refreshAccounts();
  }

  private scheduleDebouncedCloudSync(): void {
    const st = this.cloudSync.getState();
    if (!st.enabled || !st.supported || st.health === 'needs_passphrase') {
      return;
    }
    if (this.cloudSyncTimer !== -1) {
      clearTimeout(this.cloudSyncTimer);
    }
    this.cloudSyncTimer = setTimeout(() => {
      this.cloudSyncTimer = -1;
      this.syncWithHuaweiCloud(false);
    }, 1500);
  }

  async enableCloudSync(mode: CloudSyncEncMode, passphrase?: string): Promise<CloudSyncHealth> {
    hilog.info(0x0000, 'ZeroKey', 'enableCloudSync mode=%{public}s', mode);
    if (mode === 'passphrase_e2ee' && passphrase) {
      await this.cloudSync.saveLocalPassphrase(passphrase);
    }
    await this.cloudSync.setEnabledAndMode(true, mode);
    this.bumpCloudSyncRevision();
    return this.syncWithHuaweiCloud(true, passphrase);
  }

  async disableCloudSync(clearCloudCopy: boolean): Promise<void> {
    hilog.info(0x0000, 'ZeroKey', 'disableCloudSync clearCloudCopy=%{public}s', String(clearCloudCopy));
    if (this.cloudSyncTimer !== -1) {
      clearTimeout(this.cloudSyncTimer);
      this.cloudSyncTimer = -1;
    }
    await this.cloudSync.setEnabledAndMode(false, this.cloudSync.getState().encMode);
    if (clearCloudCopy) {
      await this.cloudSync.clearCloudCopy();
    }
    this.bumpCloudSyncRevision();
  }

  async switchCloudEncMode(mode: CloudSyncEncMode, passphrase?: string): Promise<CloudSyncHealth> {
    const st = this.cloudSync.getState();
    if (!st.enabled) {
      await this.cloudSync.setEnabledAndMode(false, mode);
      this.bumpCloudSyncRevision();
      return this.cloudSync.getState().health;
    }
    if (mode === 'passphrase_e2ee' && passphrase) {
      await this.cloudSync.saveLocalPassphrase(passphrase);
    } else if (mode === 'cloud_auto') {
      await this.cloudSync.clearLocalPassphrase();
    }
    await this.cloudSync.setEnabledAndMode(true, mode);
    this.cloudSync.setHealth('syncing');
    this.bumpCloudSyncRevision();
    try {
      const localSnap = this.buildLocalSnapshot();
      const health = await this.cloudSync.pushSnapshot(localSnap, mode, passphrase);
      this.bumpCloudSyncRevision();
      return health;
    } catch (err) {
      this.cloudSync.setHealth('error', '切换加密模式同步失败');
      this.bumpCloudSyncRevision();
      return 'error';
    }
  }

  async changeCloudPassphrase(newPassphrase: string): Promise<CloudSyncHealth> {
    return this.switchCloudEncMode('passphrase_e2ee', newPassphrase);
  }

  async unlockRemoteCloudVault(passphrase: string): Promise<CloudSyncHealth> {
    this.cloudSync.setHealth('syncing');
    this.bumpCloudSyncRevision();
    const pull = await this.cloudSync.pullAndDecode(passphrase);
    if (pull.health !== 'synced' || !pull.decoded || !pull.decoded.snapshot) {
      this.bumpCloudSyncRevision();
      return pull.health;
    }
    await this.cloudSync.saveLocalPassphrase(passphrase);
    await this.cloudSync.setEnabledAndMode(true, 'passphrase_e2ee');
    const localSnap = this.buildLocalSnapshot();
    const mergeRes = mergeCloudVaultSnapshots(localSnap, pull.decoded.snapshot, Date.now());
    if (mergeRes.localChanged) {
      await this.applyMergedSnapshotToLocal(mergeRes.merged);
    }
    if (mergeRes.remoteNeedsPush) {
      const pushHealth = await this.cloudSync.pushSnapshot(mergeRes.merged, 'passphrase_e2ee', passphrase);
      this.bumpCloudSyncRevision();
      return pushHealth;
    }
    this.cloudSync.setHealth('synced');
    this.bumpCloudSyncRevision();
    return 'synced';
  }

  async overwriteRemoteWithLocal(mode: CloudSyncEncMode, passphrase?: string): Promise<CloudSyncHealth> {
    if (mode === 'passphrase_e2ee' && passphrase) {
      await this.cloudSync.saveLocalPassphrase(passphrase);
    } else if (mode === 'cloud_auto') {
      await this.cloudSync.clearLocalPassphrase();
    }
    await this.cloudSync.setEnabledAndMode(true, mode);
    this.cloudSync.setHealth('syncing');
    this.bumpCloudSyncRevision();
    const health = await this.cloudSync.pushSnapshot(this.buildLocalSnapshot(), mode, passphrase);
    this.bumpCloudSyncRevision();
    return health;
  }

  async syncWithHuaweiCloud(userInitiated: boolean, overridePassphrase?: string): Promise<CloudSyncHealth> {
    const st = this.cloudSync.getState();
    if (!st.enabled) {
      return st.health;
    }
    if (this.isCloudSyncRunning) {
      return 'syncing';
    }
    this.isCloudSyncRunning = true;
    this.cloudSync.setHealth('syncing');
    this.bumpCloudSyncRevision();
    try {
      const pull = await this.cloudSync.pullAndDecode(overridePassphrase);
      if (!this.cloudSync.getState().enabled) {
        this.bumpCloudSyncRevision();
        return this.cloudSync.getState().health;
      }
      if (pull.health === 'needs_passphrase' || pull.health === 'system_disabled' || pull.health === 'unsupported') {
        this.bumpCloudSyncRevision();
        return pull.health;
      }
      if (pull.health === 'error' && !userInitiated) {
        this.bumpCloudSyncRevision();
        return 'error';
      }

      const localSnap = this.buildLocalSnapshot();
      const targetMode = this.cloudSync.getState().encMode;
      if (pull.decoded && pull.decoded.snapshot) {
        const mergeRes = mergeCloudVaultSnapshots(localSnap, pull.decoded.snapshot, Date.now());
        if (mergeRes.localChanged) {
          await this.applyMergedSnapshotToLocal(mergeRes.merged);
        }
        const remoteModeDiffers = pull.row !== null && pull.row.encMode !== targetMode;
        if (mergeRes.remoteNeedsPush || remoteModeDiffers || userInitiated) {
          const pushHealth = await this.cloudSync.pushSnapshot(mergeRes.merged, targetMode, overridePassphrase);
          this.bumpCloudSyncRevision();
          return pushHealth;
        }
        this.cloudSync.setHealth('synced');
        this.bumpCloudSyncRevision();
        return 'synced';
      }

      const pushHealth = await this.cloudSync.pushSnapshot(localSnap, targetMode, overridePassphrase);
      this.bumpCloudSyncRevision();
      return pushHealth;
    } catch (err) {
      this.cloudSync.setHealth('error', '云同步遇到异常，请稍后重试');
      this.bumpCloudSyncRevision();
      return 'error';
    } finally {
      this.isCloudSyncRunning = false;
    }
  }

  async wipeAllLocalData(): Promise<void> {
    await this.repo.deleteAllAccounts();
    await this.assetStore.wipeAll();
    this.accounts = [];
    this.trashAccounts = [];
    this.savedGroups = [];
    this.defaultGroupDismissed = false;
    this.deletedTombstones = [];
    if (this.cloudSyncTimer !== -1) {
      clearTimeout(this.cloudSyncTimer);
      this.cloudSyncTimer = -1;
    }
    await this.cloudSync.wipeLocalMetaOnly();
    await this.huaweiAccount.clearCache();
    this.clearImportSession();
    this.lastAddedAccountId = '';

    this.settings = {
      biometricLockEnabled: DEFAULT_SETTINGS.biometricLockEnabled,
      lockTimeoutSeconds: DEFAULT_SETTINGS.lockTimeoutSeconds,
      privacyModeEnabled: DEFAULT_SETTINGS.privacyModeEnabled,
      uiStyle: DEFAULT_SETTINGS.uiStyle
    };
    AppStorage.setOrCreate<string>('uiStyle', this.settings.uiStyle);
    this.applyWindowPrivacyMode(this.settings.privacyModeEnabled);

    if (this.context) {
      const pref = await preferences.getPreferences(this.context, SETTINGS_PREF);
      await pref.clear();
      await pref.flush();
      await this.huks.resetKeystore(this.context);
    }

    AppStorage.setOrCreate<boolean>('isVaultLocked', false);
    AppStorage.setOrCreate<string>('vaultLoadState', 'ready');
    AppStorage.setOrCreate<string>('vaultLoadError', '');
    this.bumpSensitiveClearEpoch();
    this.bumpVaultRevision();
    this.bumpCloudSyncRevision();
  }
}
