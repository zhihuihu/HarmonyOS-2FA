/**
 * Google Authenticator Migration Protocol (otpauth-migration://offline?data=...)
 * Full Protobuf encoder, decoder, and multi-QR batch collector.
 *
 * Schema:
 * message MigrationPayload {
 *   repeated OtpParameters otp_parameters = 1;
 *   int32 version = 2;
 *   int32 batch_size = 3;
 *   int32 batch_index = 4;
 *   int32 batch_id = 5;
 * }
 * message OtpParameters {
 *   bytes secret = 1;
 *   string name = 2;
 *   string issuer = 3;
 *   Algorithm algorithm = 4;   // 1=SHA1, 2=SHA256, 3=SHA512, 4=MD5
 *   DigitCount digits = 5;     // 1=SIX, 2=EIGHT
 *   OtpType type = 6;          // 1=HOTP, 2=TOTP
 *   int64 counter = 7;
 * }
 */

import type { OtpAlgorithm, OtpEntryInput, OtpType } from '../models/OtpModels';
import { base32Decode, base32Encode, base64Decode, base64Encode } from '../crypto/Encoding';
import { resolveBrandVisual } from '../models/BrandIcons';
import { ProtoReader, ProtoWriter, WIRE_LENGTH_DELIMITED, WIRE_VARINT } from './ProtobufWire';

export interface GoogleMigrationChunk {
  entries: OtpEntryInput[];
  version: number;
  batchSize: number;
  batchIndex: number;
  batchId: number;
  warnings: string[];
}

function decodeAlgorithmEnum(val: number): OtpAlgorithm {
  if (val === 2) {
    return 'SHA256';
  }
  if (val === 3) {
    return 'SHA512';
  }
  return 'SHA1';
}

function encodeAlgorithmEnum(alg: OtpAlgorithm): number {
  if (alg === 'SHA256') {
    return 2;
  }
  if (alg === 'SHA512') {
    return 3;
  }
  return 1;
}

function decodeDigitsEnum(val: number): number {
  if (val === 2) {
    return 8;
  }
  return 6;
}

function encodeDigitsEnum(digits: number): number {
  return digits === 8 ? 2 : 1;
}

function decodeTypeEnum(val: number): OtpType {
  if (val === 1) {
    return 'HOTP';
  }
  return 'TOTP';
}

function encodeTypeEnum(type: OtpType): number {
  return type === 'HOTP' ? 1 : 2;
}

function parseOtpParameters(bytes: Uint8Array): OtpEntryInput {
  const reader = new ProtoReader(bytes);
  let secretBytes = new Uint8Array(0);
  let rawName = '';
  let issuer = '';
  let algorithm: OtpAlgorithm = 'SHA1';
  let digits = 6;
  let type: OtpType = 'TOTP';
  let counter = 0;

  while (reader.hasMore()) {
    const tag = reader.readTag();
    if (tag.fieldNumber === 1 && tag.wireType === WIRE_LENGTH_DELIMITED) {
      secretBytes = reader.readBytes();
    } else if (tag.fieldNumber === 2 && tag.wireType === WIRE_LENGTH_DELIMITED) {
      rawName = reader.readString();
    } else if (tag.fieldNumber === 3 && tag.wireType === WIRE_LENGTH_DELIMITED) {
      issuer = reader.readString();
    } else if (tag.fieldNumber === 4 && tag.wireType === WIRE_VARINT) {
      algorithm = decodeAlgorithmEnum(reader.readVarint());
    } else if (tag.fieldNumber === 5 && tag.wireType === WIRE_VARINT) {
      digits = decodeDigitsEnum(reader.readVarint());
    } else if (tag.fieldNumber === 6 && tag.wireType === WIRE_VARINT) {
      type = decodeTypeEnum(reader.readVarint());
    } else if (tag.fieldNumber === 7 && tag.wireType === WIRE_VARINT) {
      counter = reader.readVarint();
    } else {
      reader.skipField(tag.wireType);
    }
  }

  let accountName = rawName.trim();
  let resolvedIssuer = issuer.trim();
  const colonIdx = accountName.indexOf(':');
  if (colonIdx >= 0) {
    const prefix = accountName.slice(0, colonIdx).trim();
    const suffix = accountName.slice(colonIdx + 1).trim();
    if (!resolvedIssuer) {
      resolvedIssuer = prefix;
    }
    if (suffix) {
      accountName = suffix;
    }
  }

  const secret = base32Encode(secretBytes, false);
  const visual = resolveBrandVisual(resolvedIssuer, accountName);

  return {
    type,
    issuer: resolvedIssuer,
    accountName,
    secret,
    algorithm,
    digits,
    period: 30,
    counter,
    groupName: '默认分组',
    note: '',
    iconKey: visual.iconKey
  };
}

