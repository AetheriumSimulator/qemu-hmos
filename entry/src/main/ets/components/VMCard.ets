/**
 * VM 卡片组件 - HarmonyOS 现代设计风格
 * 遵循 HarmonyOS Design 规范
 */

// VM 状态类型 (与 VmStore.VMStatus 保持同步)
type VMStatusType = 'running' | 'stopped' | 'starting' | 'stopping' | 'failed' | 'unknown' | 'creating' | 'preparing' | 'paused' | 'error'

// VM 配置接口
interface VMCardConfig {
  cpuCount: number
  memoryMB: number
  diskSizeGB: number
  osType: string
  archType?: string
}

// VM 数据接口
interface VMCardData {
  id: string
  name: string
  osType: string
  status: VMStatusType
  config: VMCardConfig
}

// 回调接口
interface VMCardCallbacks {
  onStart: () => void
  onStop: () => void
  onDelete: () => void
  onSnapshot: () => void
  onSettings: () => void
}

@Component
export struct VMCard {
  @Prop vm: VMCardData
  @Prop isLoading: boolean = false
  callbacks: VMCardCallbacks = {
    onStart: () => {},
    onStop: () => {},
    onDelete: () => {},
    onSnapshot: () => {},
    onSettings: () => {}
  }

  // 获取状态颜色
  private getStatusColor(): ResourceColor {
    switch (this.vm.status) {
      case 'running': return $r('app.color.status_running')
      case 'stopped': return $r('app.color.status_stopped')
      case 'starting': return $r('app.color.status_warning')
      case 'stopping': return $r('app.color.status_warning')
      case 'failed': return $r('app.color.status_failed')
      default: return $r('app.color.status_stopped')
    }
  }

  // 获取状态文本
  private getStatusText(): string {
    switch (this.vm.status) {
      case 'running': return '运行中'
      case 'stopped': return '已停止'
      case 'starting': return '启动中'
      case 'stopping': return '停止中'
      case 'failed': return '故障'
      default: return '未知'
    }
  }

  // 获取 OS 图标资源（使用 HarmonyOS Symbol）
  private getOsSymbol(): Resource {
    const osLower = this.vm.osType.toLowerCase()
    if (osLower.includes('windows')) {
      return $r('sys.symbol.display')  // 显示器图标代表 Windows
    } else if (osLower.includes('linux') || osLower.includes('ubuntu') || osLower.includes('debian')) {
      return $r('sys.symbol.gearshape')  // 齿轮图标代表 Linux
    } else if (osLower.includes('mac') || osLower.includes('darwin')) {
      return $r('sys.symbol.display')  // 显示器图标代表 macOS
    }
    return $r('sys.symbol.rectangle_on_rectangle')  // 默认虚拟机图标
  }
  
  // 获取 OS 图标颜色
  private getOsIconColor(): ResourceColor {
    const osLower = this.vm.osType.toLowerCase()
    if (osLower.includes('windows')) {
      return $r('app.color.status_info')
    } else if (osLower.includes('linux') || osLower.includes('ubuntu')) {
      return $r('app.color.status_warning')
    } else if (osLower.includes('mac')) {
      return $r('app.color.text_primary')
    }
    return $r('app.color.text_secondary')
  }
  
  // 获取 OS 图标背景颜色
  private getOsIconBgColor(): ResourceColor {
    return $r('app.color.surface_elevated')
  }

  // 状态指示器动画
  @State statusPulse: number = 1.0

  aboutToAppear() {
    // 运行中状态添加脉冲动画
    if (this.vm.status === 'running' || this.vm.status === 'starting') {
      this.startPulseAnimation()
    }
  }

  private startPulseAnimation() {
    // 简单的脉冲效果
  }

