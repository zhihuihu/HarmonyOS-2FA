import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import type { OtpAccount, OtpEntryInput } from '@zerokey/core';
import type { AuthOutcome } from './AuthService';
import { AuthService } from './AuthService';
import { HuksKeyService } from './HuksKeyService';
import { NativeCryptoProvider } from './NativeCryptoProvider';
import { PersistentAssetStore } from './PersistentAssetStore';
import { ScanService } from './ScanService';
import { TransferService } from './TransferService';
import { VaultRepository } from './VaultRepository';

const SETTINGS_PREF = 'zerokey_user_settings';
const KEY_CUSTOM_GROUPS = 'custom_groups_v1';
const KEY_DEFAULT_GROUP_DISMISSED = 'default_group_dismissed_v1';
export const DEFAULT_GROUP_NAME = '默认分组';

export type VaultLoadState = 'loading' | 'ready' | 'error';

export interface AppSettings {
  biometricLockEnabled: boolean;
  sensitiveAuthEnabled: boolean;
  lockTimeoutSeconds: number;
  privacyModeEnabled: boolean;
  hideCodesByDefault: boolean;
  clipboardAutoClearSeconds: number;
}

export interface InMemoryImportSession {
  mode: 'source' | 'single_confirm' | 'batch_preview';
  rawPayload: string;
  singleEntry: OtpEntryInput | null;
}