function encodeOtpParameters(entry: OtpEntryInput): Uint8Array {
  const writer = new ProtoWriter();
  const secretBytes = base32Decode(entry.secret);
  writer.writeBytesField(1, secretBytes);

  const label = entry.issuer && entry.accountName
    ? `${entry.issuer}:${entry.accountName}`
    : (entry.accountName || entry.issuer);

  if (label) {
    writer.writeStringField(2, label);
  }
  if (entry.issuer) {
    writer.writeStringField(3, entry.issuer);
  }
  writer.writeVarintField(4, encodeAlgorithmEnum(entry.algorithm));
  writer.writeVarintField(5, encodeDigitsEnum(entry.digits));
  writer.writeVarintField(6, encodeTypeEnum(entry.type));
  if (entry.type === 'HOTP' && entry.counter > 0) {
    writer.writeVarintField(7, entry.counter);
  }
  return writer.toBytes();
}

export function decodeGoogleMigrationUri(rawUri: string): GoogleMigrationChunk {
  const uri = rawUri.trim();
  if (!uri.toLowerCase().startsWith('otpauth-migration://')) {
    throw new Error('URI must start with otpauth-migration://');
  }

  const qIdx = uri.indexOf('?');
  if (qIdx < 0) {
    throw new Error('Missing query string in otpauth-migration URI');
  }

  const query = uri.slice(qIdx + 1);
  let dataParam = '';
  const parts = query.split('&');
  for (let i = 0; i < parts.length; i++) {
    const eq = parts[i].indexOf('=');
    if (eq >= 0 && parts[i].slice(0, eq).toLowerCase() === 'data') {
      dataParam = decodeURIComponent(parts[i].slice(eq + 1));
      break;
    }
  }
  if (!dataParam) {
    throw new Error('Missing data parameter in otpauth-migration URI');
  }

  const payloadBytes = base64Decode(dataParam);
  const reader = new ProtoReader(payloadBytes);

  const entries: OtpEntryInput[] = [];
  const warnings: string[] = [];
  let version = 1;
  let batchSize = 1;
  let batchIndex = 0;
  let batchId = 0;

  while (reader.hasMore()) {
    const tag = reader.readTag();
    if (tag.fieldNumber === 1 && tag.wireType === WIRE_LENGTH_DELIMITED) {
      try {
        const entry = parseOtpParameters(reader.readBytes());
        if (entry.secret.length > 0) {
          entries.push(entry);
        } else {
          warnings.push(`跳过空密钥条目: ${entry.issuer || entry.accountName}`);
        }
      } catch (err) {
        warnings.push(`跳过损坏的 Google 迁移条目: ${(err as Error).message}`);
      }
    } else if (tag.fieldNumber === 2 && tag.wireType === WIRE_VARINT) {
      version = reader.readVarint();
    } else if (tag.fieldNumber === 3 && tag.wireType === WIRE_VARINT) {
      batchSize = reader.readVarint();
    } else if (tag.fieldNumber === 4 && tag.wireType === WIRE_VARINT) {
      batchIndex = reader.readVarint();
    } else if (tag.fieldNumber === 5 && tag.wireType === WIRE_VARINT) {
      batchId = reader.readVarint();
    } else {
      reader.skipField(tag.wireType);
    }
  }

  if (batchSize <= 0) {
    batchSize = 1;
  }

  return {
    entries,
    version,
    batchSize,
    batchIndex,
    batchId,
    warnings
  };
}

export interface GoogleMigrationExportResult {
  uris: string[];
  skippedWarnings: string[];
}

function buildMigrationUri(
  slice: OtpEntryInput[],
  totalChunks: number,
  chunkIndex: number,
  batchId: number
): string {
  const writer = new ProtoWriter();
  for (let j = 0; j < slice.length; j++) {
    writer.writeBytesField(1, encodeOtpParameters(slice[j]));
  }
  writer.writeVarintField(2, 1);
  writer.writeVarintField(3, totalChunks);
  writer.writeVarintField(4, chunkIndex);
  writer.writeVarintField(5, batchId);

  const encodedData = encodeURIComponent(base64Encode(writer.toBytes()));
  return `otpauth-migration://offline?data=${encodedData}`;
}

