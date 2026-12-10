/**
 * 主题管理器 - 统一管理应用主题
 * 与 resources/base/element/color.json 和 resources/dark/element/color.json 保持单一语义色板契约
 * 遵循 Cloud Design 中性灰视觉系统与 WCAG 2.2 AA 对比度标准
 */

export enum ThemeMode {
  LIGHT = 'light',
  DARK = 'dark',
  AUTO = 'auto'
}

export interface AppTheme {
  // 背景与表面色
  startWindowBackground: string
  titlebarBackground: string
  backgroundColor: string
  surfaceColor: string
  cardColor: string
  sidebarBackground: string
  surfaceElevated: string
  sidebarItemSelected: string

  // 文本色
  primaryTextColor: string
  secondaryTextColor: string
  tertiaryTextColor: string

  // 强调与主控色（填充与前景分离）
  accentTextColor: string
  accentFillColor: string
  accentFillPressedColor: string
  onAccentTextColor: string
  onSemanticTextColor: string
  brandColor: string
  brandColorPressed: string
  brandColorDisabled: string

  // 语义操作按钮填充色
  actionSuccess: string
  actionWarning: string
  actionDanger: string

  // 语义状态色
  successColor: string
  warningColor: string
  errorColor: string
  statusRunning: string
  statusWarning: string
  statusFailed: string
  statusStopped: string
  statusInfo: string
  statusBadgeBg: string
  statusDangerBg: string

  // 深色表面状态色（控制台 / VNC / 深色卡片）
  statusRunningOnDark: string
  statusWarningOnDark: string
  statusFailedOnDark: string
  statusStoppedOnDark: string
  statusInfoOnDark: string

  // 控制台与 VNC 专用色
  consoleBackground: string
  consoleSurface: string
  consoleInputBg: string
  consoleText: string
  consolePlaceholder: string
  vncBackground: string
  vncChromeBg: string
  vncWaitingText: string

  // 虚拟键盘修饰键锁定色
  modifierCtrl: string
  modifierAlt: string
  modifierShift: string
  modifierWin: string
  modifierAi: string

  // 分割线、边框与阴影
  dividerColor: string
  borderColor: string
  shadowColor: string
}

// 浅色主题（与 resources/base/element/color.json 完全一致）
export const LightTheme: AppTheme = {
  startWindowBackground: '#FFFFFF',
  titlebarBackground: '#E8E8EB',
  backgroundColor: '#F5F5F7',
  surfaceColor: '#FFFFFF',
  cardColor: '#FFFFFF',
  sidebarBackground: '#F0F0F2',
  surfaceElevated: '#F7F7F8',
  sidebarItemSelected: '#E6E6EA',

  primaryTextColor: '#111113',
  secondaryTextColor: '#525257',
  tertiaryTextColor: '#5C5C61',

  accentTextColor: '#1C1C20',
  accentFillColor: '#222226',
  accentFillPressedColor: '#36363C',
  onAccentTextColor: '#FFFFFF',
  onSemanticTextColor: '#FFFFFF',
  brandColor: '#222226',
  brandColorPressed: '#36363C',
  brandColorDisabled: '#5C5C61',

  actionSuccess: '#1E6B3A',
  actionWarning: '#8F4B00',
  actionDanger: '#A62626',

  successColor: '#1B6E3A',
  warningColor: '#8A4B00',
  errorColor: '#B42318',
  statusRunning: '#1B6E3A',
  statusWarning: '#8A4B00',
  statusFailed: '#B42318',
  statusStopped: '#525257',
  statusInfo: '#2D4F73',
  statusBadgeBg: '#F0F0F2',
  statusDangerBg: '#FCECEB',

  statusRunningOnDark: '#6BCB8B',
  statusWarningOnDark: '#E5A95C',
  statusFailedOnDark: '#F28B82',
  statusStoppedOnDark: '#B4B4BA',
  statusInfoOnDark: '#8AB4DC',

  consoleBackground: '#0D0D0F',
  consoleSurface: '#1C1C1E',
  consoleInputBg: '#162216',
  consoleText: '#7CE07C',
  consolePlaceholder: '#6EBD6E',
  vncBackground: '#000000',
  vncChromeBg: '#1A1A1C',
  vncWaitingText: '#B4B4BA',

  modifierCtrl: '#A62626',
  modifierAlt: '#186B66',
  modifierShift: '#1D5B73',
  modifierWin: '#3B4D61',
  modifierAi: '#5B4370',

  dividerColor: '#D1D1D6',
  borderColor: '#76767B',
  shadowColor: '#1A000000'
}

