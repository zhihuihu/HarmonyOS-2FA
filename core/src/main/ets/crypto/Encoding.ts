/**
 * Pure ArkTS encoding utilities: UTF-8, Base32 (RFC 4648 lenient), Base64, Base64Url, Hex.
 * Zero dependency on browser/Node/HarmonyOS runtime globals.
 */

const BASE32_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
const BASE64_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

export function utf8ToBytes(str: string): Uint8Array {
  const out: number[] = [];
  for (let i = 0; i < str.length; i++) {
    let codePoint = str.charCodeAt(i);
    if (codePoint >= 0xD800 && codePoint <= 0xDBFF && i + 1 < str.length) {
      const low = str.charCodeAt(i + 1);
      if (low >= 0xDC00 && low <= 0xDFFF) {
        codePoint = ((codePoint - 0xD800) << 10) + (low - 0xDC00) + 0x10000;
        i++;
      }
    }
    if (codePoint < 0x80) {
      out.push(codePoint);
    } else if (codePoint < 0x800) {
      out.push(0xC0 | (codePoint >> 6));
      out.push(0x80 | (codePoint & 0x3F));
    } else if (codePoint < 0x10000) {
      out.push(0xE0 | (codePoint >> 12));
      out.push(0x80 | ((codePoint >> 6) & 0x3F));
      out.push(0x80 | (codePoint & 0x3F));
    } else {
      out.push(0xF0 | (codePoint >> 18));
      out.push(0x80 | ((codePoint >> 12) & 0x3F));
      out.push(0x80 | ((codePoint >> 6) & 0x3F));
      out.push(0x80 | (codePoint & 0x3F));
    }
  }
  return new Uint8Array(out);
}

export function bytesToUtf8(bytes: Uint8Array): string {
  let result = '';
  let i = 0;
  while (i < bytes.length) {
    const b0 = bytes[i++];
    if (b0 < 0x80) {
      result += String.fromCharCode(b0);
    } else if ((b0 & 0xE0) === 0xC0 && i < bytes.length) {
      const b1 = bytes[i++];
      const cp = ((b0 & 0x1F) << 6) | (b1 & 0x3F);
      result += String.fromCharCode(cp);
    } else if ((b0 & 0xF0) === 0xE0 && i + 1 < bytes.length) {
      const b1 = bytes[i++];
      const b2 = bytes[i++];
      const cp = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F);
      result += String.fromCharCode(cp);
    } else if ((b0 & 0xF8) === 0xF0 && i + 2 < bytes.length) {
      const b1 = bytes[i++];
      const b2 = bytes[i++];
      const b3 = bytes[i++];
      const cp = ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F);
      const offset = cp - 0x10000;
      result += String.fromCharCode(0xD800 + (offset >> 10), 0xDC00 + (offset & 0x3FF));
    } else {
      result += '\uFFFD';
    }
  }
  return result;
}

/**
 * Normalizes a Base32 secret: strips whitespace/hyphens/padding and uppercases.
 */
export function normalizeBase32(input: string): string {
  let cleaned = '';
  for (let i = 0; i < input.length; i++) {
    const ch = input.charAt(i).toUpperCase();
    if (ch === ' ' || ch === '\t' || ch === '\r' || ch === '\n' || ch === '-' || ch === '=') {
      continue;
    }
    cleaned += ch;
  }
  return cleaned;
}

export function isValidBase32(input: string): boolean {
  const cleaned = normalizeBase32(input);
  if (cleaned.length === 0) {
    return false;
  }
  for (let i = 0; i < cleaned.length; i++) {
    if (BASE32_ALPHABET.indexOf(cleaned.charAt(i)) < 0) {
      return false;
    }
  }
  return true;
}

export function base32Decode(input: string): Uint8Array {
  const cleaned = normalizeBase32(input);
  if (cleaned.length === 0) {
    throw new Error('Base32 secret is empty');
  }

  const out: number[] = [];
  let bits = 0;
  let value = 0;

  for (let i = 0; i < cleaned.length; i++) {
    const ch = cleaned.charAt(i);
    const idx = BASE32_ALPHABET.indexOf(ch);
    if (idx < 0) {
      throw new Error(`Invalid Base32 character: ${ch}`);
    }
    value = (value << 5) | idx;
    bits += 5;
    if (bits >= 8) {
      out.push((value >>> (bits - 8)) & 0xFF);
      bits -= 8;
    }
  }

  return new Uint8Array(out);
}

