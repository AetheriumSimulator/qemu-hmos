/**
 * 虚拟按键Hub组件
 * 
 * 为触摸屏设备提供特殊按键支持，用于VNC远程桌面操作
 * 包含：修饰键（Ctrl/Alt/Shift/Win）、功能键（F1-F12）、常用组合键
 * 
 * 交互特性：
 * - 悬浮小球收起状态，点击展开
 * - 华为风格弹簧动画
 * - 下滑手势收起
 * - 展开时从底部弹出
 */

import { curves } from '@kit.ArkUI'
import { AccessibilityAnnouncer } from '../utils/AccessibilityAnnouncer'

// X11 Keysym 定义（显式列出所有字段，避免使用索引签名）
interface KeySymMap {
  // 修饰键
  Shift_L: number
  Shift_R: number
  Control_L: number
  Control_R: number
  Alt_L: number
  Alt_R: number
  Super_L: number
  Super_R: number

  // 功能键
  Escape: number
  Tab: number
  Return: number
  BackSpace: number
  Delete: number
  Insert: number
  Home: number
  End: number
  Page_Up: number
  Page_Down: number

  // 方向键
  Up: number
  Down: number
  Left: number
  Right: number

  // F1-F12
  F1: number
  F2: number
  F3: number
  F4: number
  F5: number
  F6: number
  F7: number
  F8: number
  F9: number
  F10: number
  F11: number
  F12: number

  // 常用字母
  a: number
  c: number
  v: number
  x: number
  z: number
  s: number
  f: number
  p: number
  w: number
  t: number
  n: number
  r: number

  // 特殊键
  Print: number
  Scroll_Lock: number
  Pause: number
  Num_Lock: number
  Caps_Lock: number
}

const KeySym: KeySymMap = {
  // 修饰键
  Shift_L: 0xFFE1,
  Shift_R: 0xFFE2,
  Control_L: 0xFFE3,
  Control_R: 0xFFE4,
  Alt_L: 0xFFE9,
  Alt_R: 0xFFEA,
  Super_L: 0xFFEB,      // Windows/鸿蒙键
  Super_R: 0xFFEC,
  
  // 功能键
  Escape: 0xFF1B,
  Tab: 0xFF09,
  Return: 0xFF0D,
  BackSpace: 0xFF08,
  Delete: 0xFFFF,
  Insert: 0xFF63,
  Home: 0xFF50,
  End: 0xFF57,
  Page_Up: 0xFF55,
  Page_Down: 0xFF56,
  
  // 方向键
  Up: 0xFF52,
  Down: 0xFF54,
  Left: 0xFF51,
  Right: 0xFF53,
  
  // F1-F12
  F1: 0xFFBE,
  F2: 0xFFBF,
  F3: 0xFFC0,
  F4: 0xFFC1,
  F5: 0xFFC2,
  F6: 0xFFC3,
  F7: 0xFFC4,
  F8: 0xFFC5,
  F9: 0xFFC6,
  F10: 0xFFC7,
  F11: 0xFFC8,
  F12: 0xFFC9,
  
  // 常用字母（用于组合键）
  a: 0x61,
  c: 0x63,
  v: 0x76,
  x: 0x78,
  z: 0x7A,
  s: 0x73,
  f: 0x66,
  p: 0x70,
  w: 0x77,
  t: 0x74,
  n: 0x6E,
  r: 0x72,
  
  // 特殊键
  Print: 0xFF61,        // Print Screen
  Scroll_Lock: 0xFF14,
  Pause: 0xFF13,
  Num_Lock: 0xFF7F,
  Caps_Lock: 0xFFE5,
}

// 按键配置接口
export interface VirtualKey {
  label: string
  accessibilityLabel: string
  icon?: Resource
  keysym: number
  isModifier?: boolean
  width?: number        // 按键宽度倍数，默认1
  color?: string
}

// 组合键配置
interface ComboKey {
  label: string
  icon?: Resource
  modifiers: number[]
  key: number
  description?: string
}

// 按键发送回调
export interface VirtualKeyHubCallbacks {
  onKeyDown?: (keysym: number) => void
  onKeyUp?: (keysym: number) => void
  onCombo?: (modifiers: number[], key: number) => void
}

export interface VirtualKeyHubMetadata {
  label: string
  accessibilityLabel: string
  keysym: number
  isModifier?: boolean
  color?: string
}

