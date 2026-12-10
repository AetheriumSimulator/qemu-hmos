/**
 * 串口控制台 独立窗口页面
 * 在新窗口中显示虚拟机的串口 TTL 终端
 */
import common from '@ohos.app.ability.common'
import hilog from '@ohos.hilog'
import { QemuVMManager } from '../managers/QemuVMManager'
import { MicrophoneManager } from '../managers/MicrophoneManager'
import { ConsoleLine, ConsoleOutputController } from '../utils/ConsoleOutputBuffer'
import qemu from 'qemu_hmos'

@Entry({ useSharedStorage: true })
@Component
struct ConsoleWindow {
  @LocalStorageProp('console_vmName') vmName: string = ''
  @LocalStorageProp('console_vmId') vmId: string = ''
  @LocalStorageProp('viewer_microphoneSession') viewerMicrophoneSession: number = 0
  @StorageLink('microphoneVm') microphoneVm: string = ''
  @StorageLink('microphoneSession') microphoneSession: number = 0
  @StorageLink('microphoneEnabled') microphoneEnabled: boolean = false
  @StorageLink('microphoneBusy') microphoneBusy: boolean = false
  @StorageLink('microphoneStatus') microphoneStatus: string = 'disabled'
  @StorageLink('microphoneMessage') microphoneMessage: string = '麦克风已关闭'
  @State microphoneSessionValid: boolean = false
  
  @State inputText: string = ''
  @State isConnected: boolean = true
  
  private scrollerRef: Scroller = new Scroller()
  private maxLines: number = 1000
  private unsubscribeMicrophoneViewer: (() => void) | null = null
  private scrollTimer: number = -1
  private consoleController: ConsoleOutputController = new ConsoleOutputController(
    this.maxLines,
    16,
    (): void => { this.scheduleScrollToBottom() }
  )
  
  aboutToAppear(): void {
    this.refreshMicrophoneSession()
    this.unsubscribeMicrophoneViewer = MicrophoneManager.getInstance().subscribeViewerSession((): void => {
      this.refreshMicrophoneSession()
    })
    hilog.info(0x0000, 'ConsoleWindow', '页面加载: vmName=%{public}s vmId=%{public}s', this.vmName, this.vmId)
    
    // 注册控制台输出回调
    this.setupConsoleCallback()
    
    // 添加欢迎信息
    this.consoleController.appendLine(`\x1b[32m╭──────────────────────────────────────╮\x1b[0m`)
    this.consoleController.appendLine(`\x1b[32m│\x1b[0m  QEMU Serial Console - ${this.vmName}`)
    this.consoleController.appendLine(`\x1b[32m│\x1b[0m  Type commands and press Enter to send`)
    this.consoleController.appendLine(`\x1b[32m╰──────────────────────────────────────╯\x1b[0m`)
    this.consoleController.appendLine('')
    this.consoleController.flushNow()
  }

  aboutToDisappear(): void {
    this.consoleController.deactivate()
    if (this.scrollTimer !== -1) {
      clearTimeout(this.scrollTimer)
      this.scrollTimer = -1
    }
    if (this.unsubscribeMicrophoneViewer) {
      this.unsubscribeMicrophoneViewer()
      this.unsubscribeMicrophoneViewer = null
    }
    void QemuVMManager.getInstance().setConsoleCallback(null)
  }

  private refreshMicrophoneSession(): void {
    let valid = false
    try {
      valid = this.viewerMicrophoneSession > 0 &&
        qemu.getMicrophoneSession(this.vmName) === this.viewerMicrophoneSession
    } catch (_) {
      valid = false
    }
    if (this.microphoneSessionValid !== valid) {
      this.microphoneSessionValid = valid
    }
  }

  private matchesMicrophone(): boolean {
    return this.viewerMicrophoneSession > 0 && this.microphoneVm === this.vmName &&
      this.microphoneSession === this.viewerMicrophoneSession
  }

  private microphoneFeedback(): string {
    if (!this.microphoneSessionValid || !this.matchesMicrophone()) {
      return '本窗口录音未启用'
    }
    if (this.microphoneStatus === 'suspended') {
      return '窗口切换中，录音已暂停'
    }
    return this.microphoneMessage
  }

  private canCancelMicrophone(): boolean {
    return this.microphoneEnabled || this.microphoneBusy || this.microphoneStatus === 'suspended'
  }

  private microphoneCancelLabel(): string {
    if (!this.matchesMicrophone()) {
      return this.microphoneBusy ? '取消其他窗口请求' : '关闭其他窗口录音'
    }
    return this.microphoneBusy || this.microphoneStatus === 'suspended' ? '取消录音' : '关闭麦克风'
  }

  private enableMicrophone(useSettings: boolean = false): void {
    this.refreshMicrophoneSession()
    if (!this.microphoneSessionValid) return
    const context = getContext(this) as common.UIAbilityContext
    void MicrophoneManager.getInstance().enable(this.vmName, useSettings, context)
  }
  
  private setupConsoleCallback(): void {
    try {
      void QemuVMManager.getInstance().setConsoleCallback((data: string) => {
        if (!this.consoleController.isActive()) return
        this.consoleController.appendChunk(data)
      })
    } catch (e) {
      hilog.error(0x0000, 'ConsoleWindow', '设置控制台回调失败: %{public}s', (e as Error).message)
    }
  }

