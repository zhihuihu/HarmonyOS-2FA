import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { bytesToUtf8, utf8ToBytes } from '@zerokey/core';

/**
 * Clipboard copy (with concurrency-safe monotonic auto-clear) and system File Picker service.
 */
export class TransferService {
  private clearTimerId: number = -1;
  private writeSeq: number = 0;

  async copyText(text: string, autoClearSeconds: number = 0): Promise<boolean> {
    const mySeq = ++this.writeSeq;
    try {
      const sysPasteboard = pasteboard.getSystemPasteboard();
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await sysPasteboard.setData(data);
      let changeCountAfterWrite = -1;
      try {
        changeCountAfterWrite = sysPasteboard.getChangeCount();
      } catch {
        changeCountAfterWrite = -1;
      }

      if (this.clearTimerId !== -1) {
        clearTimeout(this.clearTimerId);
        this.clearTimerId = -1;
      }

      if (autoClearSeconds > 0) {
        this.clearTimerId = setTimeout(async () => {
          if (this.writeSeq !== mySeq) {
            return;
          }
          try {
            if (changeCountAfterWrite >= 0) {
              if (sysPasteboard.getChangeCount() === changeCountAfterWrite) {
                await sysPasteboard.clearData();
              }
              return;
            }
            const current = await sysPasteboard.getData();
            if (current.getPrimaryText() === text) {
              await sysPasteboard.clearData();
            }
          } catch {
            // Ignore clipboard access restriction in background
          }
        }, autoClearSeconds * 1000);
      }
      return true;
    } catch {
      return false;
    }
  }

  async readClipboardText(): Promise<string> {
    try {
      const sysPasteboard = pasteboard.getSystemPasteboard();
      const data = await sysPasteboard.getData();
      return data.getPrimaryText() || '';
    } catch {
      return '';
    }
  }

  async pickAndReadTextFile(context: common.UIAbilityContext): Promise<string | null> {
    const docPicker = new picker.DocumentViewPicker(context);
    const selectOpts = new picker.DocumentSelectOptions();
    selectOpts.maxSelectNumber = 1;
    selectOpts.fileSuffixFilters = ['.txt', '.json', '.2fas', '.csv', '.zkbak'];

    const uris = await docPicker.select(selectOpts);
    if (!uris || uris.length === 0) {
      return null;
    }

    const file: fileIo.File = await fileIo.open(uris[0], fileIo.OpenMode.READ_ONLY);
    try {
      const stat: fileIo.Stat = await fileIo.stat(file.fd);
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      await fileIo.read(file.fd, buffer);
      return bytesToUtf8(new Uint8Array(buffer));
    } finally {
      await fileIo.close(file);
    }
  }

  async saveTextFile(
    context: common.UIAbilityContext,
    suggestedFileName: string,
    content: string
  ): Promise<boolean> {
    const docPicker = new picker.DocumentViewPicker(context);
    const saveOpts = new picker.DocumentSaveOptions();
    saveOpts.newFileNames = [suggestedFileName];

    const uris = await docPicker.save(saveOpts);
    if (!uris || uris.length === 0) {
      return false;
    }

    const file = fileIo.openSync(uris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    try {
      const bytes = utf8ToBytes(content);
      fileIo.writeSync(file.fd, bytes.buffer);
      return true;
    } finally {
      fileIo.closeSync(file);
    }
  }
}
