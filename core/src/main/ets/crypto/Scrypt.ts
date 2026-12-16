/**
 * Pure ArkTS RFC 7914 Scrypt KDF implementation.
 * Required for decrypting Aegis Authenticator encrypted JSON vaults on HarmonyOS without native Scrypt bindings.
 */

import { pbkdf2Sha256Sync } from './PureHash';

function rotl(a: number, b: number): number {
  return ((a << b) | (a >>> (32 - b))) >>> 0;
}

function salsa208Core(b: Uint32Array): void {
  const x = new Uint32Array(16);
  for (let i = 0; i < 16; i++) {
    x[i] = b[i];
  }

  for (let i = 0; i < 8; i += 2) {
    // Column round
    x[4] ^= rotl((x[0] + x[12]) >>> 0, 7);
    x[8] ^= rotl((x[4] + x[0]) >>> 0, 9);
    x[12] ^= rotl((x[8] + x[4]) >>> 0, 13);
    x[0] ^= rotl((x[12] + x[8]) >>> 0, 18);

    x[9] ^= rotl((x[5] + x[1]) >>> 0, 7);
    x[13] ^= rotl((x[9] + x[5]) >>> 0, 9);
    x[1] ^= rotl((x[13] + x[9]) >>> 0, 13);
    x[5] ^= rotl((x[1] + x[13]) >>> 0, 18);

    x[14] ^= rotl((x[10] + x[6]) >>> 0, 7);
    x[2] ^= rotl((x[14] + x[10]) >>> 0, 9);
    x[6] ^= rotl((x[2] + x[14]) >>> 0, 13);
    x[10] ^= rotl((x[6] + x[2]) >>> 0, 18);

    x[3] ^= rotl((x[15] + x[11]) >>> 0, 7);
    x[7] ^= rotl((x[3] + x[15]) >>> 0, 9);
    x[11] ^= rotl((x[7] + x[3]) >>> 0, 13);
    x[15] ^= rotl((x[11] + x[7]) >>> 0, 18);

    // Row round
    x[1] ^= rotl((x[0] + x[3]) >>> 0, 7);
    x[2] ^= rotl((x[1] + x[0]) >>> 0, 9);
    x[3] ^= rotl((x[2] + x[1]) >>> 0, 13);
    x[0] ^= rotl((x[3] + x[2]) >>> 0, 18);

    x[6] ^= rotl((x[5] + x[4]) >>> 0, 7);
    x[7] ^= rotl((x[6] + x[5]) >>> 0, 9);
    x[4] ^= rotl((x[7] + x[6]) >>> 0, 13);
    x[5] ^= rotl((x[4] + x[7]) >>> 0, 18);

    x[11] ^= rotl((x[10] + x[9]) >>> 0, 7);
    x[8] ^= rotl((x[11] + x[10]) >>> 0, 9);
    x[9] ^= rotl((x[8] + x[11]) >>> 0, 13);
    x[10] ^= rotl((x[9] + x[8]) >>> 0, 18);

    x[12] ^= rotl((x[15] + x[14]) >>> 0, 7);
    x[13] ^= rotl((x[12] + x[15]) >>> 0, 9);
    x[14] ^= rotl((x[13] + x[12]) >>> 0, 13);
    x[15] ^= rotl((x[14] + x[13]) >>> 0, 18);
  }

  for (let i = 0; i < 16; i++) {
    b[i] = (b[i] + x[i]) >>> 0;
  }
}

function blockMix(b: Uint32Array, bOffset: number, y: Uint32Array, r: number): void {
  const x = new Uint32Array(16);
  const lastBlockOffset = bOffset + (2 * r - 1) * 16;
  for (let i = 0; i < 16; i++) {
    x[i] = b[lastBlockOffset + i];
  }

  for (let i = 0; i < 2 * r; i++) {
    const curOffset = bOffset + i * 16;
    for (let j = 0; j < 16; j++) {
      x[j] ^= b[curOffset + j];
    }
    salsa208Core(x);
    const destBlock = (i % 2 === 0) ? (i >> 1) : (r + (i >> 1));
    const destOffset = destBlock * 16;
    for (let j = 0; j < 16; j++) {
      y[destOffset + j] = x[j];
    }
  }

  const totalWords = 32 * r;
  for (let i = 0; i < totalWords; i++) {
    b[bOffset + i] = y[i];
  }
}

function roMix(b: Uint32Array, bOffset: number, r: number, n: number): void {
  const blockWords = 32 * r;
  const v = new Uint32Array(n * blockWords);
  const y = new Uint32Array(blockWords);

  for (let i = 0; i < n; i++) {
    const vOffset = i * blockWords;
    for (let j = 0; j < blockWords; j++) {
      v[vOffset + j] = b[bOffset + j];
    }
    blockMix(b, bOffset, y, r);
  }

  const mask = (n - 1) >>> 0;
  const intOffset = (2 * r - 1) * 16;

  for (let i = 0; i < n; i++) {
    const j = (b[bOffset + intOffset] & mask) >>> 0;
    const vOffset = j * blockWords;
    for (let k = 0; k < blockWords; k++) {
      b[bOffset + k] ^= v[vOffset + k];
    }
    blockMix(b, bOffset, y, r);
  }
}

export function scryptSync(
  password: Uint8Array,
  salt: Uint8Array,
  n: number,
  r: number,
  p: number,
  dkLen: number
): Uint8Array {
  if (n <= 1 || (n & (n - 1)) !== 0) {
    throw new Error('Scrypt parameter N must be a power of 2 greater than 1');
  }
  if (r <= 0 || p <= 0 || dkLen <= 0) {
    throw new Error('Invalid Scrypt parameters');
  }

  const blockSizeBytes = 128 * r;
  const bBytes = pbkdf2Sha256Sync(password, salt, 1, p * blockSizeBytes);

  const wordCount = (p * blockSizeBytes) / 4;
  const bWords = new Uint32Array(wordCount);
  const dv = new DataView(bBytes.buffer, bBytes.byteOffset, bBytes.byteLength);
  for (let i = 0; i < wordCount; i++) {
    bWords[i] = dv.getUint32(i * 4, true);
  }

  const blockWords = 32 * r;
  for (let i = 0; i < p; i++) {
    roMix(bWords, i * blockWords, r, n);
  }

  const outSalt = new Uint8Array(p * blockSizeBytes);
  const outView = new DataView(outSalt.buffer);
  for (let i = 0; i < wordCount; i++) {
    outView.setUint32(i * 4, bWords[i], true);
  }

  return pbkdf2Sha256Sync(password, outSalt, 1, dkLen);
}