export const MODIFIER_KEY_METADATA: VirtualKeyHubMetadata[] = [
  { label: 'Ctrl', accessibilityLabel: '控制键 Ctrl', keysym: KeySym.Control_L, isModifier: true, color: '#B71C1C' },
  { label: 'Alt', accessibilityLabel: '替代键 Alt', keysym: KeySym.Alt_L, isModifier: true, color: '#00695C' },
  { label: 'Shift', accessibilityLabel: '上档键 Shift', keysym: KeySym.Shift_L, isModifier: true, color: '#02638A' },
  { label: '', accessibilityLabel: '鸿蒙或 Windows 键', keysym: KeySym.Super_L, isModifier: true, color: '#005A9E' },
  { label: '', accessibilityLabel: '小艺或 Copilot 键', keysym: KeySym.Super_R, isModifier: true, color: '#6A1B9A' },
]

export const NAV_KEY_METADATA: VirtualKeyHubMetadata[] = [
  { label: 'Tab', accessibilityLabel: '制表键 Tab', keysym: KeySym.Tab },
  { label: '⌫', accessibilityLabel: '退格键 BackSpace', keysym: KeySym.BackSpace },
  { label: 'Del', accessibilityLabel: '删除键 Delete', keysym: KeySym.Delete },
  { label: 'Ins', accessibilityLabel: '插入键 Insert', keysym: KeySym.Insert },
  { label: 'Home', accessibilityLabel: '行首键 Home', keysym: KeySym.Home },
  { label: 'End', accessibilityLabel: '行尾键 End', keysym: KeySym.End },
  { label: 'PgUp', accessibilityLabel: '上一页 Page Up', keysym: KeySym.Page_Up },
  { label: 'PgDn', accessibilityLabel: '下一页 Page Down', keysym: KeySym.Page_Down },
  { label: '↑', accessibilityLabel: '向上方向键', keysym: KeySym.Up },
  { label: '↓', accessibilityLabel: '向下方向键', keysym: KeySym.Down },
  { label: '←', accessibilityLabel: '向左方向键', keysym: KeySym.Left },
  { label: '→', accessibilityLabel: '向右方向键', keysym: KeySym.Right },
  { label: '⏎', accessibilityLabel: '回车键 Enter', keysym: KeySym.Return, color: '#1B7A43' },
]

/**
 * Pure modifier state controller for VirtualKeyHub (shared by UI and unit tests).
 */
export class VirtualKeyHubController {
  public ctrlLocked: boolean = false
  public altLocked: boolean = false
  public shiftLocked: boolean = false
  public winLocked: boolean = false
  public superRLocked: boolean = false

  private callbacks?: VirtualKeyHubCallbacks
  private announceFn?: (message: string) => void

  constructor(callbacks?: VirtualKeyHubCallbacks, announceFn?: (message: string) => void) {
    this.callbacks = callbacks
    this.announceFn = announceFn
  }

  public setCallbacks(callbacks?: VirtualKeyHubCallbacks): void {
    this.callbacks = callbacks
  }

  public hasAnyLockedModifier(): boolean {
    return this.ctrlLocked || this.altLocked || this.shiftLocked || this.winLocked || this.superRLocked
  }

  public isModifierLocked(keysym: number): boolean {
    switch (keysym) {
      case KeySym.Control_L: return this.ctrlLocked
      case KeySym.Alt_L: return this.altLocked
      case KeySym.Shift_L: return this.shiftLocked
      case KeySym.Super_L: return this.winLocked
      case KeySym.Super_R: return this.superRLocked
      default: return false
    }
  }

  public getModifierName(keysym: number): string {
    switch (keysym) {
      case KeySym.Control_L: return 'Ctrl 控制键'
      case KeySym.Alt_L: return 'Alt 替代键'
      case KeySym.Shift_L: return 'Shift 上档键'
      case KeySym.Super_L: return '鸿蒙或 Windows 键'
      case KeySym.Super_R: return '小艺或 Copilot 键'
      default: return '修饰键'
    }
  }

  public toggleModifier(keysym: number): boolean {
    if (this.isModifierLocked(keysym)) {
      this.unlockModifier(keysym)
      return false
    }
    this.lockModifier(keysym)
    return true
  }

  public lockModifier(keysym: number): void {
    const alreadyLocked = this.isModifierLocked(keysym)
    switch (keysym) {
      case KeySym.Control_L:
        this.ctrlLocked = true
        break
      case KeySym.Alt_L:
        this.altLocked = true
        break
      case KeySym.Shift_L:
        this.shiftLocked = true
        break
      case KeySym.Super_L:
        this.winLocked = true
        break
      case KeySym.Super_R:
        this.superRLocked = true
        break
      default:
        return
    }
    if (!alreadyLocked) {
      this.callbacks?.onKeyDown?.(keysym)
      this.announceFn?.(`${this.getModifierName(keysym)}已锁定`)
    }
  }

