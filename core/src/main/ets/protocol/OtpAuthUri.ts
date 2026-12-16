/**
 * Parser and serializer for Key URI Format:
 * otpauth://TYPE/LABEL?PARAMETERS
 * Supports TOTP, HOTP, and Steam (otpauth://steam/... or ?encoder=steam).
 */

import type { OtpAlgorithm, OtpEntryInput, OtpType } from '../models/OtpModels';
import { isValidBase32, normalizeBase32 } from '../crypto/Encoding';
import { resolveBrandVisual } from '../models/BrandIcons';

function safeDecodeURIComponent(value: string): string {
  try {
    return decodeURIComponent(value.replace(/\+/g, '%20'));
  } catch {
    return value;
  }
}

function parseQueryParams(queryString: string): Map<string, string> {
  const map = new Map<string, string>();
  if (!queryString) {
    return map;
  }
  const pairs = queryString.split('&');
  for (let i = 0; i < pairs.length; i++) {
    const pair = pairs[i];
    if (!pair) {
      continue;
    }
    const eqIdx = pair.indexOf('=');
    if (eqIdx < 0) {
      map.set(safeDecodeURIComponent(pair).toLowerCase(), '');
    } else {
      const k = safeDecodeURIComponent(pair.slice(0, eqIdx)).toLowerCase();
      const v = safeDecodeURIComponent(pair.slice(eqIdx + 1));
      map.set(k, v);
    }
  }
  return map;
}

function parseAlgorithm(raw: string | undefined): OtpAlgorithm {
  const upper = (raw || 'SHA1').toUpperCase().replace('-', '');
  if (upper === 'SHA256') {
    return 'SHA256';
  }
  if (upper === 'SHA512') {
    return 'SHA512';
  }
  return 'SHA1';
}

export function parseOtpAuthUri(rawUri: string): OtpEntryInput {
  const uri = rawUri.trim();
  if (!uri.toLowerCase().startsWith('otpauth://')) {
    throw new Error('URI must start with otpauth://');
  }

  const withoutScheme = uri.slice('otpauth://'.length);
  const slashIdx = withoutScheme.indexOf('/');
  if (slashIdx < 0) {
    throw new Error('Invalid otpauth URI: missing label path');
  }

  const rawType = withoutScheme.slice(0, slashIdx).toLowerCase();
  const rest = withoutScheme.slice(slashIdx + 1);
  const qIdx = rest.indexOf('?');

  const rawLabel = qIdx >= 0 ? rest.slice(0, qIdx) : rest;
  const queryString = qIdx >= 0 ? rest.slice(qIdx + 1) : '';
  const params = parseQueryParams(queryString);

  const rawSecret = params.get('secret') || '';
  const normalizedSecret = normalizeBase32(rawSecret);
  if (!isValidBase32(normalizedSecret)) {
    throw new Error('Invalid or missing Base32 secret in otpauth URI');
  }

  const encoder = (params.get('encoder') || '').toLowerCase();
  let type: OtpType;
  if (rawType === 'steam' || encoder === 'steam') {
    type = 'STEAM';
  } else if (rawType === 'hotp') {
    type = 'HOTP';
  } else if (rawType === 'totp') {
    type = 'TOTP';
  } else {
    throw new Error(`Unsupported OTP type: ${rawType}`);
  }

  const decodedLabel = safeDecodeURIComponent(rawLabel);
  let labelIssuer = '';
  let accountName = decodedLabel;

  const colonIdx = decodedLabel.indexOf(':');
  if (colonIdx >= 0) {
    labelIssuer = decodedLabel.slice(0, colonIdx).trim();
    accountName = decodedLabel.slice(colonIdx + 1).trim();
  }

  const paramIssuer = (params.get('issuer') || '').trim();
  const issuer = paramIssuer || labelIssuer;

  const algorithm = parseAlgorithm(params.get('algorithm'));

  let digits = type === 'STEAM' ? 5 : 6;
  const rawDigits = params.get('digits');
  if (rawDigits) {
    const parsedDigits = parseInt(rawDigits, 10);
    if (!Number.isNaN(parsedDigits) && parsedDigits >= 4 && parsedDigits <= 10) {
      digits = parsedDigits;
    }
  }

  let period = 30;
  const rawPeriod = params.get('period');
  if (rawPeriod) {
    const parsedPeriod = parseInt(rawPeriod, 10);
    if (!Number.isNaN(parsedPeriod) && parsedPeriod > 0) {
      period = parsedPeriod;
    }
  }

  let counter = 0;
  const rawCounter = params.get('counter');
  if (rawCounter) {
    const parsedCounter = parseInt(rawCounter, 10);
    if (!Number.isNaN(parsedCounter) && parsedCounter >= 0) {
      counter = parsedCounter;
    }
  }

  const visual = resolveBrandVisual(issuer, accountName);

  return {
    type,
    issuer,
    accountName,
    secret: normalizedSecret,
    algorithm,
    digits,
    period,
    counter,
    groupName: '默认分组',
    note: '',
    iconKey: visual.iconKey
  };
}

export function buildOtpAuthUri(entry: OtpEntryInput): string {
  const typeSegment = entry.type === 'HOTP' ? 'hotp' : 'totp';
  const cleanIssuer = entry.issuer.trim();
  const cleanAccount = entry.accountName.trim();

  let label: string;
  if (cleanIssuer && cleanAccount) {
    label = `${encodeURIComponent(cleanIssuer)}:${encodeURIComponent(cleanAccount)}`;
  } else if (cleanIssuer) {
    label = encodeURIComponent(cleanIssuer);
  } else {
    label = encodeURIComponent(cleanAccount || 'Account');
  }

  const params: string[] = [];
  params.push(`secret=${encodeURIComponent(normalizeBase32(entry.secret))}`);
  if (cleanIssuer) {
    params.push(`issuer=${encodeURIComponent(cleanIssuer)}`);
  }
  if (entry.algorithm !== 'SHA1') {
    params.push(`algorithm=${entry.algorithm}`);
  }
  if (entry.type === 'STEAM') {
    params.push('digits=5');
    params.push('encoder=steam');
  } else {
    if (entry.digits !== 6) {
      params.push(`digits=${entry.digits}`);
    }
    if (entry.type === 'HOTP') {
      params.push(`counter=${entry.counter}`);
    } else if (entry.period !== 30) {
      params.push(`period=${entry.period}`);
    }
  }

  return `otpauth://${typeSegment}/${label}?${params.join('&')}`;
}
