import { createCipheriv, createDecipheriv, pbkdf2, randomBytes } from 'node:crypto';
import type { AesGcmCipherResult, CryptoProvider } from '../core/src/main/ets/crypto/CryptoProvider';

export class NodeCryptoProvider implements CryptoProvider {
  async randomBytes(length: number): Promise<Uint8Array> {
    return new Uint8Array(randomBytes(length));
  }

  async pbkdf2Sha256(
    password: Uint8Array,
    salt: Uint8Array,
    iterations: number,
    keyLength: number
  ): Promise<Uint8Array> {
    return new Promise<Uint8Array>((resolve, reject) => {
      pbkdf2(password, salt, iterations, keyLength, 'sha256', (err, derived) => {
        if (err) {
          reject(err);
        } else {
          resolve(new Uint8Array(derived));
        }
      });
    });
  }

  async aesGcmEncrypt(
    key: Uint8Array,
    plaintext: Uint8Array,
    iv: Uint8Array,
    aad?: Uint8Array
  ): Promise<AesGcmCipherResult> {
    const cipher = createCipheriv('aes-256-gcm', key, iv);
    if (aad) {
      cipher.setAAD(aad);
    }
    const encrypted = Buffer.concat([cipher.update(plaintext), cipher.final()]);
    const authTag = cipher.getAuthTag();
    return {
      ciphertext: new Uint8Array(encrypted),
      iv: new Uint8Array(iv),
      authTag: new Uint8Array(authTag)
    };
  }

  async aesGcmDecrypt(
    key: Uint8Array,
    ciphertext: Uint8Array,
    iv: Uint8Array,
    authTag: Uint8Array,
    aad?: Uint8Array
  ): Promise<Uint8Array> {
    const decipher = createDecipheriv('aes-256-gcm', key, iv);
    if (aad) {
      decipher.setAAD(aad);
    }
    decipher.setAuthTag(authTag);
    const decrypted = Buffer.concat([decipher.update(ciphertext), decipher.final()]);
    return new Uint8Array(decrypted);
  }
}
