import { userAuth } from '@kit.UserAuthenticationKit';
import { NativeCryptoProvider } from './NativeCryptoProvider';

export type AuthOutcome = 'success' | 'cancelled' | 'failed' | 'no_credential';

/**
 * System authentication wrapper via @kit.UserAuthenticationKit.
 * Dynamically probes available device authenticators (Face, Fingerprint, PIN)
 * and distinguishes no_credential vs user cancellation vs failure.
 */
export class AuthService {
  private readonly crypto: NativeCryptoProvider;

  constructor(crypto: NativeCryptoProvider) {
    this.crypto = crypto;
  }

  getAvailableAuthTypes(): userAuth.UserAuthType[] {
    const candidates: userAuth.UserAuthType[] = [
      userAuth.UserAuthType.FACE,
      userAuth.UserAuthType.FINGERPRINT,
      userAuth.UserAuthType.PIN
    ];
    const available: userAuth.UserAuthType[] = [];
    for (let i = 0; i < candidates.length; i++) {
      try {
        userAuth.getAvailableStatus(candidates[i], userAuth.AuthTrustLevel.ATL2);
        available.push(candidates[i]);
      } catch {
        // Not enrolled or unavailable on device
      }
    }
    return available;
  }

  canUseDeviceAuth(): boolean {
    return this.getAvailableAuthTypes().length > 0;
  }

  async authenticateDetailed(title: string = '验证身份以继续'): Promise<AuthOutcome> {
    const availableTypes = this.getAvailableAuthTypes();
    if (availableTypes.length === 0) {
      return 'no_credential';
    }

    const challenge = await this.crypto.randomBytes(16);
    const authParam: userAuth.AuthParam = {
      challenge,
      authType: availableTypes,
      authTrustLevel: userAuth.AuthTrustLevel.ATL2
    };
    const widgetParam: userAuth.WidgetParam = {
      title
    };

    return new Promise<AuthOutcome>((resolve) => {
      try {
        const instance = userAuth.getUserAuthInstance(authParam, widgetParam);
        instance.on('result', {
          onResult(result: userAuth.UserAuthResult) {
            if (result.result === userAuth.UserAuthResultCode.SUCCESS) {
              resolve('success');
            } else if (result.result === userAuth.UserAuthResultCode.CANCELED) {
              resolve('cancelled');
            } else {
              resolve('failed');
            }
          }
        });
        instance.start();
      } catch {
        resolve('failed');
      }
    });
  }

  async authenticate(title: string = '验证身份以解锁零钥 2FA'): Promise<boolean> {
    const outcome = await this.authenticateDetailed(title);
    return outcome === 'success';
  }
}