  public unlockModifier(keysym: number): void {
    if (!this.isModifierLocked(keysym)) {
      return
    }
    switch (keysym) {
      case KeySym.Control_L:
        this.ctrlLocked = false
        break
      case KeySym.Alt_L:
        this.altLocked = false
        break
      case KeySym.Shift_L:
        this.shiftLocked = false
        break
      case KeySym.Super_L:
        this.winLocked = false
        break
      case KeySym.Super_R:
        this.superRLocked = false
        break
      default:
        return
    }
    this.callbacks?.onKeyUp?.(keysym)
    this.announceFn?.(`${this.getModifierName(keysym)}已解锁`)
  }

  public sendKeyWithModifiers(keysym: number): void {
    const modifiers: number[] = []
    if (this.ctrlLocked) modifiers.push(KeySym.Control_L)
    if (this.altLocked) modifiers.push(KeySym.Alt_L)
    if (this.shiftLocked) modifiers.push(KeySym.Shift_L)
    if (this.winLocked) modifiers.push(KeySym.Super_L)
    if (this.superRLocked) modifiers.push(KeySym.Super_R)

    if (modifiers.length > 0) {
      this.callbacks?.onCombo?.(modifiers, keysym)
      this.ctrlLocked = false
      this.altLocked = false
      this.shiftLocked = false
      this.winLocked = false
      this.superRLocked = false

      modifiers.forEach((mod: number) => {
        this.callbacks?.onKeyUp?.(mod)
      })
      this.announceFn?.('组合键已发送，修饰键已自动解锁')
    } else {
      this.callbacks?.onKeyDown?.(keysym)
      setTimeout(() => {
        this.callbacks?.onKeyUp?.(keysym)
      }, 50)
    }
  }

  public resetModifiers(): void {
    const released: number[] = []
    if (this.ctrlLocked) {
      this.ctrlLocked = false
      released.push(KeySym.Control_L)
    }
    if (this.altLocked) {
      this.altLocked = false
      released.push(KeySym.Alt_L)
    }
    if (this.shiftLocked) {
      this.shiftLocked = false
      released.push(KeySym.Shift_L)
    }
    if (this.winLocked) {
      this.winLocked = false
      released.push(KeySym.Super_L)
    }
    if (this.superRLocked) {
      this.superRLocked = false
      released.push(KeySym.Super_R)
    }
    released.forEach((mod: number) => {
      this.callbacks?.onKeyUp?.(mod)
    })
    if (released.length > 0) {
      this.announceFn?.('已重置所有修饰键')
    }
  }
}

@Component
export struct VirtualKeyHub {
  // 回调函数
  callbacks?: VirtualKeyHubCallbacks
  
  // 内部状态
  @State isExpanded: boolean = false
  @State activeTab: number = 0  // 0: 修饰键, 1: 功能键, 2: 组合键, 3: 导航键
  
  // 修饰键状态（用于锁定）
  @State ctrlLocked: boolean = false
  @State altLocked: boolean = false
  @State shiftLocked: boolean = false
  @State winLocked: boolean = false
  @State superRLocked: boolean = false

  private announcer: AccessibilityAnnouncer = AccessibilityAnnouncer.getInstance()
  private modifierController: VirtualKeyHubController = new VirtualKeyHubController(
    undefined,
    (msg: string): void => {
      this.announcer.announceAssertive(msg)
    }
  )

  aboutToAppear(): void {
    this.modifierController.setCallbacks(this.callbacks)
  }

  private syncModifierState(): void {
    this.ctrlLocked = this.modifierController.ctrlLocked
    this.altLocked = this.modifierController.altLocked
    this.shiftLocked = this.modifierController.shiftLocked
    this.winLocked = this.modifierController.winLocked
    this.superRLocked = this.modifierController.superRLocked
  }
  
  // 修饰键定义（>=4.5:1 高对比度填充色）
  private modifierKeys: VirtualKey[] = [
    { label: 'Ctrl', accessibilityLabel: '控制键 Ctrl', keysym: KeySym.Control_L, isModifier: true, color: '#B71C1C' },
    { label: 'Alt', accessibilityLabel: '替代键 Alt', keysym: KeySym.Alt_L, isModifier: true, color: '#00695C' },
    { label: 'Shift', accessibilityLabel: '上档键 Shift', keysym: KeySym.Shift_L, isModifier: true, color: '#02638A' },
    { label: '', accessibilityLabel: '鸿蒙或 Windows 键', icon: $r('app.media.ic_harmony_key'), keysym: KeySym.Super_L, isModifier: true, color: '#005A9E' },  // 鸿蒙键/Windows
    { label: '', accessibilityLabel: '小艺或 Copilot 键', icon: $r('app.media.ic_xiaoyi_key'), keysym: KeySym.Super_R, isModifier: true, color: '#6A1B9A' },  // 小艺键/Copilot
  ]
  
