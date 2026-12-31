import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { VaultStore } from '../services/VaultStore';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;

  onCreate(_want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    const isDark = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate<boolean>('isDarkMode', isDark);
    AppStorage.setOrCreate<string>('uiStyle', 'classic');
    AppStorage.setOrCreate<number>('safeTopVp', 38);
    AppStorage.setOrCreate<number>('safeBottomVp', 24);
    VaultStore.getInstance().init(this.context);
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const isDark = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate<boolean>('isDarkMode', isDark);
    this.applySystemBarTheme(isDark);
  }

  private applySystemBarTheme(isDark: boolean): void {
    if (!this.mainWindow) {
      return;
    }
    try {
      this.mainWindow.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        navigationBarColor: '#00000000',
        statusBarContentColor: isDark ? '#FFFFFF' : '#18181B',
        navigationBarContentColor: isDark ? '#FFFFFF' : '#18181B'
      });
    } catch {
      // Ignore if device restricts bar properties
    }
  }

  private syncAvoidAreas(win: window.Window): void {
    try {
      const uiCtx = win.getUIContext();
      const sysArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const topVp = uiCtx.px2vp(sysArea.topRect.height);
      const bottomVp = uiCtx.px2vp(navArea.bottomRect.height);
      AppStorage.setOrCreate<number>('safeTopVp', topVp > 0 ? topVp : 38);
      AppStorage.setOrCreate<number>('safeBottomVp', bottomVp > 0 ? bottomVp : 20);
    } catch {
      // Keep fallback safe area defaults
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.getMainWindow().then((win: window.Window) => {
      this.mainWindow = win;
      VaultStore.getInstance().attachMainWindow(win);

      // Enable true HarmonyOS edge-to-edge immersive layout
      win.setWindowLayoutFullScreen(true).then(() => {
        this.syncAvoidAreas(win);
      }).catch(() => {});

      const isDark = AppStorage.get<boolean>('isDarkMode') || false;
      this.applySystemBarTheme(isDark);

      try {
        win.on('avoidAreaChange', () => {
          this.syncAvoidAreas(win);
        });
      } catch {
        // Ignore if unsupported
      }
    });

    windowStage.loadContent('pages/Index', (err) => {
      if (err && err.code) {
        return;
      }
      if (this.mainWindow) {
        this.syncAvoidAreas(this.mainWindow);
      }
    });
  }

  onForeground(): void {
    VaultStore.getInstance().onEnterForeground();
    const isDark = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate<boolean>('isDarkMode', isDark);
    this.applySystemBarTheme(isDark);
  }

  onBackground(): void {
    VaultStore.getInstance().onEnterBackground();
  }
}
