import { huks } from '@kit.UniversalKeystoreKit';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { base64Decode, base64Encode, utf8ToBytes } from '@zerokey/core';
import { NativeCryptoProvider } from './NativeCryptoProvider';

const KEK_ALIAS = 'zerokey_hardware_kek_v1';
const PREF_NAME = 'zerokey_keystore_meta';
const KEY_WRAPPED_DEK = 'wrapped_dek_v1';
const KEY_WRAPPED_NONCE = 'wrapped_dek_nonce_v1';
const AAD_DEK = utf8ToBytes('zerokey-dek-wrap-v1');

/**
 * Hardware-backed envelope encryption service powered by HarmonyOS HUKS (TEE).
 * - KEK lives exclusively inside HUKS hardware keystore and is never exported.
 * - DEK (32-byte AES-256 key) is generated randomly, wrapped by HUKS KEK, and cached in memory while unlocked.
 */
export class HuksKeyService {
  private readonly crypto: NativeCryptoProvider;
  private cachedDek: Uint8Array | null = null;

  constructor(crypto: NativeCryptoProvider) {
    this.crypto = crypto;
  }

  private async ensureHardwareKek(): Promise<void> {
    const emptyOpts: huks.HuksOptions = { properties: [] };
    try {
      const exists = await huks.isKeyItemExist(KEK_ALIAS, emptyOpts);
      if (exists) {
        return;
      }
    } catch {
      // Proceed to generate key
    }

    const genProperties: huks.HuksParam[] = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      {
        tag: huks.HuksTag.HUKS_TAG_PURPOSE,
        value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT
      },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE }
    ];

    await huks.generateKeyItem(KEK_ALIAS, { properties: genProperties });
  }

  private async huksAesGcmCrypt(
    purpose: huks.HuksKeyPurpose,
    nonce: Uint8Array,
    input: Uint8Array,
    aeTag?: Uint8Array
  ): Promise<Uint8Array> {
    const properties: huks.HuksParam[] = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: purpose },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
      { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
      { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: AAD_DEK }
    ];
    if (aeTag && aeTag.length > 0) {
      properties.push({ tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: aeTag });
    }

    const initSession = await huks.initSession(KEK_ALIAS, { properties });
    const handle = initSession.handle;
    try {
      const finishRes = await huks.finishSession(handle, {
        properties,
        inData: input
      });
      return finishRes.outData ? new Uint8Array(finishRes.outData) : new Uint8Array(0);
    } catch (err) {
      try {
        await huks.abortSession(handle, { properties: [] });
      } catch {
        // Ignore abort cleanup error
      }
      throw err as Error;
    }
  }

  async getOrCreateDataKey(context: common.Context): Promise<Uint8Array> {
    if (this.cachedDek !== null) {
      return this.cachedDek;
    }

    await this.ensureHardwareKek();
    const pref = await preferences.getPreferences(context, PREF_NAME);
    const wrappedB64 = (await pref.get(KEY_WRAPPED_DEK, '')) as string;
    const nonceB64 = (await pref.get(KEY_WRAPPED_NONCE, '')) as string;

    if (wrappedB64 && nonceB64) {
      const wrapped = base64Decode(wrappedB64);
      const nonce = base64Decode(nonceB64);
      if (wrapped.length <= 16) {
        throw new Error('本地主密钥封装数据损坏');
      }
      // HarmonyOS HUKS GCM encrypt outputs ciphertext || 16-byte AE tag;
      // HUKS GCM decrypt requires ciphertext in inData and the trailing 16-byte tag in HUKS_TAG_AE_TAG.
      const ciphertext = wrapped.slice(0, wrapped.length - 16);
      const aeTag = wrapped.slice(wrapped.length - 16);
      const dek = await this.huksAesGcmCrypt(
        huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT,
        nonce,
        ciphertext,
        aeTag
      );
      this.cachedDek = dek;
      return dek;
    }

    const newDek = await this.crypto.randomBytes(32);
    const nonce = await this.crypto.randomBytes(12);
    const wrapped = await this.huksAesGcmCrypt(huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT, nonce, newDek);

    await pref.put(KEY_WRAPPED_DEK, base64Encode(wrapped));
    await pref.put(KEY_WRAPPED_NONCE, base64Encode(nonce));
    await pref.flush();

    this.cachedDek = newDek;
    return newDek;
  }

  async resetKeystore(context: common.Context): Promise<void> {
    this.clearMemoryCache();
    const pref = await preferences.getPreferences(context, PREF_NAME);
    await pref.delete(KEY_WRAPPED_DEK);
    await pref.delete(KEY_WRAPPED_NONCE);
    await pref.flush();
    try {
      const exists = await huks.isKeyItemExist(KEK_ALIAS, { properties: [] });
      if (exists) {
        await huks.deleteKeyItem(KEK_ALIAS, { properties: [] });
      }
    } catch {
      // Ignore if KEK does not exist or cannot be removed
    }
  }

  clearMemoryCache(): void {
    if (this.cachedDek !== null) {
      this.cachedDek.fill(0);
      this.cachedDek = null;
    }
  }
}