  // 功能键定义
  private functionKeys: VirtualKey[] = [
    { label: 'Esc', accessibilityLabel: '退出键 Esc', keysym: KeySym.Escape, color: '#B71C1C' },
    { label: 'F1', accessibilityLabel: '功能键 F1', keysym: KeySym.F1 },
    { label: 'F2', accessibilityLabel: '功能键 F2', keysym: KeySym.F2 },
    { label: 'F3', accessibilityLabel: '功能键 F3', keysym: KeySym.F3 },
    { label: 'F4', accessibilityLabel: '功能键 F4', keysym: KeySym.F4 },
    { label: 'F5', accessibilityLabel: '功能键 F5', keysym: KeySym.F5 },
    { label: 'F6', accessibilityLabel: '功能键 F6', keysym: KeySym.F6 },
    { label: 'F7', accessibilityLabel: '功能键 F7', keysym: KeySym.F7 },
    { label: 'F8', accessibilityLabel: '功能键 F8', keysym: KeySym.F8 },
    { label: 'F9', accessibilityLabel: '功能键 F9', keysym: KeySym.F9 },
    { label: 'F10', accessibilityLabel: '功能键 F10', keysym: KeySym.F10 },
    { label: 'F11', accessibilityLabel: '功能键 F11', keysym: KeySym.F11 },
    { label: 'F12', accessibilityLabel: '功能键 F12', keysym: KeySym.F12 },
  ]
  
  // 导航键定义
  private navKeys: VirtualKey[] = [
    { label: 'Tab', accessibilityLabel: '制表键 Tab', keysym: KeySym.Tab, width: 1.5 },
    { label: '⌫', accessibilityLabel: '退格键 BackSpace', keysym: KeySym.BackSpace },
    { label: 'Del', accessibilityLabel: '删除键 Delete', keysym: KeySym.Delete },
    { label: 'Ins', accessibilityLabel: '插入键 Insert', keysym: KeySym.Insert },
    { label: 'Home', accessibilityLabel: '行首键 Home', keysym: KeySym.Home },
    { label: 'End', accessibilityLabel: '行尾键 End', keysym: KeySym.End },
    { label: 'PgUp', accessibilityLabel: '上一页 Page Up', keysym: KeySym.Page_Up },
    { label: 'PgDn', accessibilityLabel: '下一页 Page Down', keysym: KeySym.Page_Down },
    { label: '↑', accessibilityLabel: '向上方向键', keysym: KeySym.Up },
    { label: '↓', accessibilityLabel: '向下方向键', keysym: KeySym.Down },
    { label: '←', accessibilityLabel: '向左方向键', keysym: KeySym.Left },
    { label: '→', accessibilityLabel: '向右方向键', keysym: KeySym.Right },
    { label: '⏎', accessibilityLabel: '回车键 Enter', keysym: KeySym.Return, width: 1.5, color: '#1B7A43' },
  ]
  
  // 常用组合键
  private comboKeys: ComboKey[] = [
    { label: '复制', modifiers: [KeySym.Control_L], key: KeySym.c, description: 'Ctrl+C' },
    { label: '粘贴', modifiers: [KeySym.Control_L], key: KeySym.v, description: 'Ctrl+V' },
    { label: '剪切', modifiers: [KeySym.Control_L], key: KeySym.x, description: 'Ctrl+X' },
    { label: '撤销', modifiers: [KeySym.Control_L], key: KeySym.z, description: 'Ctrl+Z' },
    { label: '保存', modifiers: [KeySym.Control_L], key: KeySym.s, description: 'Ctrl+S' },
    { label: '查找', modifiers: [KeySym.Control_L], key: KeySym.f, description: 'Ctrl+F' },
    { label: '全选', modifiers: [KeySym.Control_L], key: KeySym.a, description: 'Ctrl+A' },
    { label: '打印', modifiers: [KeySym.Control_L], key: KeySym.p, description: 'Ctrl+P' },
    { label: '新建', modifiers: [KeySym.Control_L], key: KeySym.n, description: 'Ctrl+N' },
    { label: '新标签', modifiers: [KeySym.Control_L], key: KeySym.t, description: 'Ctrl+T' },
    { label: '关闭', modifiers: [KeySym.Control_L], key: KeySym.w, description: 'Ctrl+W' },
    { label: '刷新', modifiers: [KeySym.Control_L], key: KeySym.r, description: 'Ctrl+R' },
    { label: '任务管理器', modifiers: [KeySym.Control_L, KeySym.Shift_L], key: KeySym.Escape, description: 'Ctrl+Shift+Esc' },
    { label: '安全选项', modifiers: [KeySym.Control_L, KeySym.Alt_L], key: KeySym.Delete, description: 'Ctrl+Alt+Del' },
    { label: '切换窗口', modifiers: [KeySym.Alt_L], key: KeySym.Tab, description: 'Alt+Tab' },
    { label: '截图', modifiers: [KeySym.Super_L, KeySym.Shift_L], key: KeySym.s, description: 'Win+Shift+S' },
  ]
  