const DEFAULT_SETTINGS: AppSettings = {
  biometricLockEnabled: false,
  sensitiveAuthEnabled: true,
  lockTimeoutSeconds: 60,
  privacyModeEnabled: true,
  hideCodesByDefault: false,
  clipboardAutoClearSeconds: 30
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

  private context: common.Context | null = null;
  private mainWindow: window.Window | null = null;
  private settings: AppSettings = {
    biometricLockEnabled: DEFAULT_SETTINGS.biometricLockEnabled,
    sensitiveAuthEnabled: DEFAULT_SETTINGS.sensitiveAuthEnabled,
    lockTimeoutSeconds: DEFAULT_SETTINGS.lockTimeoutSeconds,
    privacyModeEnabled: DEFAULT_SETTINGS.privacyModeEnabled,
    hideCodesByDefault: DEFAULT_SETTINGS.hideCodesByDefault,
    clipboardAutoClearSeconds: DEFAULT_SETTINGS.clipboardAutoClearSeconds
  };
  private accounts: OtpAccount[] = [];
  private trashAccounts: OtpAccount[] = [];
  private savedGroups: string[] = [];
  private defaultGroupDismissed: boolean = false;
  private initialized: boolean = false;
  private backgroundAtMs: number = 0;
  private externalSystemFlowActive: boolean = false;
  private externalSystemFlowEndTimer: number = -1;
  private importSession: InMemoryImportSession | null = null;
  private lastAddedAccountId: string = '';
  private lockCycleEpoch: number = 0;
  private lastAutoPromptedLockEpoch: number = -1;
  private revisionSeq: number = 0;
  private lastRenamedFrom: string = '';
  private lastRenamedTo: string = '';

  private bumpVaultRevision(): void {
    this.revisionSeq++;
    AppStorage.setOrCreate<number>('vaultRevision', this.revisionSeq);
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
    AppStorage.setOrCreate<number>('hideSessionEpoch', 0);
    AppStorage.setOrCreate<number>('sensitiveClearEpoch', 0);

    try {
      await this.loadSettings();
      await this.repo.init(context);
      await this.refreshAccounts();
      await this.reconcilePersistentAssets();
      this.initialized = true;
      if (this.settings.biometricLockEnabled) {
        this.lockCycleEpoch++;
      }
      AppStorage.setOrCreate<boolean>('isVaultLocked', this.settings.biometricLockEnabled);
      AppStorage.setOrCreate<string>('vaultLoadState', 'ready');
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

  async authenticateSensitiveAction(title: string, force: boolean = false): Promise<AuthOutcome> {
    if (AppStorage.get<boolean>('isVaultLocked')) {
      return 'cancelled';
    }
    if (!force && !this.settings.sensitiveAuthEnabled) {
      return 'success';
    }
    this.beginExternalSystemFlow();
    try {
      return await this.auth.authenticateDetailed(title);
    } catch {
      return 'failed';
    } finally {
      this.endExternalSystemFlow();
    }
  }

  private bumpHideEpoch(): void {
    const cur = AppStorage.get<number>('hideSessionEpoch') || 0;
    AppStorage.setOrCreate<number>('hideSessionEpoch', cur + 1);
  }

  private bumpSensitiveClearEpoch(): void {
    const cur = AppStorage.get<number>('sensitiveClearEpoch') || 0;
    AppStorage.setOrCreate<number>('sensitiveClearEpoch', cur + 1);
  }

  onEnterBackground(): void {
    this.backgroundAtMs = Date.now();
    AppStorage.setOrCreate<boolean>('isBackgroundBlur', true);
    this.bumpHideEpoch();
    if (!this.externalSystemFlowActive) {
      this.bumpSensitiveClearEpoch();
    }
  }

  onEnterForeground(): void {
    AppStorage.setOrCreate<boolean>('isBackgroundBlur', false);
    if (this.externalSystemFlowActive || !this.settings.biometricLockEnabled) {
      return;
    }
    const elapsedSec = (Date.now() - this.backgroundAtMs) / 1000;
    if (this.backgroundAtMs > 0 && elapsedSec >= this.settings.lockTimeoutSeconds) {
      this.huks.clearMemoryCache();
      this.clearImportSession();
      this.bumpHideEpoch();
      this.bumpSensitiveClearEpoch();
      this.lockCycleEpoch++;
      AppStorage.setOrCreate<boolean>('isVaultLocked', true);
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
      sensitiveAuthEnabled: this.settings.sensitiveAuthEnabled,
      lockTimeoutSeconds: this.settings.lockTimeoutSeconds,
      privacyModeEnabled: this.settings.privacyModeEnabled,
      hideCodesByDefault: this.settings.hideCodesByDefault,
      clipboardAutoClearSeconds: this.settings.clipboardAutoClearSeconds
    };
  }

  async updateSettings(next: AppSettings): Promise<void> {
    if (this.context) {
      const pref = await preferences.getPreferences(this.context, SETTINGS_PREF);
      await pref.put('biometricLockEnabled', next.biometricLockEnabled);
      await pref.put('sensitiveAuthEnabled', next.sensitiveAuthEnabled);
      await pref.put('lockTimeoutSeconds', next.lockTimeoutSeconds);
      await pref.put('privacyModeEnabled', next.privacyModeEnabled);
      await pref.put('hideCodesByDefault', next.hideCodesByDefault);
      await pref.put('clipboardAutoClearSeconds', next.clipboardAutoClearSeconds);
      await pref.flush();
    }
    const hideChanged = this.settings.hideCodesByDefault !== next.hideCodesByDefault;
    this.settings = next;
    this.applyWindowPrivacyMode(next.privacyModeEnabled);
    if (hideChanged) {
      this.bumpHideEpoch();
    }
    this.bumpVaultRevision();
  }

  private async loadSettings(): Promise<void> {
    if (!this.context) {
      return;
    }
    const pref = await preferences.getPreferences(this.context, SETTINGS_PREF);
    this.settings = {
      biometricLockEnabled: (await pref.get('biometricLockEnabled', DEFAULT_SETTINGS.biometricLockEnabled)) as boolean,
      sensitiveAuthEnabled: (await pref.get('sensitiveAuthEnabled', DEFAULT_SETTINGS.sensitiveAuthEnabled)) !== false,
      lockTimeoutSeconds: (await pref.get('lockTimeoutSeconds', DEFAULT_SETTINGS.lockTimeoutSeconds)) as number,
      privacyModeEnabled: (await pref.get('privacyModeEnabled', DEFAULT_SETTINGS.privacyModeEnabled)) as boolean,
      hideCodesByDefault: (await pref.get('hideCodesByDefault', DEFAULT_SETTINGS.hideCodesByDefault)) as boolean,
      clipboardAutoClearSeconds: (await pref.get('clipboardAutoClearSeconds', DEFAULT_SETTINGS.clipboardAutoClearSeconds)) as number
    };
    this.applyWindowPrivacyMode(this.settings.privacyModeEnabled);
    const rawGroups = (await pref.get(KEY_CUSTOM_GROUPS, '[]')) as string;
    try {
      const parsed = JSON.parse(rawGroups) as string[];
      this.savedGroups = Array.isArray(parsed) ? parsed : [];
    } catch {
      this.savedGroups = [];
    }
    this.defaultGroupDismissed = (await pref.get(KEY_DEFAULT_GROUP_DISMISSED, false)) as boolean;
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
  }

  async addAccount(entry: OtpEntryInput): Promise<OtpAccount> {
    const inserted = await this.repo.insertAccount(entry);
    await this.assetStore.upsertAccount(inserted);
    await this.refreshAccounts();
    return inserted;
  }

  async saveAccount(account: OtpAccount, rewriteSecret: boolean = true): Promise<void> {
    await this.repo.updateAccount(account, rewriteSecret);
    await this.assetStore.upsertAccount(account);
    await this.refreshAccounts();
  }

  async togglePin(account: OtpAccount): Promise<void> {
    account.isPinned = !account.isPinned;
    await this.repo.updateAccount(account, false);
    await this.assetStore.upsertAccount(account);
    await this.refreshAccounts();
  }

  async stepHotp(account: OtpAccount): Promise<void> {
    const nextCounter = account.counter + 1;
    await this.repo.incrementHotpCounter(account.id, nextCounter);
    account.counter = nextCounter;
    await this.assetStore.upsertAccount(account);
    await this.refreshAccounts();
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
  }

  async deleteForever(id: string): Promise<void> {
    await this.repo.permanentDelete(id);
    await this.assetStore.removeAccount(id);
    await this.refreshAccounts();
  }

  async wipeAllLocalData(): Promise<void> {
    await this.repo.deleteAllAccounts();
    await this.assetStore.wipeAll();
    this.accounts = [];
    this.trashAccounts = [];
    this.savedGroups = [];
    this.defaultGroupDismissed = false;
    this.clearImportSession();
    this.lastAddedAccountId = '';

    this.settings = {
      biometricLockEnabled: DEFAULT_SETTINGS.biometricLockEnabled,
      sensitiveAuthEnabled: DEFAULT_SETTINGS.sensitiveAuthEnabled,
      lockTimeoutSeconds: DEFAULT_SETTINGS.lockTimeoutSeconds,
      privacyModeEnabled: DEFAULT_SETTINGS.privacyModeEnabled,
      hideCodesByDefault: DEFAULT_SETTINGS.hideCodesByDefault,
      clipboardAutoClearSeconds: DEFAULT_SETTINGS.clipboardAutoClearSeconds
    };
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
    this.bumpHideEpoch();
    this.bumpSensitiveClearEpoch();
    this.bumpVaultRevision();
  }
}
