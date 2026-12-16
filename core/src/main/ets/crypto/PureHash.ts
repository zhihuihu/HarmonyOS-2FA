/**
 * Pure ArkTS cryptographic hash & HMAC implementations:
 * - SHA-1 (FIPS 180-4)
 * - SHA-256 (FIPS 180-4)
 * - SHA-512 (FIPS 180-4, implemented with 32-bit word pairs for ArkTS portability)
 * - HMAC-SHA1 / HMAC-SHA256 / HMAC-SHA512 (RFC 2104)
 * - PBKDF2-HMAC-SHA256 (RFC 2898) synchronous fallback
 */

import type { OtpAlgorithm } from '../models/OtpModels';

function rotl32(x: number, n: number): number {
  return ((x << n) | (x >>> (32 - n))) >>> 0;
}

function rotr32(x: number, n: number): number {
  return ((x >>> n) | (x << (32 - n))) >>> 0;
}

export function sha1(message: Uint8Array): Uint8Array {
  const ml = message.length;
  const bitLenHi = Math.floor((ml * 8) / 0x100000000) >>> 0;
  const bitLenLo = ((ml * 8) >>> 0);

  const paddedLen = Math.ceil((ml + 9) / 64) * 64;
  const buf = new Uint8Array(paddedLen);
  buf.set(message, 0);
  buf[ml] = 0x80;

  const view = new DataView(buf.buffer);
  view.setUint32(paddedLen - 8, bitLenHi, false);
  view.setUint32(paddedLen - 4, bitLenLo, false);

  let h0 = 0x67452301;
  let h1 = 0xEFCDAB89;
  let h2 = 0x98BADCFE;
  let h3 = 0x10325476;
  let h4 = 0xC3D2E1F0;

  const w = new Uint32Array(80);

  for (let offset = 0; offset < paddedLen; offset += 64) {
    for (let i = 0; i < 16; i++) {
      w[i] = view.getUint32(offset + i * 4, false);
    }
    for (let i = 16; i < 80; i++) {
      w[i] = rotl32((w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]) >>> 0, 1);
    }

    let a = h0;
    let b = h1;
    let c = h2;
    let d = h3;
    let e = h4;

    for (let i = 0; i < 80; i++) {
      let f = 0;
      let k = 0;
      if (i < 20) {
        f = ((b & c) | ((~b) & d)) >>> 0;
        k = 0x5A827999;
      } else if (i < 40) {
        f = (b ^ c ^ d) >>> 0;
        k = 0x6ED9EBA1;
      } else if (i < 60) {
        f = ((b & c) | (b & d) | (c & d)) >>> 0;
        k = 0x8F1BBCDC;
      } else {
        f = (b ^ c ^ d) >>> 0;
        k = 0xCA62C1D6;
      }
      const temp = (rotl32(a, 5) + f + e + k + w[i]) >>> 0;
      e = d;
      d = c;
      c = rotl32(b, 30);
      b = a;
      a = temp;
    }

    h0 = (h0 + a) >>> 0;
    h1 = (h1 + b) >>> 0;
    h2 = (h2 + c) >>> 0;
    h3 = (h3 + d) >>> 0;
    h4 = (h4 + e) >>> 0;
  }

  const out = new Uint8Array(20);
  const outView = new DataView(out.buffer);
  outView.setUint32(0, h0, false);
  outView.setUint32(4, h1, false);
  outView.setUint32(8, h2, false);
  outView.setUint32(12, h3, false);
  outView.setUint32(16, h4, false);
  return out;
}

const SHA256_K: Uint32Array = new Uint32Array([
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
]);

