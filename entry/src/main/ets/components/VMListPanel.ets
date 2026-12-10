/**
 * 虚拟机列表面板组件
 */

import { VMConfig } from './VMCreateDialog'

export interface VMListItem {
  id: string
  name: string
  os: string
  status: 'running' | 'stopped' | 'paused' | 'error'
  isStarred: boolean
}

@Component
export struct VMListPanel {
  @State vmList: VMListItem[] = []
  @State searchText: string = ''
  @State selectedVMId: string = ''
  
  onVMSelect?: (vmId: string) => void
  onCreateVM?: () => void

  build() {
    Column() {
      // 顶部工具区
      Column() {
        Row() {
          // 汉堡菜单按钮
          Text('☰')
            .fontSize(16)
            .fontColor($r('app.color.text_secondary'))
            .width(32)
            .height(32)
            .textAlign(TextAlign.Center)
            .backgroundColor($r('app.color.card_background'))
            .border({ width: 1, color: $r('app.color.divider') })
            .borderRadius(8)
            .onClick(() => {
              console.info('汉堡菜单点击')
            })
          
          Blank()
          
          // 右侧占位图标
          Text('⋯')
            .fontSize(16)
            .fontColor($r('app.color.text_secondary'))
            .width(32)
            .height(32)
            .textAlign(TextAlign.Center)
            .backgroundColor($r('app.color.card_background'))
            .border({ width: 1, color: $r('app.color.divider') })
            .borderRadius(8)
            .onClick(() => {
              console.info('更多选项点击')
            })
        }
        .width('100%')
        .margin({ bottom: 12 })
        
        // 搜索框
        TextInput({ placeholder: '搜索虚拟机的名字' })
          .width('100%')
          .height(40)
          .borderRadius(20)
          .backgroundColor($r('app.color.card_background'))
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .border({ width: 1, color: $r('app.color.border') })
          .padding({ left: 16, right: 16 })
          .onChange((value: string) => {
            this.searchText = value
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 16 })
      .backgroundColor($r('app.color.sidebar_background'))
      
      // 虚拟机列表
      List() {
        ForEach(this.getFilteredVMs(), (vm: VMListItem) => {
          ListItem() {
            Row() {
              // 左侧收藏星标
              Text(vm.isStarred ? '⭐' : '☆')
                .fontSize(16)
                .fontColor(vm.isStarred ? $r('app.color.accent_text') : $r('app.color.text_tertiary'))
                .margin({ right: 12 })
                .onClick(() => {
                  vm.isStarred = !vm.isStarred
                })
              
              // 虚拟机名称
              Column() {
                Text(vm.name)
                  .fontSize(16)
                  .fontColor($r('app.color.text_primary'))
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                
                Text(`${vm.os} • ${this.getStatusText(vm.status)}`)
                  .fontSize(12)
                  .fontColor($r('app.color.text_secondary'))
                  .margin({ top: 2 })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              
              // 状态指示器
              Circle({ width: 8, height: 8 })
                .fill(this.getStatusColor(vm.status))
            }
            .width('100%')
            .height(52)
            .padding({ left: 16, right: 16 })
            .backgroundColor(this.selectedVMId === vm.id ? $r('app.color.sidebar_item_selected') : $r('app.color.card_background'))
            .border({ width: 1, color: this.selectedVMId === vm.id ? $r('app.color.border') : $r('app.color.divider') })
            .borderRadius(12)
            .onClick(() => {
              this.selectedVMId = vm.id
              if (this.onVMSelect) {
                this.onVMSelect(vm.id)
              }
            })
          }
          .margin({ bottom: 8 })
        })
      }
      .layoutWeight(1)
      .padding({ left: 16, right: 16 })
      .backgroundColor($r('app.color.sidebar_background'))
      
      // 右下角创建按钮 (悬浮)
      Stack() {
        Button('新建虚拟机')
          .fontSize(14)
          .fontColor($r('app.color.on_accent_text'))
          .backgroundColor($r('app.color.accent_fill'))
          .borderRadius(12)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .onClick(() => {
            if (this.onCreateVM) {
              this.onCreateVM()
            }
          })
      }
      .width('100%')
      .height(60)
      .alignContent(Alignment.BottomEnd)
      .padding({ right: 16, bottom: 16 })
    }
    .width(320)
    .height('100%')
    .backgroundColor($r('app.color.sidebar_background'))
  }
  
  private getFilteredVMs(): VMListItem[] {
    if (!this.searchText) {
      return this.vmList
    }
    return this.vmList.filter(vm => 
      vm.name.toLowerCase().includes(this.searchText.toLowerCase())
    )
  }
  
  private getStatusText(status: string): string {
    switch (status) {
      case 'running': return '运行中'
      case 'stopped': return '已停止'
      case 'paused': return '已暂停'
      case 'error': return '错误'
      default: return '未知'
    }
  }
  
  private getStatusColor(status: string): ResourceColor {
    switch (status) {
      case 'running': return $r('app.color.status_running')
      case 'stopped': return $r('app.color.status_stopped')
      case 'paused': return $r('app.color.status_warning')
      case 'error': return $r('app.color.status_failed')
      default: return $r('app.color.status_stopped')
    }
  }
  
  // 公共方法：更新虚拟机列表
  updateVMList(vms: VMListItem[]) {
    this.vmList = vms
  }
  
  // 公共方法：设置选中项
  setSelectedVM(vmId: string) {
    this.selectedVMId = vmId
  }
}