export function base32Encode(bytes: Uint8Array, withPadding: boolean = false): string {
  if (bytes.length === 0) {
    return '';
  }

  let output = '';
  let bits = 0;
  let value = 0;

  for (let i = 0; i < bytes.length; i++) {
    value = (value << 8) | bytes[i];
    bits += 8;
    while (bits >= 5) {
      output += BASE32_ALPHABET.charAt((value >>> (bits - 5)) & 0x1F);
      bits -= 5;
    }
  }

  if (bits > 0) {
    output += BASE32_ALPHABET.charAt((value << (5 - bits)) & 0x1F);
  }

  if (withPadding) {
    while (output.length % 8 !== 0) {
      output += '=';
    }
  }

  return output;
}

export function base64Encode(bytes: Uint8Array): string {
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const b0 = bytes[i];
    const has1 = i + 1 < bytes.length;
    const has2 = i + 2 < bytes.length;
    const b1 = has1 ? bytes[i + 1] : 0;
    const b2 = has2 ? bytes[i + 2] : 0;

    const triple = (b0 << 16) | (b1 << 8) | b2;
    out += BASE64_ALPHABET.charAt((triple >>> 18) & 0x3F);
    out += BASE64_ALPHABET.charAt((triple >>> 12) & 0x3F);
    out += has1 ? BASE64_ALPHABET.charAt((triple >>> 6) & 0x3F) : '=';
    out += has2 ? BASE64_ALPHABET.charAt(triple & 0x3F) : '=';
  }
  return out;
}

export function base64Decode(input: string): Uint8Array {
  // Support standard Base64, Base64Url (-/_), and whitespace/missing padding
  let cleaned = '';
  for (let i = 0; i < input.length; i++) {
    let ch = input.charAt(i);
    if (ch === ' ' || ch === '\r' || ch === '\n' || ch === '\t') {
      continue;
    }
    if (ch === '-') {
      ch = '+';
    } else if (ch === '_') {
      ch = '/';
    }
    cleaned += ch;
  }
  while (cleaned.length % 4 !== 0) {
    cleaned += '=';
  }

  const out: number[] = [];
  for (let i = 0; i < cleaned.length; i += 4) {
    const c0 = cleaned.charAt(i);
    const c1 = cleaned.charAt(i + 1);
    const c2 = cleaned.charAt(i + 2);
    const c3 = cleaned.charAt(i + 3);

    const v0 = BASE64_ALPHABET.indexOf(c0);
    const v1 = BASE64_ALPHABET.indexOf(c1);
    const v2 = c2 === '=' ? 0 : BASE64_ALPHABET.indexOf(c2);
    const v3 = c3 === '=' ? 0 : BASE64_ALPHABET.indexOf(c3);

    if (v0 < 0 || v1 < 0 || (c2 !== '=' && v2 < 0) || (c3 !== '=' && v3 < 0)) {
      throw new Error('Invalid Base64 input');
    }

    const triple = (v0 << 18) | (v1 << 12) | (v2 << 6) | v3;
    out.push((triple >>> 16) & 0xFF);
    if (c2 !== '=') {
      out.push((triple >>> 8) & 0xFF);
    }
    if (c3 !== '=') {
      out.push(triple & 0xFF);
    }
  }
  return new Uint8Array(out);
}

export function base64UrlEncode(bytes: Uint8Array): string {
  const b64 = base64Encode(bytes);
  let out = '';
  for (let i = 0; i < b64.length; i++) {
    const ch = b64.charAt(i);
    if (ch === '+') {
      out += '-';
    } else if (ch === '/') {
      out += '_';
    } else if (ch !== '=') {
      out += ch;
    }
  }
  return out;
}

export function hexEncode(bytes: Uint8Array): string {
  const hexChars = '0123456789abcdef';
  let out = '';
  for (let i = 0; i < bytes.length; i++) {
    const b = bytes[i];
    out += hexChars.charAt((b >>> 4) & 0x0F);
    out += hexChars.charAt(b & 0x0F);
  }
  return out;
}

export function hexDecode(hex: string): Uint8Array {
  const cleaned = hex.trim().toLowerCase();
  if (cleaned.length % 2 !== 0) {
    throw new Error('Invalid hex string length');
  }
  const out = new Uint8Array(cleaned.length / 2);
  for (let i = 0; i < out.length; i++) {
    const byteVal = parseInt(cleaned.slice(i * 2, i * 2 + 2), 16);
    if (Number.isNaN(byteVal)) {
      throw new Error('Invalid hex character');
    }
    out[i] = byteVal;
  }
  return out;
}

export function concatBytes(parts: Uint8Array[]): Uint8Array {
  let total = 0;
  for (let i = 0; i < parts.length; i++) {
    total += parts[i].length;
  }
  const out = new Uint8Array(total);
  let offset = 0;
  for (let i = 0; i < parts.length; i++) {
    out.set(parts[i], offset);
    offset += parts[i].length;
  }
  return out;
}
