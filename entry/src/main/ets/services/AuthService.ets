import { userAuth } from '@kit.UserAuthenticationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { NativeCryptoProvider } from './NativeCryptoProvider';

export type AuthOutcome = 'success' | 'cancelled' | 'failed' | 'no_credential';

interface AuthProbeResult {
  types: userAuth.UserAuthType[];
  trustLevel: userAuth.AuthTrustLevel;
}

/**
 * System authentication wrapper via @kit.UserAuthenticationKit.
 * Dynamically probes available device authenticators (Face, Fingerprint, PIN),
 * deduplicates concurrent calls, and distinguishes no_credential vs cancellation vs failure.
 */
export class AuthService {
  private readonly crypto: NativeCryptoProvider;
  private inflightAuth: Promise<AuthOutcome> | null = null;

  constructor(crypto: NativeCryptoProvider) {
    this.crypto = crypto;
  }

  private probeAuthenticators(): AuthProbeResult {
    const candidates: userAuth.UserAuthType[] = [
      userAuth.UserAuthType.FACE,
      userAuth.UserAuthType.FINGERPRINT,
      userAuth.UserAuthType.PIN
    ];
    const levels: userAuth.AuthTrustLevel[] = [
      userAuth.AuthTrustLevel.ATL2,
      userAuth.AuthTrustLevel.ATL1
    ];

    for (let li = 0; li < levels.length; li++) {
      const level = levels[li];
      const available: userAuth.UserAuthType[] = [];
      for (let i = 0; i < candidates.length; i++) {
        try {
          userAuth.getAvailableStatus(candidates[i], level);
          available.push(candidates[i]);
        } catch {
          // Not enrolled or unavailable at this trust level
        }
      }
      if (available.length > 0) {
        return { types: available, trustLevel: level };
      }
    }
    return { types: [], trustLevel: userAuth.AuthTrustLevel.ATL1 };
  }

  getAvailableAuthTypes(): userAuth.UserAuthType[] {
    return this.probeAuthenticators().types;
  }

  canUseDeviceAuth(): boolean {
    return this.probeAuthenticators().types.length > 0;
  }

  async authenticateDetailed(title: string = '验证身份以继续'): Promise<AuthOutcome> {
    if (this.inflightAuth !== null) {
      return this.inflightAuth;
    }
    const run = this.runAuthenticate(title).finally(() => {
      this.inflightAuth = null;
    });
    this.inflightAuth = run;
    return run;
  }

  private async runAuthenticate(title: string): Promise<AuthOutcome> {
    const probe = this.probeAuthenticators();
    if (probe.types.length === 0) {
      return 'no_credential';
    }

    const challenge = await this.crypto.randomBytes(16);
    const authParam: userAuth.AuthParam = {
      challenge,
      authType: probe.types,
      authTrustLevel: probe.trustLevel
    };
    const widgetParam: userAuth.WidgetParam = {
      title
    };

    return new Promise<AuthOutcome>((resolve) => {
      let settled = false;
      const finish = (outcome: AuthOutcome): void => {
        if (!settled) {
          settled = true;
          resolve(outcome);
        }
      };

      try {
        const instance = userAuth.getUserAuthInstance(authParam, widgetParam);
        instance.on('result', {
          onResult(result: userAuth.UserAuthResult) {
            try {
              instance.off('result');
            } catch {}
            hilog.info(0x0000, 'ZeroKey', 'userAuth result code: %{public}d', result.result);
            if (result.result === userAuth.UserAuthResultCode.SUCCESS) {
              finish('success');
            } else if (
              result.result === userAuth.UserAuthResultCode.CANCELED ||
              result.result === userAuth.UserAuthResultCode.CANCELED_FROM_WIDGET
            ) {
              finish('cancelled');
            } else if (result.result === userAuth.UserAuthResultCode.NOT_ENROLLED) {
              finish('no_credential');
            } else {
              finish('failed');
            }
          }
        });
        instance.start();
      } catch (err) {
        const biz = err as BusinessError;
        hilog.error(
          0x0000,
          'ZeroKey',
          'userAuth start failed: code=%{public}d msg=%{public}s',
          biz && biz.code !== undefined ? biz.code : -1,
          biz && biz.message ? biz.message : 'unknown'
        );
        finish('failed');
      }
    });
  }

  async authenticate(title: string = '验证身份以解锁玄匣2FA'): Promise<boolean> {
    const outcome = await this.authenticateDetailed(title);
    return outcome === 'success';
  }
}
