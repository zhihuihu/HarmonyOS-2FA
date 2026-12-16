import test from 'node:test';
import assert from 'node:assert/strict';

import {
  base32Decode,
  base32Encode,
  hexEncode,
  utf8ToBytes
} from '../core/src/main/ets/crypto/Encoding';
import {
  generateHotpFromBytes,
  generateOtpSnapshot,
  generateSteamCodeFromBytes
} from '../core/src/main/ets/crypto/OtpGenerator';
import { scryptSync } from '../core/src/main/ets/crypto/Scrypt';
import { createDefaultEntry } from '../core/src/main/ets/models/OtpModels';

test('Base32 lenient decode and encode round-trip', () => {
  const raw = utf8ToBytes('12345678901234567890');
  const encoded = base32Encode(raw, true);
  assert.equal(encoded, 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ');

  // Spaces, hyphens, lowercase, missing padding
  const decoded = base32Decode('gezd-gnbv gy3t qojq gezd gnbv gy3t qojq');
  assert.deepEqual(decoded, raw);
});

test('HOTP RFC 4226 Appendix D official test vectors', () => {
  const secret = utf8ToBytes('12345678901234567890');
  const expected = [
    '755224',
    '287082',
    '359152',
    '969429',
    '338314',
    '254676',
    '287922',
    '162583',
    '399871',
    '520489'
  ];

  for (let c = 0; c < expected.length; c++) {
    assert.equal(generateHotpFromBytes(secret, c, 6, 'SHA1'), expected[c]);
  }
});

test('TOTP RFC 6238 Appendix B official test vectors (SHA1, SHA256, SHA512)', () => {
  const secretSha1 = base32Encode(utf8ToBytes('12345678901234567890'));
  const secretSha256 = base32Encode(utf8ToBytes('12345678901234567890123456789012'));
  const secretSha512 = base32Encode(
    utf8ToBytes('1234567890123456789012345678901234567890123456789012345678901234')
  );

  const vectors: Array<{ timeSec: number; sha1: string; sha256: string; sha512: string }> = [
    { timeSec: 59, sha1: '94287082', sha256: '46119246', sha512: '90693936' },
    { timeSec: 1111111109, sha1: '07081804', sha256: '68084774', sha512: '25091201' },
    { timeSec: 1111111111, sha1: '14050471', sha256: '67062674', sha512: '99943326' },
    { timeSec: 1234567890, sha1: '89005924', sha256: '91819424', sha512: '93441116' },
    { timeSec: 2000000000, sha1: '69279037', sha256: '90698825', sha512: '38618901' },
    { timeSec: 20000000000, sha1: '65353130', sha256: '77737706', sha512: '47863826' }
  ];

  for (const v of vectors) {
    const e1 = { ...createDefaultEntry(secretSha1), algorithm: 'SHA1' as const, digits: 8 };
    const e256 = { ...createDefaultEntry(secretSha256), algorithm: 'SHA256' as const, digits: 8 };
    const e512 = { ...createDefaultEntry(secretSha512), algorithm: 'SHA512' as const, digits: 8 };

    assert.equal(generateOtpSnapshot(e1, v.timeSec * 1000).code, v.sha1);
    assert.equal(generateOtpSnapshot(e256, v.timeSec * 1000).code, v.sha256);
    assert.equal(generateOtpSnapshot(e512, v.timeSec * 1000).code, v.sha512);
  }
});

test('Steam Guard 5-char alphanumeric generation', () => {
  const secret = base32Decode('HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ');
  const code = generateSteamCodeFromBytes(secret, Math.floor(1700000000 / 30));
  assert.equal(code.length, 5);
  assert.match(code, /^[23456789BCDFGHJKMNPQRTVWXY]{5}$/);

  const entry = {
    ...createDefaultEntry('HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ'),
    type: 'STEAM' as const,
    digits: 5
  };
  const snap = generateOtpSnapshot(entry, 1700000000 * 1000);
  assert.equal(snap.code, code);
  assert.equal(snap.remainingSeconds, 30 - (1700000000 % 30));
});

test('Scrypt RFC 7914 official test vector', () => {
  // RFC 7914 Section 12: scrypt("", "", 16, 1, 1, 64)
  const dk = scryptSync(utf8ToBytes(''), utf8ToBytes(''), 16, 1, 1, 64);
  assert.equal(
    hexEncode(dk),
    '77d6576238657b203b19ca42c18a0497f16b4844e3074ae8dfdffa3fede21442' +
      'fcd0069ded0948f8326a753a0fc81f17e8d3e0fb2e0d3628cf35e20c38d18906'
  );
});