  // Tab 标签
  private tabs: string[] = ['修饰键', '功能键', '组合键', '导航键']
  
  // 华为弹簧动画参数
  private springMotion = curves.springMotion(0.35, 0.9, 0)  // 响应度、阻尼比、过冲
  private responsiveSpring = curves.responsiveSpringMotion(0.35, 0.9, 0)
  
  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 收起状态：悬浮小球按钮
      if (!this.isExpanded) {
        Row() {
          // 悬浮小球（原生 Button 支持键盘焦点和屏幕朗读）
          Button({ type: ButtonType.Circle }) {
            Text('⌨')
              .fontSize(20)
              .fontColor('#FFFFFF')
          }
          .width(48)
          .height(48)
          .padding(0)
          .backgroundColor('rgba(0, 90, 158, 0.95)')
          .borderRadius(24)
          .shadow({
            radius: 12,
            color: 'rgba(0, 122, 255, 0.4)',
            offsetX: 0,
            offsetY: 4
          })
          .accessibilityGroup(true)
          .accessibilityText('展开虚拟按键面板')
          .accessibilityDescription('打开修饰键、功能键、组合键和导航键面板')
          .onClick(() => {
            // 华为弹簧动画展开
            animateTo({
              duration: 400,
              curve: this.springMotion,
              onFinish: () => {}
            }, () => {
              this.isExpanded = true
            })
          })
          .scale({ x: this.isExpanded ? 0 : 1, y: this.isExpanded ? 0 : 1 })
          .opacity(this.isExpanded ? 0 : 1)
          
          // 修饰键状态指示器（收起时也显示）
          if (this.ctrlLocked || this.altLocked || this.shiftLocked || this.winLocked || this.superRLocked) {
            Row() {
              if (this.ctrlLocked) this.ModifierIndicator('C', '#B71C1C')
              if (this.altLocked) this.ModifierIndicator('A', '#00695C')
              if (this.shiftLocked) this.ModifierIndicator('S', '#02638A')
              if (this.winLocked) this.ModifierIndicator('W', '#005A9E')
              if (this.superRLocked) this.ModifierIndicator('X', '#6A1B9A')
            }
            .margin({ left: 8 })
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor('rgba(0, 0, 0, 0.75)')
            .borderRadius(12)
            .accessibilityGroup(true)
            .accessibilityText(this.getLockedModifiersSummary())
          }
        }
        .margin({ bottom: 16 })
        // 小球出现/消失动画（与面板动画配合）
        .transition(
          TransitionEffect.asymmetric(
            // 入场：从面板缩小位置弹出
            TransitionEffect.scale({ x: 0.3, y: 0.3 })
              .combine(TransitionEffect.OPACITY)
              .animation({ duration: 350, curve: this.springMotion, delay: 100 }),
            // 出场：缩小消失（让位给面板展开）
            TransitionEffect.scale({ x: 0.3, y: 0.3 })
              .combine(TransitionEffect.OPACITY)
              .animation({ duration: 150, curve: Curve.EaseIn })
          )
        )
      }
      
