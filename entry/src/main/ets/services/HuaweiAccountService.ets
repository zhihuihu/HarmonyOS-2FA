import { authentication } from '@kit.AccountKit';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { util } from '@kit.ArkTS';

const ACCOUNT_PREF = 'zhihu_huawei_account_cache';
const KEY_LOGGED_IN = 'logged_in';
const KEY_NICKNAME = 'nickname';
const KEY_AVATAR_URI = 'avatar_uri';
const KEY_UNION_ID = 'union_id';

export interface HuaweiAccountProfile {
  loggedIn: boolean;
  nickName: string;
  avatarUri: string;
  unionId: string;
}

export interface HuaweiSignInResult {
  profile: HuaweiAccountProfile;
  cancelled: boolean;
  errorMessage: string;
}

function emptyProfile(): HuaweiAccountProfile {
  return {
    loggedIn: false,
    nickName: '',
    avatarUri: '',
    unionId: ''
  };
}

/**
 * Pure on-device Huawei Account Kit wrapper (no third-party backend server).
 * Fetches the user's Huawei ID display name & avatar URI via 'profile' scope
 * for clear visual identity in Huawei Cloud Sync.
 */
export class HuaweiAccountService {
  private cached: HuaweiAccountProfile = emptyProfile();
  private appContext: common.Context | null = null;

  getProfile(): HuaweiAccountProfile {
    return {
      loggedIn: this.cached.loggedIn,
      nickName: this.cached.nickName,
      avatarUri: this.cached.avatarUri,
      unionId: this.cached.unionId
    };
  }

  async init(context: common.Context): Promise<HuaweiAccountProfile> {
    this.appContext = context;
    await this.loadFromCache();
    return this.getProfile();
  }

  private async loadFromCache(): Promise<void> {
    if (!this.appContext) {
      return;
    }
    try {
      const pref = await preferences.getPreferences(this.appContext, ACCOUNT_PREF);
      const loggedIn = (await pref.get(KEY_LOGGED_IN, false)) as boolean;
      const nickName = (await pref.get(KEY_NICKNAME, '')) as string;
      const avatarUri = (await pref.get(KEY_AVATAR_URI, '')) as string;
      const unionId = (await pref.get(KEY_UNION_ID, '')) as string;
      this.cached = {
        loggedIn,
        nickName,
        avatarUri,
        unionId
      };
    } catch {
      this.cached = emptyProfile();
    }
  }

  private async saveToCache(profile: HuaweiAccountProfile): Promise<void> {
    this.cached = profile;
    if (!this.appContext) {
      return;
    }
    try {
      const pref = await preferences.getPreferences(this.appContext, ACCOUNT_PREF);
      await pref.put(KEY_LOGGED_IN, profile.loggedIn);
      await pref.put(KEY_NICKNAME, profile.nickName);
      await pref.put(KEY_AVATAR_URI, profile.avatarUri);
      await pref.put(KEY_UNION_ID, profile.unionId);
      await pref.flush();
    } catch {
      // Best-effort cache write
    }
  }

  async clearCache(): Promise<void> {
    this.cached = emptyProfile();
    if (!this.appContext) {
      return;
    }
    try {
      const pref = await preferences.getPreferences(this.appContext, ACCOUNT_PREF);
      await pref.clear();
      await pref.flush();
    } catch {
      // Ignore cleanup error
    }
  }

  /**
   * Silent profile refresh without showing any authorization dialog.
   */
  async trySilentRefresh(context?: common.Context): Promise<HuaweiAccountProfile> {
    const ctx = context || this.appContext;
    if (!ctx) {
      return this.getProfile();
    }
    try {
      const authRequest = new authentication.HuaweiIDProvider().createAuthorizationWithHuaweiIDRequest();
      authRequest.scopes = ['profile'];
      authRequest.forceAuthorization = false;
      authRequest.state = util.generateRandomUUID();
      const controller = new authentication.AuthenticationController(ctx);
      const rawRes = await controller.executeRequest(authRequest);
      const response = rawRes as authentication.AuthorizationWithHuaweiIDResponse;
      if (response && response.data) {
        const cred = response.data;
        const nick = cred.nickName ? cred.nickName.trim() : this.cached.nickName;
        const avatar = cred.avatarUri ? cred.avatarUri.trim() : this.cached.avatarUri;
        const uid = cred.unionID || this.cached.unionId;
        await this.saveToCache({
          loggedIn: true,
          nickName: nick || '华为账号',
          avatarUri: avatar,
          unionId: uid
        });
      }
    } catch (err) {
      const biz = err as BusinessError;
      // 1001502001 = user not signed in to Huawei ID on device
      if (biz && biz.code === 1001502001) {
        await this.saveToCache(emptyProfile());
      } else {
        hilog.info(0x0000, 'ZeroKey', 'Silent HuaweiID refresh skipped: %{public}s',
          biz && biz.code !== undefined ? `${biz.code}` : 'unknown');
      }
    }
    return this.getProfile();
  }

  /**
   * Interactive Huawei ID sign-in / profile authorization when user taps the Huawei Account card.
   */
  async signIn(context?: common.Context): Promise<HuaweiSignInResult> {
    const ctx = context || this.appContext;
    if (!ctx) {
      return {
        profile: this.getProfile(),
        cancelled: false,
        errorMessage: '应用上下文未就绪'
      };
    }
    try {
      const authRequest = new authentication.HuaweiIDProvider().createAuthorizationWithHuaweiIDRequest();
      authRequest.scopes = ['profile'];
      authRequest.forceAuthorization = true;
      authRequest.state = util.generateRandomUUID();

      const controller = new authentication.AuthenticationController(ctx);
      const rawRes = await controller.executeRequest(authRequest);
      const response = rawRes as authentication.AuthorizationWithHuaweiIDResponse;
      if (response && response.state && response.state !== authRequest.state) {
        return {
          profile: this.getProfile(),
          cancelled: false,
          errorMessage: '授权校验失败，请重试'
        };
      }

      const cred = response ? response.data : undefined;
      if (cred) {
        const profile: HuaweiAccountProfile = {
          loggedIn: true,
          nickName: cred.nickName && cred.nickName.trim().length > 0 ? cred.nickName.trim() : '华为账号',
          avatarUri: cred.avatarUri ? cred.avatarUri.trim() : '',
          unionId: cred.unionID || ''
        };
        await this.saveToCache(profile);
        return {
          profile,
          cancelled: false,
          errorMessage: ''
        };
      }
      return {
        profile: this.getProfile(),
        cancelled: false,
        errorMessage: '未获取到华为账号信息'
      };
    } catch (err) {
      const biz = err as BusinessError;
      const code = biz && biz.code !== undefined ? biz.code : -1;
      // 1001502012 = user cancelled authorization
      if (code === 1001502012) {
        return {
          profile: this.getProfile(),
          cancelled: true,
          errorMessage: ''
        };
      }
      if (code === 1001502001) {
        await this.saveToCache(emptyProfile());
        return {
          profile: this.getProfile(),
          cancelled: false,
          errorMessage: '请先在系统设置中登录华为账号'
        };
      }
      hilog.warn(0x0000, 'ZeroKey', 'HuaweiID signIn failed: code=%{public}d msg=%{public}s',
        code, biz && biz.message ? biz.message : 'unknown');
      return {
        profile: this.getProfile(),
        cancelled: false,
        errorMessage: `华为账号授权失败${code > 0 ? ` (${code})` : ''}`
      };
    }
  }
}
