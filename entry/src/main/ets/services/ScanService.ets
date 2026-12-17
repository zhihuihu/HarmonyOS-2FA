import { detectBarcode, generateBarcode, scanBarcode, scanCore } from '@kit.ScanKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';

/**
 * Unified QR scanning, album image decoding, and QR image generation via HarmonyOS @kit.ScanKit.
 */
export class ScanService {
  /**
   * Launches the system ScanKit UI (zero extra CAMERA permission needed by host app).
   */
  async scanSingleQr(context: common.UIAbilityContext): Promise<string | null> {
    const options: scanBarcode.ScanOptions = {
      scanTypes: [scanCore.ScanType.QR_CODE],
      enableMultiMode: false,
      enableAlbum: true
    };
    try {
      const result = await scanBarcode.startScanForResult(context, options);
      return result.originalValue ? result.originalValue.trim() : null;
    } catch {
      return null;
    }
  }

  /**
   * Picks a QR screenshot from user's Photo Gallery and decodes all QR codes inside it.
   */
  async decodeQrFromAlbum(): Promise<string[]> {
    const picker = new photoAccessHelper.PhotoViewPicker();
    const selectOpts = new photoAccessHelper.PhotoSelectOptions();
    selectOpts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
    selectOpts.maxSelectNumber = 1;

    const selectResult = await picker.select(selectOpts);
    if (!selectResult.photoUris || selectResult.photoUris.length === 0) {
      return [];
    }

    const inputImage: detectBarcode.InputImage = {
      uri: selectResult.photoUris[0]
    };
    const options: scanBarcode.ScanOptions = {
      scanTypes: [scanCore.ScanType.QR_CODE],
      enableMultiMode: true,
      enableAlbum: false
    };

    const detected = await detectBarcode.decode(inputImage, options);
    const values: string[] = [];
    for (let i = 0; i < detected.length; i++) {
      const val = detected[i].originalValue;
      if (val && val.trim().length > 0) {
        values.push(val.trim());
      }
    }
    return values;
  }

  /**
   * Generates a crisp QR code PixelMap for exporting single otpauth:// or Google otpauth-migration:// URIs.
   * Uses ArrayBuffer overload when content exceeds ScanKit's 512-character text limit (supports up to 2048 bytes).
   */
  async createQrPixelMap(content: string, sizePx: number = 640): Promise<image.PixelMap> {
    const level = content.length > 700
      ? generateBarcode.ErrorCorrectionLevel.LEVEL_L
      : content.length > 300
        ? generateBarcode.ErrorCorrectionLevel.LEVEL_M
        : generateBarcode.ErrorCorrectionLevel.LEVEL_H;

    const options: generateBarcode.CreateOptions = {
      scanType: scanCore.ScanType.QR_CODE,
      height: sizePx,
      width: sizePx,
      margin: 2,
      level
    };

    if (content.length <= 500) {
      try {
        return await generateBarcode.createBarcode(content, options);
      } catch {
        // Fall through to byte-array encoding
      }
    }

    const encoder = util.TextEncoder.create('utf-8');
    const encoded = encoder.encodeInto(content);
    const buffer = encoded.buffer.slice(encoded.byteOffset, encoded.byteOffset + encoded.byteLength);
    const byteOptions: generateBarcode.CreateOptions = {
      scanType: scanCore.ScanType.QR_CODE,
      height: sizePx,
      width: sizePx,
      margin: 2,
      level: encoded.byteLength > 900
        ? generateBarcode.ErrorCorrectionLevel.LEVEL_L
        : generateBarcode.ErrorCorrectionLevel.LEVEL_M
    };
    return generateBarcode.createBarcode(buffer, byteOptions);
  }
}