export function sha256(message: Uint8Array): Uint8Array {
  const ml = message.length;
  const bitLenHi = Math.floor((ml * 8) / 0x100000000) >>> 0;
  const bitLenLo = ((ml * 8) >>> 0);

  const paddedLen = Math.ceil((ml + 9) / 64) * 64;
  const buf = new Uint8Array(paddedLen);
  buf.set(message, 0);
  buf[ml] = 0x80;

  const view = new DataView(buf.buffer);
  view.setUint32(paddedLen - 8, bitLenHi, false);
  view.setUint32(paddedLen - 4, bitLenLo, false);

  let h0 = 0x6a09e667;
  let h1 = 0xbb67ae85;
  let h2 = 0x3c6ef372;
  let h3 = 0xa54ff53a;
  let h4 = 0x510e527f;
  let h5 = 0x9b05688c;
  let h6 = 0x1f83d9ab;
  let h7 = 0x5be0cd19;

  const w = new Uint32Array(64);

  for (let offset = 0; offset < paddedLen; offset += 64) {
    for (let i = 0; i < 16; i++) {
      w[i] = view.getUint32(offset + i * 4, false);
    }
    for (let i = 16; i < 64; i++) {
      const s0 = (rotr32(w[i - 15], 7) ^ rotr32(w[i - 15], 18) ^ (w[i - 15] >>> 3)) >>> 0;
      const s1 = (rotr32(w[i - 2], 17) ^ rotr32(w[i - 2], 19) ^ (w[i - 2] >>> 10)) >>> 0;
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) >>> 0;
    }

    let a = h0;
    let b = h1;
    let c = h2;
    let d = h3;
    let e = h4;
    let f = h5;
    let g = h6;
    let h = h7;

    for (let i = 0; i < 64; i++) {
      const S1 = (rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25)) >>> 0;
      const ch = ((e & f) ^ ((~e) & g)) >>> 0;
      const temp1 = (h + S1 + ch + SHA256_K[i] + w[i]) >>> 0;
      const S0 = (rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22)) >>> 0;
      const maj = ((a & b) ^ (a & c) ^ (b & c)) >>> 0;
      const temp2 = (S0 + maj) >>> 0;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) >>> 0;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) >>> 0;
    }

    h0 = (h0 + a) >>> 0;
    h1 = (h1 + b) >>> 0;
    h2 = (h2 + c) >>> 0;
    h3 = (h3 + d) >>> 0;
    h4 = (h4 + e) >>> 0;
    h5 = (h5 + f) >>> 0;
    h6 = (h6 + g) >>> 0;
    h7 = (h7 + h) >>> 0;
  }

  const out = new Uint8Array(32);
  const outView = new DataView(out.buffer);
  outView.setUint32(0, h0, false);
  outView.setUint32(4, h1, false);
  outView.setUint32(8, h2, false);
  outView.setUint32(12, h3, false);
  outView.setUint32(16, h4, false);
  outView.setUint32(20, h5, false);
  outView.setUint32(24, h6, false);
  outView.setUint32(28, h7, false);
  return out;
}

// SHA-512 constants split into high/low 32-bit unsigned words
const SHA512_K_HI: Uint32Array = new Uint32Array([
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  0xca273ece, 0xd186b8c7, 0xeada7dd6, 0xf57d4f7f, 0x06f067aa, 0x0a637dc5, 0x113f9804, 0x1b710b35,
  0x28db77f5, 0x32caab7b, 0x3c9ebe0a, 0x431d67c4, 0x4cc5d4be, 0x597f299c, 0x5fcb6fab, 0x6c44198c
]);

const SHA512_K_LO: Uint32Array = new Uint32Array([
  0xd728ae22, 0x23ef65cd, 0xec4d3b2f, 0x8189dbbc, 0xf348b538, 0xb605d019, 0xaf194f9b, 0xda6d8118,
  0xa3030242, 0x45706fbe, 0x4ee4b28c, 0xd5ffb4e2, 0xf27b896f, 0x3b1696b1, 0x25c71235, 0xcf692694,
  0x9ef14ad2, 0x384f25e3, 0x8b8cd5b5, 0x77ac9c65, 0x592b0275, 0x6ea6e483, 0xbd41fbd4, 0x831153b5,
  0xee66dfab, 0x2db43210, 0x98fb213f, 0xbeef0ee4, 0x3da88fc2, 0x930aa725, 0xe003826f, 0x0a0e6e70,
  0x46d22ffc, 0x5c26c926, 0x5ac42aed, 0x9d95b3df, 0x8baf63de, 0x3c77b2a8, 0x47edaee6, 0x1482353b,
  0x4cf10364, 0xbc423001, 0xd0f89791, 0x0654be30, 0xd6ef5218, 0x5565a910, 0x5771202a, 0x32bbd1b8,
  0xb8d2d0c8, 0x5141ab53, 0xdf8eeb99, 0xe19b48a8, 0xc5c95a63, 0xe3418acb, 0x7763e373, 0xd6b2b8a3,
  0x5defb2fc, 0x43172f60, 0xa1f0ab72, 0x1a6439ec, 0x23631e28, 0xde82bde9, 0xb2c67915, 0xe372532b,
  0xea26619c, 0x21c0c207, 0xcde0eb1e, 0xee6ed178, 0x72176fba, 0xa2c898a6, 0xbef90dae, 0x131c471b,
  0x23047d84, 0x40c72493, 0x15c9bebc, 0x9c100d4c, 0xcb3e42b6, 0xfc657e2a, 0x3ad6faec, 0x4a475817
]);

