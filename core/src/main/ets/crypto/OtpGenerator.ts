/**
 * OTP code generator supporting:
 * - HOTP (RFC 4226)
 * - TOTP (RFC 6238)
 * - Steam Guard (5-character alphanumeric)
 */

import type { OtpAlgorithm, OtpCodeSnapshot, OtpEntryInput } from '../models/OtpModels';
import { base32Decode } from './Encoding';
import { hmac } from './PureHash';

const STEAM_ALPHABET = '23456789BCDFGHJKMNPQRTVWXY';

function counterToBigEndianBytes(counter: number): Uint8Array {
  const bytes = new Uint8Array(8);
  let value = Math.floor(counter);
  for (let i = 7; i >= 0; i--) {
    bytes[i] = value & 0xFF;
    value = Math.floor(value / 256);
  }
  return bytes;
}

export function generateHotpFromBytes(
  secretBytes: Uint8Array,
  counter: number,
  digits: number = 6,
  algorithm: OtpAlgorithm = 'SHA1'
): string {
  const counterBytes = counterToBigEndianBytes(counter);
  const digest = hmac(algorithm, secretBytes, counterBytes);
  const offset = digest[digest.length - 1] & 0x0F;

  const binary =
    ((digest[offset] & 0x7F) << 24) |
    ((digest[offset + 1] & 0xFF) << 16) |
    ((digest[offset + 2] & 0xFF) << 8) |
    (digest[offset + 3] & 0xFF);

  const safeDigits = Math.max(4, Math.min(10, digits));
  const mod = Math.pow(10, safeDigits);
  const otpNum = (binary >>> 0) % mod;
  return otpNum.toString().padStart(safeDigits, '0');
}

export function generateSteamCodeFromBytes(secretBytes: Uint8Array, counter: number): string {
  const counterBytes = counterToBigEndianBytes(counter);
  const digest = hmac('SHA1', secretBytes, counterBytes);
  const offset = digest[digest.length - 1] & 0x0F;

  let fullCode =
    (((digest[offset] & 0x7F) << 24) |
      ((digest[offset + 1] & 0xFF) << 16) |
      ((digest[offset + 2] & 0xFF) << 8) |
      (digest[offset + 3] & 0xFF)) >>> 0;

  let code = '';
  const alphabetLen = STEAM_ALPHABET.length;
  for (let i = 0; i < 5; i++) {
    code += STEAM_ALPHABET.charAt(fullCode % alphabetLen);
    fullCode = Math.floor(fullCode / alphabetLen);
  }
  return code;
}

export function formatOtpCode(code: string): string {
  if (code.length === 6) {
    return `${code.slice(0, 3)} ${code.slice(3)}`;
  }
  if (code.length === 8) {
    return `${code.slice(0, 4)} ${code.slice(4)}`;
  }
  return code;
}

export function generateOtpSnapshot(
  entry: OtpEntryInput,
  nowMs: number = Date.now(),
  timeOffsetSeconds: number = 0
): OtpCodeSnapshot {
  const secretBytes = base32Decode(entry.secret);

  if (entry.type === 'HOTP') {
    const code = generateHotpFromBytes(secretBytes, entry.counter, entry.digits, entry.algorithm);
    const nextCode = generateHotpFromBytes(secretBytes, entry.counter + 1, entry.digits, entry.algorithm);
    return {
      code,
      formattedCode: formatOtpCode(code),
      nextCode,
      formattedNextCode: formatOtpCode(nextCode),
      remainingSeconds: 0,
      period: 0,
      progress: 1,
      counter: entry.counter
    };
  }

  const period = entry.period > 0 ? entry.period : 30;
  const nowSeconds = Math.floor(nowMs / 1000) + timeOffsetSeconds;
  const step = Math.floor(nowSeconds / period);
  const elapsed = ((nowSeconds % period) + period) % period;
  const remainingSeconds = period - elapsed;
  const progress = remainingSeconds / period;

  let code: string;
  let nextCode: string;
  if (entry.type === 'STEAM') {
    code = generateSteamCodeFromBytes(secretBytes, step);
    nextCode = generateSteamCodeFromBytes(secretBytes, step + 1);
  } else {
    code = generateHotpFromBytes(secretBytes, step, entry.digits, entry.algorithm);
    nextCode = generateHotpFromBytes(secretBytes, step + 1, entry.digits, entry.algorithm);
  }

  return {
    code,
    formattedCode: formatOtpCode(code),
    nextCode,
    formattedNextCode: formatOtpCode(nextCode),
    remainingSeconds,
    period,
    progress,
    counter: step
  };
}