/**
 * Encodes accounts into 1 or more otpauth-migration:// URIs (default 10 accounts per QR code).
 * When maxUriLength > 0, dynamically splits chunks so each QR URI stays within maxUriLength
 * (keeping QR codes sparse and within ScanKit's 512-character text limit).
 */
export function encodeGoogleMigrationUris(
  entries: OtpEntryInput[],
  chunkSize: number = 10,
  batchId: number = Math.floor(Date.now() % 0x7FFFFFFF),
  maxUriLength: number = 0
): GoogleMigrationExportResult {
  const safeChunkSize = Math.max(1, Math.min(20, chunkSize));
  const exportable: OtpEntryInput[] = [];
  const skippedWarnings: string[] = [];

  for (let i = 0; i < entries.length; i++) {
    const e = entries[i];
    if (e.type === 'STEAM') {
      skippedWarnings.push(`Google Authenticator 不支持 Steam 令牌，已跳过: ${e.issuer || e.accountName}`);
      continue;
    }
    if (e.period !== 30 && e.type === 'TOTP') {
      skippedWarnings.push(`Google 迁移协议固定 30 秒周期，${e.issuer || e.accountName} (${e.period}s) 可能不兼容`);
    }
    exportable.push(e);
  }

  if (exportable.length === 0) {
    return { uris: [], skippedWarnings };
  }

  const chunks: OtpEntryInput[][] = [];
  if (maxUriLength > 0) {
    let current: OtpEntryInput[] = [];
    for (let i = 0; i < exportable.length; i++) {
      const candidate = current.concat([exportable[i]]);
      const probeLen = buildMigrationUri(candidate, 99, 99, batchId).length;
      if (current.length > 0 && (candidate.length > safeChunkSize || probeLen > maxUriLength)) {
        chunks.push(current);
        current = [exportable[i]];
      } else {
        current = candidate;
      }
    }
    if (current.length > 0) {
      chunks.push(current);
    }
  } else {
    const total = Math.ceil(exportable.length / safeChunkSize);
    for (let idx = 0; idx < total; idx++) {
      chunks.push(exportable.slice(idx * safeChunkSize, (idx + 1) * safeChunkSize));
    }
  }

  const totalChunks = chunks.length;
  const uris: string[] = [];
  for (let idx = 0; idx < totalChunks; idx++) {
    uris.push(buildMigrationUri(chunks[idx], totalChunks, idx, batchId));
  }

  return { uris, skippedWarnings };
}

export interface BatchScanProgress {
  batchId: number;
  batchSize: number;
  scannedCount: number;
  isComplete: boolean;
  isDuplicateChunk: boolean;
  scannedIndices: number[];
}

/**
 * Stateful collector used during continuous QR scanning of multi-QR Google Authenticator exports.
 */
export class GoogleMigrationBatchCollector {
  private batchId: number | null = null;
  private batchSize: number = 0;
  private chunks: Map<number, GoogleMigrationChunk> = new Map<number, GoogleMigrationChunk>();

  reset(): void {
    this.batchId = null;
    this.batchSize = 0;
    this.chunks.clear();
  }

  addUri(rawUri: string): BatchScanProgress {
    const chunk = decodeGoogleMigrationUri(rawUri);
    if (this.batchId !== null && this.batchId !== chunk.batchId) {
      // Started scanning a different export batch
      this.reset();
    }
    this.batchId = chunk.batchId;
    this.batchSize = chunk.batchSize;

    const isDuplicateChunk = this.chunks.has(chunk.batchIndex);
    if (!isDuplicateChunk) {
      this.chunks.set(chunk.batchIndex, chunk);
    }

    const indices: number[] = [];
    this.chunks.forEach((_val: GoogleMigrationChunk, key: number) => {
      indices.push(key);
    });
    indices.sort((a: number, b: number) => a - b);

    return {
      batchId: this.batchId,
      batchSize: this.batchSize,
      scannedCount: this.chunks.size,
      isComplete: this.chunks.size >= this.batchSize,
      isDuplicateChunk,
      scannedIndices: indices
    };
  }

  getAllEntries(): OtpEntryInput[] {
    const indices: number[] = [];
    this.chunks.forEach((_val: GoogleMigrationChunk, key: number) => {
      indices.push(key);
    });
    indices.sort((a: number, b: number) => a - b);

    const out: OtpEntryInput[] = [];
    for (let i = 0; i < indices.length; i++) {
      const chunk = this.chunks.get(indices[i]);
      if (chunk) {
        for (let j = 0; j < chunk.entries.length; j++) {
          out.push(chunk.entries[j]);
        }
      }
    }
    return out;
  }
}