  private scheduleScrollToBottom(): void {
    if (!this.consoleController.isActive()) return
    if (this.scrollTimer !== -1) {
      clearTimeout(this.scrollTimer)
      this.scrollTimer = -1
    }
    this.scrollTimer = setTimeout((): void => {
      this.scrollTimer = -1
      if (!this.consoleController.isActive()) return
      this.scrollerRef.scrollEdge(Edge.Bottom)
    }, 16)
  }

  private clearConsole(): void {
    if (this.scrollTimer !== -1) {
      clearTimeout(this.scrollTimer)
      this.scrollTimer = -1
    }
    this.consoleController.clear()
  }
  
  private sendCommand(): void {
    if (!this.inputText.trim()) return
    
    const cmd = this.inputText
    this.inputText = ''
    
    // 显示输入的命令
    this.consoleController.appendLine(`\x1b[36m> ${cmd}\x1b[0m`)
    
    // 发送到 QEMU
    try {
      QemuVMManager.getInstance().writeToVmConsole(cmd + '\n')
    } catch (e) {
      this.consoleController.appendLine(`\x1b[31m[错误] 发送失败: ${(e as Error).message}\x1b[0m`)
    }
  }
  
  build() {
    Column() {
      // 顶部状态栏
      Row() {
        // VM 名称
        Text(`🔧 ${this.vmName} - 串口控制台`)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
        
        Blank()
        
        // 连接状态
        Row() {
          Circle()
            .width(8)
            .height(8)
            .fill(this.isConnected ? '#34C759' : '#FF3B30')
          Text(this.isConnected ? 'TTY' : '断开')
            .fontSize(12)
            .fontColor('#AAAAAA')
            .margin({ left: 6 })
        }
        
        // 清屏按钮
        Button() {
          Text('🗑️').fontSize(14)
        }
        .type(ButtonType.Circle)
        .width(32)
        .height(32)
        .backgroundColor('rgba(255, 255, 255, 0.1)')
        .margin({ left: 12 })
        .onClick(() => {
          this.clearConsole()
        })
        
        // 关闭按钮
        Button() {
          Text('✕').fontSize(16).fontColor('#888888')
        }
        .type(ButtonType.Circle)
        .width(32)
        .height(32)
        .backgroundColor('rgba(255, 255, 255, 0.1)')
        .margin({ left: 8 })
        .onClick(() => {
          this.closeWindow()
        })
      }
      .width('100%')
      .height(48)
      .padding({ left: 16, right: 16 })
      .backgroundColor('rgba(30, 30, 30, 0.95)')

      Row({ space: 8 }) {
        Text(this.microphoneFeedback()).fontSize(12).fontColor('#CCCCCC').layoutWeight(1)
        if (this.canCancelMicrophone()) {
          Button(this.microphoneCancelLabel()).fontSize(12).height(32)
            .onClick((): void => { MicrophoneManager.getInstance().disable() })
        }
        if (!this.matchesMicrophone() || !this.canCancelMicrophone()) {
          Button('启用麦克风').fontSize(12).height(32)
            .enabled(this.microphoneSessionValid && !this.microphoneBusy)
            .onClick((): void => { this.enableMicrophone() })
        }
        if (this.matchesMicrophone() && this.microphoneStatus === 'denied' && !this.microphoneBusy) {
          Button('重新授权').fontSize(12).height(32)
            .enabled(this.microphoneSessionValid)
            .onClick((): void => { this.enableMicrophone(true) })
        }
      }.width('100%').padding({ left: 16, right: 16, top: 6, bottom: 6 })
      
      // 控制台输出区域（虚拟化列表 + 批量刷新）
      List({ scroller: this.scrollerRef }) {
        LazyForEach(this.consoleController.dataSource, (item: ConsoleLine) => {
          ListItem() {
            Text(item.text)
              .fontSize(13)
              .fontFamily('monospace')
              .fontColor('#00FF00')
              .width('100%')
              .textAlign(TextAlign.Start)
          }
        }, (item: ConsoleLine) => item.key())
      }
      .cachedCount(20)
      .layoutWeight(1)
      .width('100%')
      .padding(12)
      .backgroundColor('#0D0D0D')
      .scrollBar(BarState.Auto)
      
      // 输入区域
      Row() {
        Text('>')
          .fontSize(14)
          .fontFamily('monospace')
          .fontColor('#00FF00')
          .margin({ right: 8 })
        
        TextInput({ text: this.inputText, placeholder: '输入命令...' })
          .layoutWeight(1)
          .height(40)
          .fontSize(14)
          .fontFamily('monospace')
          .fontColor('#00FF00')
          .placeholderColor('#336633')
          .backgroundColor('rgba(0, 255, 0, 0.05)')
          .borderRadius(8)
          .caretColor('#00FF00')
          .onChange((val: string) => {
            this.inputText = val
          })
          .onSubmit(() => {
            this.sendCommand()
          })
        
        Button('发送')
          .type(ButtonType.Capsule)
          .height(36)
          .fontSize(13)
          .backgroundColor('#007AFF')
          .margin({ left: 12 })
          .onClick(() => {
            this.sendCommand()
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 16 })
      .backgroundColor('rgba(30, 30, 30, 0.95)')
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#0D0D0D')
  }
  
  private closeWindow(): void {
    const ctx = getContext(this) as common.UIAbilityContext
    ctx.terminateSelf()
  }
}