      // 展开状态：完整键盘面板
      if (this.isExpanded) {
        Column() {
          // 顶部拖动条 + 收起手势区（装饰条对屏幕朗读隐藏，收起按钮提供键盘/读屏操作）
          Row() {
            // 拖动条指示器
            Row()
              .width(40)
              .height(4)
              .backgroundColor('rgba(255, 255, 255, 0.3)')
              .borderRadius(2)
              .accessibilityLevel('no')
          }
          .width('100%')
          .height(24)
          .justifyContent(FlexAlign.Center)
          .accessibilityLevel('no')
          .onClick(() => {
            // 华为弹簧动画收起
            animateTo({
              duration: 350,
              curve: this.responsiveSpring,
            }, () => {
              this.isExpanded = false
            })
          })
          .gesture(
            // 下滑手势收起
            PanGesture({ direction: PanDirection.Down })
              .onActionEnd((event: GestureEvent) => {
                if (event && event.offsetY > 50) {
                  animateTo({
                    duration: 300,
                    curve: this.springMotion,
                  }, () => {
                    this.isExpanded = false
                  })
                }
              })
          )
          
          // Tab 切换栏
          Row() {
            ForEach(this.tabs, (tab: string, index: number) => {
              Button({ type: ButtonType.Normal }) {
                Column() {
                  Text(tab)
                    .fontSize(13)
                    .fontColor(this.activeTab === index ? '#FFFFFF' : '#B8B8B8')
                    .fontWeight(this.activeTab === index ? FontWeight.Medium : FontWeight.Normal)
                  
                  // 选中指示器
                  Row()
                    .width(this.activeTab === index ? 20 : 0)
                    .height(3)
                    .backgroundColor('#0A84FF')
                    .borderRadius(1.5)
                    .margin({ top: 4 })
                }
                .alignItems(HorizontalAlign.Center)
              }
              .padding({ left: 16, right: 16, top: 8, bottom: 8 })
              .backgroundColor(Color.Transparent)
              .accessibilityGroup(true)
              .accessibilityText(`${tab}标签`)
              .accessibilitySelected(this.activeTab === index)
              .onClick(() => {
                animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
                  this.activeTab = index
                })
              })
            })
            
            Blank()
            
            // 收起按钮
            Button({ type: ButtonType.Circle }) {
              Text('✕')
                .fontSize(14)
                .fontColor('#CCCCCC')
            }
            .width(28)
            .height(28)
            .padding(0)
            .backgroundColor('rgba(255, 255, 255, 0.12)')
            .margin({ right: 12 })
            .accessibilityGroup(true)
            .accessibilityText('收起虚拟按键面板')
            .onClick(() => {
              animateTo({
                duration: 300,
                curve: this.springMotion,
              }, () => {
                this.isExpanded = false
              })
            })
          }
          .width('100%')
          .padding({ left: 8 })
          
