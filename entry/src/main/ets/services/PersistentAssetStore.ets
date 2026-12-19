import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { bytesToUtf8, utf8ToBytes } from '@zerokey/core';
import type { OtpAccount, OtpAlgorithm, OtpType } from '@zerokey/core';

const LABEL_ACCOUNT_V1 = 'zerokey_acc_v1';
const LABEL_META_V1 = 'zerokey_meta_v1';
const ALIAS_ACCOUNT_PREFIX = 'zk_acc_';
const ALIAS_META = 'zk_meta_v1';
const MAX_SECRET_BYTES = 1000;

interface CompactAccountPayload {
  id: string;
  t: OtpType;
  i: string;
  a: string;
  s: string;
  al: OtpAlgorithm;
  d: number;
  p: number;
  c: number;
  g: string;
  n: string;
  ik: string;
  pin: number;
  so: number;
  ca: number;
  ua: number;
  da: number | null;
}

interface CompactMetaPayload {
  groups: string[];
  defaultDismissed: boolean;
}

export interface PersistentVaultSnapshot {
  accounts: OtpAccount[];
  groups: string[];
  defaultGroupDismissed: boolean;
  hasMeta: boolean;
}

/**
 * Hardware-backed local persistence via HarmonyOS @kit.AssetStoreKit (IS_PERSISTENT = true).
 * Retains encrypted 2FA credentials across accidental app uninstall/reinstall on the same device
 * (same bundle + signing cert), and wipes completely when user triggers "Clear Local Data".
 */
export class PersistentAssetStore {
  private serializeAccount(acc: OtpAccount): Uint8Array {
    const payload: CompactAccountPayload = {
      id: acc.id,
      t: acc.type,
      i: acc.issuer,
      a: acc.accountName,
      s: acc.secret,
      al: acc.algorithm,
      d: acc.digits,
      p: acc.period,
      c: acc.counter,
      g: acc.groupName,
      n: acc.note,
      ik: acc.iconKey,
      pin: acc.isPinned ? 1 : 0,
      so: acc.sortOrder,
      ca: acc.createdAt,
      ua: acc.updatedAt,
      da: acc.deletedAt
    };

    let bytes = utf8ToBytes(JSON.stringify(payload));
    if (bytes.length <= MAX_SECRET_BYTES) {
      return bytes;
    }

    // Trim optional note first if serialized record approaches AssetStoreKit's 1024-byte cap
    payload.n = '';
    bytes = utf8ToBytes(JSON.stringify(payload));
    if (bytes.length <= MAX_SECRET_BYTES) {
      return bytes;
    }

    // Extreme fallback: trim very long issuer/account labels while preserving secret intact
    payload.i = payload.i.slice(0, 80);
    payload.a = payload.a.slice(0, 80);
    payload.g = payload.g.slice(0, 40);
    bytes = utf8ToBytes(JSON.stringify(payload));
    return bytes;
  }

  private deserializeAccount(raw: Uint8Array): OtpAccount | null {
    try {
      const obj = JSON.parse(bytesToUtf8(raw)) as CompactAccountPayload;
      if (!obj || typeof obj.id !== 'string' || typeof obj.s !== 'string' || obj.s.length === 0) {
        return null;
      }
      const now = Date.now();
      return {
        id: obj.id,
        type: (obj.t === 'HOTP' || obj.t === 'STEAM') ? obj.t : 'TOTP',
        issuer: typeof obj.i === 'string' ? obj.i : '',
        accountName: typeof obj.a === 'string' ? obj.a : '',
        secret: obj.s,
        algorithm: (obj.al === 'SHA256' || obj.al === 'SHA512') ? obj.al : 'SHA1',
        digits: typeof obj.d === 'number' && obj.d > 0 ? obj.d : 6,
        period: typeof obj.p === 'number' && obj.p > 0 ? obj.p : 30,
        counter: typeof obj.c === 'number' && obj.c >= 0 ? obj.c : 0,
        groupName: typeof obj.g === 'string' ? obj.g : '',
        note: typeof obj.n === 'string' ? obj.n : '',
        iconKey: typeof obj.ik === 'string' && obj.ik ? obj.ik : 'default',
        isPinned: obj.pin === 1,
        sortOrder: typeof obj.so === 'number' ? obj.so : 0,
        createdAt: typeof obj.ca === 'number' && obj.ca > 0 ? obj.ca : now,
        updatedAt: typeof obj.ua === 'number' && obj.ua > 0 ? obj.ua : now,
        deletedAt: typeof obj.da === 'number' ? obj.da : null
      };
    } catch {
      return null;
    }
  }

  private async putPersistentAsset(alias: string, label: string, secretBytes: Uint8Array): Promise<void> {
    if (secretBytes.length === 0 || secretBytes.length > 1024) {
      hilog.warn(0x0000, 'ZeroKey', 'Skip AssetStore write: invalid payload size %{public}d', secretBytes.length);
      return;
    }
    const attr: asset.AssetMap = new Map();
    attr.set(asset.Tag.ALIAS, utf8ToBytes(alias));
    attr.set(asset.Tag.SECRET, secretBytes);
    attr.set(asset.Tag.DATA_LABEL_NORMAL_1, utf8ToBytes(label));
    attr.set(asset.Tag.IS_PERSISTENT, true);
    attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    attr.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
    attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    await asset.add(attr);
  }

  async upsertAccount(account: OtpAccount): Promise<void> {
    try {
      const alias = `${ALIAS_ACCOUNT_PREFIX}${account.id}`;
      const bytes = this.serializeAccount(account);
      await this.putPersistentAsset(alias, LABEL_ACCOUNT_V1, bytes);
    } catch (err) {
      const biz = err as BusinessError;
      hilog.warn(
        0x0000,
        'ZeroKey',
        'AssetStore upsertAccount failed: code=%{public}d msg=%{public}s',
        biz && biz.code !== undefined ? biz.code : -1,
        biz && biz.message ? biz.message : 'unknown'
      );
    }
  }

