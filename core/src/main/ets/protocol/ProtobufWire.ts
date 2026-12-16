/**
 * Minimal zero-dependency Protocol Buffers wire-format reader & writer.
 * Implements wire types 0 (varint), 1 (64-bit), 2 (length-delimited), 5 (32-bit).
 */

import { bytesToUtf8, utf8ToBytes } from '../crypto/Encoding';

export const WIRE_VARINT = 0;
export const WIRE_FIXED64 = 1;
export const WIRE_LENGTH_DELIMITED = 2;
export const WIRE_FIXED32 = 5;

export interface ProtoTag {
  fieldNumber: number;
  wireType: number;
}

export class ProtoReader {
  private readonly data: Uint8Array;
  private pos: number = 0;

  constructor(data: Uint8Array) {
    this.data = data;
  }

  hasMore(): boolean {
    return this.pos < this.data.length;
  }

  readTag(): ProtoTag {
    const key = this.readVarint();
    return {
      fieldNumber: Math.floor(key / 8),
      wireType: key & 0x07
    };
  }

  readVarint(): number {
    let result = 0;
    let multiplier = 1;
    let count = 0;
    while (this.pos < this.data.length) {
      const b = this.data[this.pos++];
      result += (b & 0x7F) * multiplier;
      if ((b & 0x80) === 0) {
        return result;
      }
      multiplier *= 128;
      count++;
      if (count > 10) {
        throw new Error('Malformed protobuf varint');
      }
    }
    throw new Error('Unexpected end of protobuf stream');
  }

  readBytes(): Uint8Array {
    const len = this.readVarint();
    if (len < 0 || this.pos + len > this.data.length) {
      throw new Error('Protobuf length-delimited field out of bounds');
    }
    const slice = this.data.slice(this.pos, this.pos + len);
    this.pos += len;
    return slice;
  }

  readString(): string {
    return bytesToUtf8(this.readBytes());
  }

  skipField(wireType: number): void {
    if (wireType === WIRE_VARINT) {
      this.readVarint();
    } else if (wireType === WIRE_FIXED64) {
      this.pos += 8;
    } else if (wireType === WIRE_LENGTH_DELIMITED) {
      const len = this.readVarint();
      this.pos += len;
    } else if (wireType === WIRE_FIXED32) {
      this.pos += 4;
    } else {
      throw new Error(`Unsupported protobuf wire type: ${wireType}`);
    }
    if (this.pos > this.data.length) {
      throw new Error('Protobuf skip out of bounds');
    }
  }
}

export class ProtoWriter {
  private readonly buf: number[] = [];

  private writeVarintRaw(value: number): void {
    let v = Math.floor(value);
    if (v < 0) {
      // Encode negative int32 as 64-bit two's complement varint (low 32 bits unsigned)
      v = v >>> 0;
    }
    while (v >= 0x80) {
      this.buf.push((v & 0x7F) | 0x80);
      v = Math.floor(v / 128);
    }
    this.buf.push(v & 0x7F);
  }

  writeTag(fieldNumber: number, wireType: number): void {
    this.writeVarintRaw(fieldNumber * 8 + wireType);
  }

  writeVarintField(fieldNumber: number, value: number): void {
    this.writeTag(fieldNumber, WIRE_VARINT);
    this.writeVarintRaw(value);
  }

  writeBytesField(fieldNumber: number, bytes: Uint8Array): void {
    this.writeTag(fieldNumber, WIRE_LENGTH_DELIMITED);
    this.writeVarintRaw(bytes.length);
    for (let i = 0; i < bytes.length; i++) {
      this.buf.push(bytes[i]);
    }
  }

  writeStringField(fieldNumber: number, str: string): void {
    this.writeBytesField(fieldNumber, utf8ToBytes(str));
  }

  toBytes(): Uint8Array {
    return new Uint8Array(this.buf);
  }
}
