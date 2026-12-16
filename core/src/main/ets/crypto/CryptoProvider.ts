/**
 * Pluggable cryptographic primitive interface.
 * - On HarmonyOS 5/6/7: backed by @kit.CryptoArchitectureKit (hardware/native accelerated).
 * - In local Node.js unit tests: backed by node:crypto.
 */

export interface AesGcmCipherResult {
  ciphertext: Uint8Array;
  iv: Uint8Array;
  authTag: Uint8Array;
}

export interface CryptoProvider {
  randomBytes(length: number): Promise<Uint8Array>;

  pbkdf2Sha256(
    password: Uint8Array,
    salt: Uint8Array,
    iterations: number,
    keyLength: number
  ): Promise<Uint8Array>;

  aesGcmEncrypt(
    key: Uint8Array,
    plaintext: Uint8Array,
    iv: Uint8Array,
    aad?: Uint8Array
  ): Promise<AesGcmCipherResult>;

  aesGcmDecrypt(
    key: Uint8Array,
    ciphertext: Uint8Array,
    iv: Uint8Array,
    authTag: Uint8Array,
    aad?: Uint8Array
  ): Promise<Uint8Array>;
}