// 深色主题（与 resources/dark/element/color.json 完全一致）
export const DarkTheme: AppTheme = {
  startWindowBackground: '#0D0D0F',
  titlebarBackground: '#242426',
  backgroundColor: '#141416',
  surfaceColor: '#242426',
  cardColor: '#242426',
  sidebarBackground: '#1C1C1E',
  surfaceElevated: '#2C2C2E',
  sidebarItemSelected: '#343438',

  primaryTextColor: '#F5F5F7',
  secondaryTextColor: '#B4B4BA',
  tertiaryTextColor: '#A2A2A8',

  accentTextColor: '#F0F0F4',
  accentFillColor: '#E8E8EC',
  accentFillPressedColor: '#D0D0D6',
  onAccentTextColor: '#111113',
  onSemanticTextColor: '#FFFFFF',
  brandColor: '#E8E8EC',
  brandColorPressed: '#D0D0D6',
  brandColorDisabled: '#A2A2A8',

  actionSuccess: '#1E6B3A',
  actionWarning: '#8F4B00',
  actionDanger: '#A62626',

  successColor: '#6BCB8B',
  warningColor: '#E5A95C',
  errorColor: '#F28B82',
  statusRunning: '#6BCB8B',
  statusWarning: '#E5A95C',
  statusFailed: '#F28B82',
  statusStopped: '#B4B4BA',
  statusInfo: '#8AB4DC',
  statusBadgeBg: '#2C2C2E',
  statusDangerBg: '#3A1F20',

  statusRunningOnDark: '#6BCB8B',
  statusWarningOnDark: '#E5A95C',
  statusFailedOnDark: '#F28B82',
  statusStoppedOnDark: '#B4B4BA',
  statusInfoOnDark: '#8AB4DC',

  consoleBackground: '#0D0D0F',
  consoleSurface: '#1C1C1E',
  consoleInputBg: '#162216',
  consoleText: '#7CE07C',
  consolePlaceholder: '#6EBD6E',
  vncBackground: '#000000',
  vncChromeBg: '#1A1A1C',
  vncWaitingText: '#B4B4BA',

  modifierCtrl: '#A62626',
  modifierAlt: '#186B66',
  modifierShift: '#1D5B73',
  modifierWin: '#3B4D61',
  modifierAi: '#5B4370',

  dividerColor: '#38383C',
  borderColor: '#84848A',
  shadowColor: '#4D000000'
}

class ThemeManagerService {
  private static instance: ThemeManagerService
  private currentTheme: AppTheme = LightTheme
  private themeMode: ThemeMode = ThemeMode.AUTO
  private systemColorMode: number = 0 // 0: 浅色, 1: 深色
  private listeners: Array<(theme: AppTheme) => void> = []

  static getInstance(): ThemeManagerService {
    if (!ThemeManagerService.instance) {
      ThemeManagerService.instance = new ThemeManagerService()
    }
    return ThemeManagerService.instance
  }

  getCurrentTheme(): AppTheme {
    return this.currentTheme
  }

  getThemeMode(): ThemeMode {
    return this.themeMode
  }

  setThemeMode(mode: ThemeMode): void {
    this.themeMode = mode
    this.updateTheme()
  }

  private updateTheme(): void {
    let newTheme: AppTheme

    switch (this.themeMode) {
      case ThemeMode.LIGHT:
        newTheme = LightTheme
        break
      case ThemeMode.DARK:
        newTheme = DarkTheme
        break
      case ThemeMode.AUTO:
        newTheme = this.getSystemTheme()
        break
      default:
        newTheme = LightTheme
    }

    this.currentTheme = newTheme
    this.notifyListeners()
  }

  private getSystemTheme(): AppTheme {
    return this.systemColorMode === 1 ? DarkTheme : LightTheme
  }

  // 更新系统主题状态（由 EntryAbility 在启动与 onConfigurationUpdate 时调用）
  updateSystemColorMode(isDark: boolean): void {
    this.systemColorMode = isDark ? 1 : 0
    if (this.themeMode === ThemeMode.AUTO) {
      this.updateTheme()
    }
  }

  addThemeChangeListener(listener: (theme: AppTheme) => void): void {
    this.listeners.push(listener)
  }

  removeThemeChangeListener(listener: (theme: AppTheme) => void): void {
    const index = this.listeners.indexOf(listener)
    if (index > -1) {
      this.listeners.splice(index, 1)
    }
  }

  private notifyListeners(): void {
    this.listeners.forEach(listener => {
      listener(this.currentTheme)
    })
  }
}

export const ThemeManager: ThemeManagerService = ThemeManagerService.getInstance()
export default ThemeManager