          // 修饰键锁定状态指示器
          if (this.ctrlLocked || this.altLocked || this.shiftLocked || this.winLocked || this.superRLocked) {
            Row() {
              Text('已锁定: ')
                .fontSize(11)
                .fontColor('#B8B8B8')
              if (this.ctrlLocked) this.ModifierIndicator('Ctrl', '#B71C1C')
              if (this.altLocked) this.ModifierIndicator('Alt', '#00695C')
              if (this.shiftLocked) this.ModifierIndicator('Shift', '#02638A')
              if (this.winLocked) this.ModifierIndicator('Win', '#005A9E')
              if (this.superRLocked) this.ModifierIndicator('小艺', '#6A1B9A')

              Blank()

              Button('重置')
                .type(ButtonType.Capsule)
                .height(24)
                .fontSize(11)
                .fontColor('#FFFFFF')
                .backgroundColor('#444444')
                .padding({ left: 10, right: 10 })
                .accessibilityText('重置所有已锁定修饰键')
                .onClick(() => {
                  this.resetModifiers()
                })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 4, bottom: 4 })
            .justifyContent(FlexAlign.Start)
            .alignItems(VerticalAlign.Center)
          }
          
          // 键盘内容区
          Column() {
            if (this.activeTab === 0) {
              this.ModifierKeysPanel()
            } else if (this.activeTab === 1) {
              this.FunctionKeysPanel()
            } else if (this.activeTab === 2) {
              this.ComboKeysPanel()
            } else {
              this.NavKeysPanel()
            }
          }
          .width('100%')
        }
        .width('100%')
        .backgroundColor('rgba(25, 25, 25, 0.98)')
        .borderRadius({ topLeft: 20, topRight: 20 })
        .padding({ bottom: 20 })
        .shadow({
          radius: 20,
          color: 'rgba(0, 0, 0, 0.5)',
          offsetX: 0,
          offsetY: -4
        })
        // 从小球位置缩放展开/收起（从哪来回哪去）
        .transition(
          TransitionEffect.asymmetric(
            // 入场：从小球位置放大展开（底部中心缩放）
            TransitionEffect.scale({ x: 0.1, y: 0.1, centerY: '100%' })
              .combine(TransitionEffect.OPACITY)
              .animation({ duration: 400, curve: this.springMotion }),
            // 出场：缩小回到小球位置
            TransitionEffect.scale({ x: 0.1, y: 0.1, centerY: '100%' })
              .combine(TransitionEffect.OPACITY)
              .animation({ duration: 300, curve: this.responsiveSpring })
          )
        )
      }
    }
    .width('100%')
    .height('100%')
  }
  
  @Builder
  ModifierIndicator(label: string, color: string) {
    Text(label)
      .fontSize(10)
      .fontColor('#FFFFFF')
      .fontWeight(FontWeight.Bold)
      .constraintSize({ minWidth: 18 })
      .height(18)
      .padding({ left: 4, right: 4 })
      .textAlign(TextAlign.Center)
      .backgroundColor(color)
      .borderRadius(9)
      .margin({ left: 4 })
  }
  
  @Builder
  ModifierKeysPanel() {
    Column() {
      Text('单击或按回车锁定修饰键，再次激活解锁')
        .fontSize(11)
        .fontColor('#B8B8B8')
        .margin({ bottom: 8 })
      
      Row() {
        ForEach(this.modifierKeys, (key: VirtualKey) => {
          this.ModifierKeyButton(key)
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceEvenly)
      .padding({ left: 8, right: 8 })
    }
    .padding({ top: 8, bottom: 8 })
  }
  
  @Builder
  ModifierKeyButton(key: VirtualKey) {
    Button({ type: ButtonType.Normal }) {
      Column() {
        // 如果有图标则显示图标，否则显示文字
        if (key.icon) {
          Image(key.icon)
            .width(28)
            .height(28)
            .fillColor('#FFFFFF')
        } else {
          Text(key.label)
            .fontSize(key.label.length > 2 ? 14 : 20)
            .fontColor('#FFFFFF')
            .fontWeight(FontWeight.Medium)
        }
        
        Text(this.getModifierLabel(key.keysym))
          .fontSize(9)
          .fontColor(this.isModifierLocked(key.keysym) ? '#F2F2F2' : '#CCCCCC')
          .margin({ top: 2 })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    }
    .width(60)
    .height(60)
    .padding(0)
    .backgroundColor(this.isModifierLocked(key.keysym) ? key.color ?? '#555555' : '#3A3A3A')
    .borderRadius(12)
    .border({
      width: this.isModifierLocked(key.keysym) ? 2 : 0,
      color: '#FFFFFF'
    })
    .shadow({
      radius: 4,
      color: this.isModifierLocked(key.keysym) ? key.color ?? '#000000' : '#000000',
      offsetX: 0,
      offsetY: 2
    })
    .accessibilityGroup(true)
    .accessibilityText(key.accessibilityLabel)
    .accessibilityDescription(this.isModifierLocked(key.keysym) ? '已锁定，再次点击解锁' : '未锁定，点击锁定')
    .accessibilityChecked(this.isModifierLocked(key.keysym))
    .onClick(() => {
      this.toggleModifier(key.keysym)
    })
  }
  
  @Builder
  FunctionKeysPanel() {
    Column() {
      // 第一行：Esc + F1-F6
      Row() {
        ForEach(this.functionKeys.slice(0, 7), (key: VirtualKey) => {
          this.FunctionKeyButton(key)
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceEvenly)
      .padding({ left: 4, right: 4 })
      
      // 第二行：F7-F12
      Row() {
        ForEach(this.functionKeys.slice(7), (key: VirtualKey) => {
          this.FunctionKeyButton(key)
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceEvenly)
      .padding({ left: 4, right: 4 })
      .margin({ top: 8 })
    }
    .padding({ top: 12, bottom: 8 })
  }
  
  @Builder
  FunctionKeyButton(key: VirtualKey) {
    Button({ type: ButtonType.Normal }) {
      Text(key.label)
        .fontSize(12)
        .fontColor('#FFFFFF')
        .fontWeight(FontWeight.Medium)
        .textAlign(TextAlign.Center)
    }
    .width(44)
    .height(36)
    .padding(0)
    .backgroundColor(key.color ?? '#444444')
    .borderRadius(8)
    .shadow({ radius: 2, color: '#000000', offsetX: 0, offsetY: 1 })
    .accessibilityGroup(true)
    .accessibilityText(key.accessibilityLabel)
    .onClick(() => {
      this.sendKeyWithModifiers(key.keysym)
    })
  }
  
  @Builder
  NavKeysPanel() {
    Column() {
      // 第一行
      Row() {
        ForEach(this.navKeys.slice(0, 4), (key: VirtualKey) => {
          this.NavKeyButton(key)
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceEvenly)
      
      // 第二行
      Row() {
        ForEach(this.navKeys.slice(4, 8), (key: VirtualKey) => {
          this.NavKeyButton(key)
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceEvenly)
      .margin({ top: 8 })
      
      // 第三行：方向键
      Row() {
        Blank().width(50)
        this.NavKeyButton(this.navKeys[8])  // ↑
        Blank().width(50)
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .margin({ top: 12 })
      
      Row() {
        this.NavKeyButton(this.navKeys[10])  // ←
        this.NavKeyButton(this.navKeys[9])   // ↓
        this.NavKeyButton(this.navKeys[11])  // →
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .margin({ top: 4 })
      
      // Enter 键
      Row() {
        this.NavKeyButton(this.navKeys[12])  // Enter
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .margin({ top: 12 })
    }
    .padding({ top: 12, bottom: 8 })
  }
  
  @Builder
  NavKeyButton(key: VirtualKey) {
    Button({ type: ButtonType.Normal }) {
      Text(key.label)
        .fontSize(key.label.length > 2 ? 11 : 16)
        .fontColor('#FFFFFF')
        .fontWeight(FontWeight.Medium)
        .textAlign(TextAlign.Center)
    }
    .width(key.width ? 44 * key.width : 44)
    .height(40)
    .padding(0)
    .backgroundColor(key.color ?? '#3A3A3A')
    .borderRadius(8)
    .shadow({ radius: 2, color: '#000000', offsetX: 0, offsetY: 1 })
    .margin({ left: 4, right: 4 })
    .accessibilityGroup(true)
    .accessibilityText(key.accessibilityLabel)
    .onClick(() => {
      this.sendKeyWithModifiers(key.keysym)
    })
  }
  
  @Builder
  ComboKeysPanel() {
    Column() {
      // 分成多行显示
      Grid() {
        ForEach(this.comboKeys, (combo: ComboKey) => {
          GridItem() {
            Button({ type: ButtonType.Normal }) {
              Column() {
                Text(combo.label)
                  .fontSize(12)
                  .fontColor('#FFFFFF')
                  .fontWeight(FontWeight.Medium)
                
                Text(combo.description ?? '')
                  .fontSize(9)
                  .fontColor('#CCCCCC')
                  .margin({ top: 2 })
              }
              .width('100%')
              .height('100%')
              .justifyContent(FlexAlign.Center)
            }
            .width('100%')
            .height(50)
            .padding(0)
            .backgroundColor('#3A3A3A')
            .borderRadius(8)
            .accessibilityGroup(true)
            .accessibilityText(combo.description ? `${combo.label}，快捷键 ${combo.description}` : combo.label)
            .onClick(() => {
              this.sendCombo(combo)
            })
          }
        })
      }
      .columnsTemplate('1fr 1fr 1fr 1fr')
      .columnsGap(8)
      .rowsGap(8)
      .padding({ left: 12, right: 12 })
      .height(180)
    }
    .padding({ top: 12, bottom: 8 })
  }
  
  // 获取修饰键标签
  private getModifierLabel(keysym: number): string {
    switch (keysym) {
      case KeySym.Control_L: return '控制'
      case KeySym.Alt_L: return '替代'
      case KeySym.Shift_L: return '上档'
      case KeySym.Super_L: return '鸿蒙/Win'
      case KeySym.Super_R: return '小艺/Copilot'
      default: return ''
    }
  }

  private getLockedModifiersSummary(): string {
    const names: string[] = []
    if (this.ctrlLocked) names.push('Ctrl')
    if (this.altLocked) names.push('Alt')
    if (this.shiftLocked) names.push('Shift')
    if (this.winLocked) names.push('Win')
    if (this.superRLocked) names.push('小艺')
    return names.length > 0 ? `已锁定修饰键：${names.join('、')}` : '无锁定修饰键'
  }
  
  // 检查修饰键是否锁定
  private isModifierLocked(keysym: number): boolean {
    switch (keysym) {
      case KeySym.Control_L: return this.ctrlLocked
      case KeySym.Alt_L: return this.altLocked
      case KeySym.Shift_L: return this.shiftLocked
      case KeySym.Super_L: return this.winLocked
      case KeySym.Super_R: return this.superRLocked
      default: return false
    }
  }
  
  // 切换修饰键状态（单击/回车即可锁定或解锁，无需长按）
  private toggleModifier(keysym: number) {
    this.modifierController.setCallbacks(this.callbacks)
    this.modifierController.toggleModifier(keysym)
    this.syncModifierState()
  }
  
  // 锁定修饰键
  private lockModifier(keysym: number) {
    this.modifierController.setCallbacks(this.callbacks)
    this.modifierController.lockModifier(keysym)
    this.syncModifierState()
  }
  
  // 解锁修饰键
  private unlockModifier(keysym: number) {
    this.modifierController.setCallbacks(this.callbacks)
    this.modifierController.unlockModifier(keysym)
    this.syncModifierState()
  }
  
  // 发送按键（带修饰键）
  private sendKeyWithModifiers(keysym: number) {
    this.modifierController.setCallbacks(this.callbacks)
    this.modifierController.sendKeyWithModifiers(keysym)
    this.syncModifierState()
  }
  
  // 发送组合键
  private sendCombo(combo: ComboKey) {
    this.callbacks?.onCombo?.(combo.modifiers, combo.key)
  }
  
  // 公共方法：重置所有修饰键状态
  resetModifiers() {
    this.modifierController.setCallbacks(this.callbacks)
    this.modifierController.resetModifiers()
    this.syncModifierState()
  }
}

// 导出 KeySym 供外部使用
export { KeySym }