  async removeAccount(accountId: string): Promise<void> {
    try {
      const query: asset.AssetMap = new Map();
      query.set(asset.Tag.ALIAS, utf8ToBytes(`${ALIAS_ACCOUNT_PREFIX}${accountId}`));
      await asset.remove(query);
    } catch (err) {
      const biz = err as BusinessError;
      if (biz && biz.code === asset.ErrorCode.NOT_FOUND) {
        return;
      }
      hilog.warn(
        0x0000,
        'ZeroKey',
        'AssetStore removeAccount failed: code=%{public}d',
        biz && biz.code !== undefined ? biz.code : -1
      );
    }
  }

  async saveMeta(groups: string[], defaultGroupDismissed: boolean): Promise<void> {
    try {
      const safeGroups: string[] = [];
      for (let i = 0; i < groups.length; i++) {
        const g = groups[i].trim();
        if (g) {
          safeGroups.push(g);
        }
      }
      const payload: CompactMetaPayload = {
        groups: safeGroups,
        defaultDismissed: defaultGroupDismissed
      };
      let bytes = utf8ToBytes(JSON.stringify(payload));
      while (bytes.length > MAX_SECRET_BYTES && payload.groups.length > 0) {
        payload.groups.pop();
        bytes = utf8ToBytes(JSON.stringify(payload));
      }
      await this.putPersistentAsset(ALIAS_META, LABEL_META_V1, bytes);
    } catch (err) {
      const biz = err as BusinessError;
      hilog.warn(
        0x0000,
        'ZeroKey',
        'AssetStore saveMeta failed: code=%{public}d',
        biz && biz.code !== undefined ? biz.code : -1
      );
    }
  }

  async syncAll(accounts: OtpAccount[], groups: string[], defaultGroupDismissed: boolean): Promise<void> {
    for (let i = 0; i < accounts.length; i++) {
      await this.upsertAccount(accounts[i]);
    }
    await this.saveMeta(groups, defaultGroupDismissed);
  }

  private async queryAliasesByLabel(label: string): Promise<Uint8Array[]> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.DATA_LABEL_NORMAL_1, utf8ToBytes(label));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ATTRIBUTES);
    try {
      const list = await asset.query(query);
      const aliases: Uint8Array[] = [];
      for (let i = 0; i < list.length; i++) {
        const aliasVal = list[i].get(asset.Tag.ALIAS);
        if (aliasVal instanceof Uint8Array && aliasVal.length > 0) {
          aliases.push(aliasVal);
        }
      }
      return aliases;
    } catch (err) {
      const biz = err as BusinessError;
      if (biz && biz.code === asset.ErrorCode.NOT_FOUND) {
        return [];
      }
      hilog.warn(
        0x0000,
        'ZeroKey',
        'AssetStore queryAliases failed: code=%{public}d',
        biz && biz.code !== undefined ? biz.code : -1
      );
      return [];
    }
  }

  private async querySecretByAlias(aliasBytes: Uint8Array): Promise<Uint8Array | null> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, aliasBytes);
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const res = await asset.query(query);
      if (res.length > 0) {
        const secret = res[0].get(asset.Tag.SECRET);
        if (secret instanceof Uint8Array && secret.length > 0) {
          return secret;
        }
      }
      return null;
    } catch (err) {
      const biz = err as BusinessError;
      if (biz && biz.code !== asset.ErrorCode.NOT_FOUND) {
        hilog.warn(
          0x0000,
          'ZeroKey',
          'AssetStore querySecret failed: code=%{public}d',
          biz && biz.code !== undefined ? biz.code : -1
        );
      }
      return null;
    }
  }

  async loadAll(): Promise<PersistentVaultSnapshot> {
    const accounts: OtpAccount[] = [];
    const aliases = await this.queryAliasesByLabel(LABEL_ACCOUNT_V1);
    for (let i = 0; i < aliases.length; i++) {
      const raw = await this.querySecretByAlias(aliases[i]);
      if (raw) {
        const acc = this.deserializeAccount(raw);
        if (acc) {
          accounts.push(acc);
        }
      }
    }

    let groups: string[] = [];
    let defaultGroupDismissed = false;
    let hasMeta = false;
    const metaRaw = await this.querySecretByAlias(utf8ToBytes(ALIAS_META));
    if (metaRaw) {
      try {
        const parsed = JSON.parse(bytesToUtf8(metaRaw)) as CompactMetaPayload;
        if (parsed) {
          hasMeta = true;
          groups = Array.isArray(parsed.groups) ? parsed.groups : [];
          defaultGroupDismissed = parsed.defaultDismissed === true;
        }
      } catch {
        hasMeta = false;
      }
    }

    return {
      accounts,
      groups,
      defaultGroupDismissed,
      hasMeta
    };
  }

  async wipeAll(): Promise<void> {
    const labels: string[] = [LABEL_ACCOUNT_V1, LABEL_META_V1];
    for (let i = 0; i < labels.length; i++) {
      try {
        const query: asset.AssetMap = new Map();
        query.set(asset.Tag.DATA_LABEL_NORMAL_1, utf8ToBytes(labels[i]));
        await asset.remove(query);
      } catch (err) {
        const biz = err as BusinessError;
        if (biz && biz.code === asset.ErrorCode.NOT_FOUND) {
          continue;
        }
        hilog.warn(
          0x0000,
          'ZeroKey',
          'AssetStore wipeAll failed for %{public}s: code=%{public}d',
          labels[i],
          biz && biz.code !== undefined ? biz.code : -1
        );
      }
    }
  }
}
