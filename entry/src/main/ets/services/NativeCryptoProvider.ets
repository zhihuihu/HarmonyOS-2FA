import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import type { AesGcmCipherResult, CryptoProvider } from '@zerokey/core';

/**
 * HarmonyOS NEXT native implementation of CryptoProvider using @kit.CryptoArchitectureKit.
 */
export class NativeCryptoProvider implements CryptoProvider {
  async randomBytes(length: number): Promise<Uint8Array> {
    const rand = cryptoFramework.createRandom();
    const blob = await rand.generateRandom(length);
    return new Uint8Array(blob.data);
  }

  async pbkdf2Sha256(
    password: Uint8Array,
    salt: Uint8Array,
    iterations: number,
    keyLength: number
  ): Promise<Uint8Array> {
    const kdf = cryptoFramework.createKdf('PBKDF2|SHA256');
    const spec: cryptoFramework.PBKDF2Spec = {
      algName: 'PBKDF2',
      password: password,
      salt: salt,
      iterations: iterations,
      keySize: keyLength
    };
    const derived = await kdf.generateSecret(spec);
    return new Uint8Array(derived.data);
  }

  async aesGcmEncrypt(
    key: Uint8Array,
    plaintext: Uint8Array,
    iv: Uint8Array,
    aad?: Uint8Array
  ): Promise<AesGcmCipherResult> {
    const symKeyGen = cryptoFramework.createSymKeyGenerator('AES256');
    const symKey = await symKeyGen.convertKey({ data: key });

    const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    const gcmParams: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: { data: iv },
      aad: { data: aad ? aad : new Uint8Array(0) },
      authTag: { data: new Uint8Array(16) }
    };

    await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, gcmParams);
    const updateRes = await cipher.update({ data: plaintext });
    const finalRes = await cipher.doFinal(null);

    return {
      ciphertext: updateRes ? new Uint8Array(updateRes.data) : new Uint8Array(0),
      iv: new Uint8Array(iv),
      authTag: finalRes ? new Uint8Array(finalRes.data) : new Uint8Array(0)
    };
  }

  async aesGcmDecrypt(
    key: Uint8Array,
    ciphertext: Uint8Array,
    iv: Uint8Array,
    authTag: Uint8Array,
    aad?: Uint8Array
  ): Promise<Uint8Array> {
    const symKeyGen = cryptoFramework.createSymKeyGenerator('AES256');
    const symKey = await symKeyGen.convertKey({ data: key });

    const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    const gcmParams: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: { data: iv },
      aad: { data: aad ? aad : new Uint8Array(0) },
      authTag: { data: authTag }
    };

    await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, gcmParams);
    const updateRes = ciphertext.length > 0 ? await cipher.update({ data: ciphertext }) : null;
    const finalRes = await cipher.doFinal(null);

    const part1 = updateRes ? new Uint8Array(updateRes.data) : new Uint8Array(0);
    const part2 = finalRes ? new Uint8Array(finalRes.data) : new Uint8Array(0);
    const merged = new Uint8Array(part1.length + part2.length);
    merged.set(part1, 0);
    merged.set(part2, part1.length);
    return merged;
  }
}