class U64 {
  hi: number;
  lo: number;

  constructor(hi: number, lo: number) {
    this.hi = hi >>> 0;
    this.lo = lo >>> 0;
  }
}

function add64(a: U64, b: U64): U64 {
  const lo = (a.lo + b.lo) >>> 0;
  const carry = lo < a.lo ? 1 : 0;
  const hi = (a.hi + b.hi + carry) >>> 0;
  return new U64(hi, lo);
}

function rotr64(x: U64, n: number): U64 {
  if (n < 32) {
    return new U64(
      ((x.hi >>> n) | (x.lo << (32 - n))) >>> 0,
      ((x.lo >>> n) | (x.hi << (32 - n))) >>> 0
    );
  }
  const s = n - 32;
  if (s === 0) {
    return new U64(x.lo, x.hi);
  }
  return new U64(
    ((x.lo >>> s) | (x.hi << (32 - s))) >>> 0,
    ((x.hi >>> s) | (x.lo << (32 - s))) >>> 0
  );
}

function shr64(x: U64, n: number): U64 {
  if (n < 32) {
    return new U64(
      x.hi >>> n,
      ((x.lo >>> n) | (x.hi << (32 - n))) >>> 0
    );
  }
  return new U64(0, x.hi >>> (n - 32));
}

function xor64(a: U64, b: U64): U64 {
  return new U64((a.hi ^ b.hi) >>> 0, (a.lo ^ b.lo) >>> 0);
}

export function sha512(message: Uint8Array): Uint8Array {
  const ml = message.length;
  const bitLenHi = Math.floor((ml * 8) / 0x100000000) >>> 0;
  const bitLenLo = (ml * 8) >>> 0;

  const paddedLen = Math.ceil((ml + 17) / 128) * 128;
  const buf = new Uint8Array(paddedLen);
  buf.set(message, 0);
  buf[ml] = 0x80;

  const view = new DataView(buf.buffer);
  view.setUint32(paddedLen - 8, bitLenHi, false);
  view.setUint32(paddedLen - 4, bitLenLo, false);

  const H: U64[] = [
    new U64(0x6a09e667, 0xf3bcc908),
    new U64(0xbb67ae85, 0x84caa73b),
    new U64(0x3c6ef372, 0xfe94f82b),
    new U64(0xa54ff53a, 0x5f1d36f1),
    new U64(0x510e527f, 0xade682d1),
    new U64(0x9b05688c, 0x2b3e6c1f),
    new U64(0x1f83d9ab, 0xfb41bd6b),
    new U64(0x5be0cd19, 0x137e2179)
  ];

  const W: U64[] = new Array<U64>(80);

  for (let offset = 0; offset < paddedLen; offset += 128) {
    for (let i = 0; i < 16; i++) {
      W[i] = new U64(
        view.getUint32(offset + i * 8, false),
        view.getUint32(offset + i * 8 + 4, false)
      );
    }
    for (let i = 16; i < 80; i++) {
      const s0 = xor64(xor64(rotr64(W[i - 15], 1), rotr64(W[i - 15], 8)), shr64(W[i - 15], 7));
      const s1 = xor64(xor64(rotr64(W[i - 2], 19), rotr64(W[i - 2], 61)), shr64(W[i - 2], 6));
      W[i] = add64(add64(W[i - 16], s0), add64(W[i - 7], s1));
    }

    let a = H[0];
    let b = H[1];
    let c = H[2];
    let d = H[3];
    let e = H[4];
    let f = H[5];
    let g = H[6];
    let h = H[7];

    for (let i = 0; i < 80; i++) {
      const S1 = xor64(xor64(rotr64(e, 14), rotr64(e, 18)), rotr64(e, 41));
      const ch = new U64(
        ((e.hi & f.hi) ^ ((~e.hi) & g.hi)) >>> 0,
        ((e.lo & f.lo) ^ ((~e.lo) & g.lo)) >>> 0
      );
      const ki = new U64(SHA512_K_HI[i], SHA512_K_LO[i]);
      const temp1 = add64(add64(add64(h, S1), add64(ch, ki)), W[i]);

      const S0 = xor64(xor64(rotr64(a, 28), rotr64(a, 34)), rotr64(a, 39));
      const maj = new U64(
        ((a.hi & b.hi) ^ (a.hi & c.hi) ^ (b.hi & c.hi)) >>> 0,
        ((a.lo & b.lo) ^ (a.lo & c.lo) ^ (b.lo & c.lo)) >>> 0
      );
      const temp2 = add64(S0, maj);

      h = g;
      g = f;
      f = e;
      e = add64(d, temp1);
      d = c;
      c = b;
      b = a;
      a = add64(temp1, temp2);
    }

    H[0] = add64(H[0], a);
    H[1] = add64(H[1], b);
    H[2] = add64(H[2], c);
    H[3] = add64(H[3], d);
    H[4] = add64(H[4], e);
    H[5] = add64(H[5], f);
    H[6] = add64(H[6], g);
    H[7] = add64(H[7], h);
  }

  const out = new Uint8Array(64);
  const outView = new DataView(out.buffer);
  for (let i = 0; i < 8; i++) {
    outView.setUint32(i * 8, H[i].hi, false);
    outView.setUint32(i * 8 + 4, H[i].lo, false);
  }
  return out;
}

