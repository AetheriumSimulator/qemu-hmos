/**
 * 虚拟机列表面板组件
 */

import { VMConfig } from './VMCreateDialog'
import { AccessibleIconButton } from './AccessibleIconButton'
import { SelectableCardRow } from './SelectableCardRow'
import { STANDARD_TOUCH_TARGET, MinTouchTargetModifier } from '../common/TouchTarget'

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
          AccessibleIconButton({
            label: $r('app.string.a11y_vm_list_menu'),
            iconText: '☰',
            iconSize: 16,
            iconColor: $r('app.color.text_secondary'),
            buttonBgColor: $r('app.color.card_background'),
            visualSize: 36,
            touchWidth: STANDARD_TOUCH_TARGET,
            touchHeight: STANDARD_TOUCH_TARGET,
            buttonRadius: 8,
            onActivate: (): void => {
              console.info('汉堡菜单点击')
            }
          })
          
          Blank()
          
          // 右侧更多选项按钮
          AccessibleIconButton({
            label: $r('app.string.a11y_vm_list_more'),
            iconText: '⋯',
            iconSize: 16,
            iconColor: $r('app.color.text_secondary'),
            buttonBgColor: $r('app.color.card_background'),
            visualSize: 36,
            touchWidth: STANDARD_TOUCH_TARGET,
            touchHeight: STANDARD_TOUCH_TARGET,
            buttonRadius: 8,
            onActivate: (): void => {
              console.info('更多选项点击')
            }
          })
        }
        .width('100%')
        .margin({ bottom: 12 })
        
        // 搜索框
        TextInput({ placeholder: '搜索虚拟机的名字' })
          .width('100%')
          .height(STANDARD_TOUCH_TARGET)
          .borderRadius(22)
          .backgroundColor($r('app.color.card_background'))
          .border({ width: 1, color: $r('app.color.divider') })
          .padding({ left: 16, right: 16 })
          .accessibilityText($r('app.string.a11y_search_vms'))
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
            Row({ space: 6 }) {
              // 独立收藏星标按钮（与行选择解耦，避免误触与嵌套交互）
              AccessibleIconButton({
                label: vm.isStarred ? $r('app.string.a11y_vm_unstar') : $r('app.string.a11y_vm_star'),
                iconText: vm.isStarred ? '⭐' : '☆',
                iconSize: 18,
                iconColor: vm.isStarred ? $r('app.color.accent') : $r('app.color.text_tertiary'),
                buttonBgColor: $r('app.color.card_background'),
                visualSize: 36,
                touchWidth: STANDARD_TOUCH_TARGET,
                touchHeight: STANDARD_TOUCH_TARGET,
                buttonRadius: 10,
                isSelected: vm.isStarred,
                onActivate: (): void => {
                  vm.isStarred = !vm.isStarred
                }
              })

              // 可选虚拟机行卡片（4vp 左侧指示条 + 2vp 边框 + 勾选图标 + 语义选中态）
              Column() {
                SelectableCardRow({
                  label: `${vm.name}，${vm.os}，${this.getStatusText(vm.status)}`,
                  isSelected: this.selectedVMId === vm.id,
                  variant: 'row',
                  cardRadius: 12,
                  cardPadding: { left: 12, right: 12, top: 8, bottom: 8 },
                  minHeight: 52,
                  onActivate: (): void => {
                    this.selectedVMId = vm.id
                    if (this.onVMSelect) {
                      this.onVMSelect(vm.id)
                    }
                  }
                }) {
                  // 虚拟机名称
                  Column() {
                    Text(vm.name)
                      .fontSize(16)
                      .fontColor($r('app.color.text_primary'))
                      .fontWeight(this.selectedVMId === vm.id ? FontWeight.Bold : FontWeight.Medium)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    
                    Text(`${vm.os} • ${this.getStatusText(vm.status)}`)
                      .fontSize(12)
                      .fontColor($r('app.color.text_secondary'))
                      .margin({ top: 2 })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  
                  // 状态指示器（装饰点，状态文字已播报）
                  Circle({ width: 8, height: 8 })
                    .fill(this.getStatusColor(vm.status))
                    .accessibilityLevel('no')
                }
              }
              .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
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
          .fontColor('#FFFFFF')
          .backgroundColor($r('app.color.accent'))
          .borderRadius(12)
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .attributeModifier(new MinTouchTargetModifier(STANDARD_TOUCH_TARGET, STANDARD_TOUCH_TARGET))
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
    .backgroundColor('#F2F2F7')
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
  
  private getStatusColor(status: string): string {
    switch (status) {
      case 'running': return '#34C759'
      case 'stopped': return '#8E8E93'
      case 'paused': return '#FF9500'
      case 'error': return '#FF3B30'
      default: return '#8E8E93'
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