  build() {
    Column() {
      // 卡片头部
      Row() {
        // OS 图标和名称
        Row() {
          // OS 图标容器 - 使用 HarmonyOS Symbol
          Stack() {
            Circle()
              .width(48)
              .height(48)
              .fill(this.vm.status === 'running' ? this.getOsIconBgColor() : $r('app.color.sidebar_background'))
              .stroke($r('app.color.divider'))
              .strokeWidth(1)
            
            // 使用 SymbolGlyph 组件显示系统图标
            SymbolGlyph(this.getOsSymbol())
              .fontSize(24)
              .fontColor([this.vm.status === 'running' ? this.getOsIconColor() : $r('app.color.text_secondary')])
          }
          .width(48)
          .height(48)

          Column() {
            Text(this.vm.name)
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            
            Row() {
              Text(this.vm.osType)
                .fontSize(13)
                .fontColor($r('app.color.text_secondary'))
              
              Text(' • ')
                .fontSize(13)
                .fontColor($r('app.color.text_tertiary'))
              
              Text(this.vm.config.archType || 'ARM64')
                .fontSize(13)
                .fontColor($r('app.color.text_secondary'))
            }
            .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.Start)
          .margin({ left: 12 })
          .layoutWeight(1)
        }
        .layoutWeight(1)

        // 状态标签
        Row() {
          // 状态指示点
          Circle()
            .width(8)
            .height(8)
            .fill(this.getStatusColor())
            .margin({ right: 6 })
          
          Text(this.getStatusText())
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.getStatusColor())
        }
        .padding({ left: 10, right: 12, top: 6, bottom: 6 })
        .backgroundColor($r('app.color.status_badge_bg'))
        .border({ width: 1, color: $r('app.color.divider') })
        .borderRadius(16)
      }
      .width('100%')

      // 配置信息
      Row() {
        // CPU
        Column() {
          Text('CPU')
            .fontSize(11)
            .fontColor($r('app.color.text_tertiary'))
          Text(`${this.vm.config.cpuCount} 核`)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .margin({ top: 2 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)

        Divider()
          .vertical(true)
          .height(32)
          .color($r('app.color.divider'))

        // 内存
        Column() {
          Text('内存')
            .fontSize(11)
            .fontColor($r('app.color.text_tertiary'))
          Text(`${(this.vm.config.memoryMB / 1024).toFixed(0)} GB`)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .margin({ top: 2 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)

        Divider()
          .vertical(true)
          .height(32)
          .color($r('app.color.divider'))

        // 磁盘
        Column() {
          Text('磁盘')
            .fontSize(11)
            .fontColor($r('app.color.text_tertiary'))
          Text(`${this.vm.config.diskSizeGB} GB`)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .margin({ top: 2 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .padding({ top: 16, bottom: 16 })
      .margin({ top: 16 })
      .backgroundColor($r('app.color.surface_elevated'))
      .border({ width: 1, color: $r('app.color.divider') })
      .borderRadius(12)

      // 操作按钮
      Row() {
        // 主操作按钮 - 启动/停止
        Button(this.vm.status === 'running' ? '停止' : '启动')
          .type(ButtonType.Capsule)
          .height(40)
          .layoutWeight(1)
          .backgroundColor(this.vm.status === 'running' ? $r('app.color.action_warning') : $r('app.color.action_success'))
          .fontColor($r('app.color.on_semantic_text'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .enabled(!this.isLoading && this.vm.status !== 'starting' && this.vm.status !== 'stopping')
          .onClick(() => {
            if (this.vm.status === 'running') {
              this.callbacks.onStop()
            } else {
              this.callbacks.onStart()
            }
          })

        // 连接按钮 (仅运行时可用)
        Button('连接')
          .type(ButtonType.Capsule)
          .height(40)
          .layoutWeight(1)
          .backgroundColor(this.vm.status === 'running' ? $r('app.color.accent_fill') : $r('app.color.sidebar_background'))
          .fontColor(this.vm.status === 'running' ? $r('app.color.on_accent_text') : $r('app.color.text_tertiary'))
          .border({ width: this.vm.status === 'running' ? 0 : 1, color: $r('app.color.divider') })
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .margin({ left: 8 })
          .enabled(this.vm.status === 'running')

        // 更多操作
        Button() {
          Text('•••')
            .fontSize(16)
            .fontColor($r('app.color.text_secondary'))
        }
        .type(ButtonType.Circle)
        .width(40)
        .height(40)
        .backgroundColor($r('app.color.sidebar_background'))
        .border({ width: 1, color: $r('app.color.divider') })
        .margin({ left: 8 })
        .bindMenu([
          {
            value: '快照管理',
            action: () => this.callbacks.onSnapshot()
          },
          {
            value: '设置',
            action: () => this.callbacks.onSettings()
          },
          {
            value: '删除',
            action: () => this.callbacks.onDelete()
          }
        ])
      }
      .width('100%')
      .margin({ top: 16 })
    }
    .padding(20)
    .backgroundColor($r('app.color.card_background'))
    .border({ width: 1, color: $r('app.color.divider') })
    .borderRadius(20)
    .shadow({
      radius: 12,
      color: $r('app.color.shadow'),
      offsetX: 0,
      offsetY: 2
    })
    .width('100%')
  }
}

