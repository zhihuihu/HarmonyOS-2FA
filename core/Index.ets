// Public API surface of @zerokey/core HAR module

export type {
  OtpType,
  OtpAlgorithm,
  OtpEntryInput,
  OtpAccount,
  OtpCodeSnapshot,
  ImportSourceFormat,
  ImportParseResult,
  DedupStatus,
  ConflictResolution,
  ImportPreviewItem,
  ImportDiffSummary
} from './src/main/ets/models/OtpModels';
export { createDefaultEntry } from './src/main/ets/models/OtpModels';

export type { BrandVisual } from './src/main/ets/models/BrandIcons';
export { resolveBrandVisual } from './src/main/ets/models/BrandIcons';

export {
  utf8ToBytes,
  bytesToUtf8,
  normalizeBase32,
  isValidBase32,
  base32Decode,
  base32Encode,
  base64Encode,
  base64Decode,
  base64UrlEncode,
  hexEncode,
  hexDecode,
  concatBytes
} from './src/main/ets/crypto/Encoding';

export { sha1, sha256, sha512, hmac, pbkdf2Sha256Sync } from './src/main/ets/crypto/PureHash';
export { scryptSync } from './src/main/ets/crypto/Scrypt';
export type { AesGcmCipherResult, CryptoProvider } from './src/main/ets/crypto/CryptoProvider';
export {
  generateHotpFromBytes,
  generateSteamCodeFromBytes,
  formatOtpCode,
  generateOtpSnapshot
} from './src/main/ets/crypto/OtpGenerator';

export { parseOtpAuthUri, buildOtpAuthUri } from './src/main/ets/protocol/OtpAuthUri';
export type {
  GoogleMigrationChunk,
  GoogleMigrationExportResult,
  BatchScanProgress
} from './src/main/ets/protocol/GoogleMigration';
export {
  decodeGoogleMigrationUri,
  encodeGoogleMigrationUris,
  GoogleMigrationBatchCollector
} from './src/main/ets/protocol/GoogleMigration';

export {
  ZEROKEY_BACKUP_BEGIN,
  ZEROKEY_BACKUP_END,
  isZeroKeyEncryptedBackup,
  exportEncryptedTextBackup,
  importEncryptedTextBackup
} from './src/main/ets/migration/EncryptedTextBackup';
export { exportPlainTextBackup } from './src/main/ets/migration/ZeroKeyBackupPayload';

export { exportUriListText, parseUriListText } from './src/main/ets/migration/UriListAdapter';
export { isAegisJson, parseAegisJson, exportAegisPlainJson } from './src/main/ets/migration/AegisAdapter';
export { isTwoFasJson, parseTwoFasJson } from './src/main/ets/migration/TwoFasAdapter';
export { isBitwardenJson, parseBitwardenJson, parseBitwardenCsv } from './src/main/ets/migration/BitwardenAdapter';
export { parseOnePasswordCsv } from './src/main/ets/migration/OnePasswordAdapter';
export { parseGenericJson } from './src/main/ets/migration/GenericJsonAdapter';
export { autoImportText } from './src/main/ets/migration/AutoImporter';
export type { AppliedImportPlan } from './src/main/ets/migration/Deduplicator';
export {
  buildSecretFingerprint,
  diffImportEntries,
  buildImportApplyPlan
} from './src/main/ets/migration/Deduplicator';

export type {
  CloudSyncEncMode,
  DeletedTombstone,
  CloudVaultSnapshot,
  CloudPayloadDecodeStatus,
  CloudPayloadDecodeResult
} from './src/main/ets/sync/VaultSyncPayload';
export {
  CLOUD_SYNC_SCHEMA_VERSION,
  CLOUD_VAULT_ID,
  MIN_CLOUD_SYNC_PASSPHRASE_LENGTH,
  inspectCloudPayloadMode,
  encodeCloudVaultPayload,
  decodeCloudVaultPayload
} from './src/main/ets/sync/VaultSyncPayload';

export type { VaultMergeResult } from './src/main/ets/sync/VaultSyncMerger';
export { mergeCloudVaultSnapshots } from './src/main/ets/sync/VaultSyncMerger';
