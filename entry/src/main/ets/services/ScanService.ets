import { detectBarcode, generateBarcode, scanBarcode, scanCore } from '@kit.ScanKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { common } from '@kit.AbilityKit';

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
   */
  async createQrPixelMap(content: string, sizePx: number = 640): Promise<image.PixelMap> {
    const options: generateBarcode.CreateOptions = {
      scanType: scanCore.ScanType.QR_CODE,
      height: sizePx,
      width: sizePx,
      margin: 2
    };
    return generateBarcode.createBarcode(content, options);
  }
}