export function hmac(algorithm: OtpAlgorithm, key: Uint8Array, message: Uint8Array): Uint8Array {
  const blockSize = algorithm === 'SHA512' ? 128 : 64;
  const hashFn = (data: Uint8Array): Uint8Array => {
    if (algorithm === 'SHA1') {
      return sha1(data);
    }
    if (algorithm === 'SHA256') {
      return sha256(data);
    }
    return sha512(data);
  };

  let normalizedKey: Uint8Array;
  if (key.length > blockSize) {
    normalizedKey = hashFn(key);
  } else {
    normalizedKey = key;
  }

  const paddedKey = new Uint8Array(blockSize);
  paddedKey.set(normalizedKey, 0);

  const oKeyPad = new Uint8Array(blockSize);
  const iKeyPad = new Uint8Array(blockSize);
  for (let i = 0; i < blockSize; i++) {
    oKeyPad[i] = paddedKey[i] ^ 0x5C;
    iKeyPad[i] = paddedKey[i] ^ 0x36;
  }

  const innerInput = new Uint8Array(blockSize + message.length);
  innerInput.set(iKeyPad, 0);
  innerInput.set(message, blockSize);
  const innerHash = hashFn(innerInput);

  const outerInput = new Uint8Array(blockSize + innerHash.length);
  outerInput.set(oKeyPad, 0);
  outerInput.set(innerHash, blockSize);
  return hashFn(outerInput);
}

/**
 * Pure synchronous PBKDF2-HMAC-SHA256 (RFC 2898).
 * Used directly by Scrypt (iterations=1) and as fallback when native KDF isn't injected.
 */
export function pbkdf2Sha256Sync(
  password: Uint8Array,
  salt: Uint8Array,
  iterations: number,
  keyLength: number
): Uint8Array {
  const hashLen = 32;
  const blockCount = Math.ceil(keyLength / hashLen);
  const derived = new Uint8Array(blockCount * hashLen);

  for (let block = 1; block <= blockCount; block++) {
    const saltWithIndex = new Uint8Array(salt.length + 4);
    saltWithIndex.set(salt, 0);
    const dv = new DataView(saltWithIndex.buffer);
    dv.setUint32(salt.length, block, false);

    let u = hmac('SHA256', password, saltWithIndex);
    const t = new Uint8Array(u);

    for (let iter = 1; iter < iterations; iter++) {
      u = hmac('SHA256', password, u);
      for (let j = 0; j < hashLen; j++) {
        t[j] ^= u[j];
      }
    }

    derived.set(t, (block - 1) * hashLen);
  }

  return derived.slice(0, keyLength);
}
