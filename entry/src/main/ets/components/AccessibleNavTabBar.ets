/**
 * Shared accessible navigation tab bar supporting both vertical rail and horizontal bottom layouts.
 *
 * Uses AccessibleTabItem internally so every active tab exposes non-color visual cues
 * (3vp indicator bar, highlight pill, bold label weight) alongside `.accessibilitySelected(isActive)`
 * and keyboard focus/Enter/Space activation (WCAG 2.2 SC 1.4.1, SC 2.1.1, SC 4.1.2, Technique G182).
 *
 * Compatible with HarmonyOS SDK 5.0.5(17) and 5.1.0(18).
 */

import { AccessibleTabItem } from './AccessibleControls'

export interface NavTabItem {
  id: string
  label: ResourceStr
  symbol?: Resource
  iconText?: string
}

@Component
export struct AccessibleNavTabBar {
  @Prop items: NavTabItem[] = []
  @Prop currentIndex: number = 0
  @Prop orientation: 'vertical' | 'horizontal' = 'vertical'
  @Prop barWidth: number = 68
  @Prop barHeight: number = 56
  @Prop topPadding: number = 8
  @Prop iconSize: number = 22
  @Prop barBgColor: ResourceColor = $r('app.color.sidebar_background')
  onSelect?: (index: number) => void = undefined

  build() {
    if (this.orientation === 'vertical') {
      Column({ space: 4 }) {
        ForEach(this.items, (item: NavTabItem, index: number) => {
          AccessibleTabItem({
            label: item.label,
            symbol: item.symbol,
            iconText: item.iconText || '',
            isSelected: this.currentIndex === index,
            orientation: 'vertical',
            iconSize: this.iconSize,
            onActivate: (): void => {
              if (this.onSelect) {
                this.onSelect(index)
              }
            }
          })
        }, (item: NavTabItem) => item.id)

        Blank()
      }
      .width(this.barWidth)
      .height('100%')
      .backgroundColor(this.barBgColor)
      .padding({ top: this.topPadding })
    } else {
      Row() {
        ForEach(this.items, (item: NavTabItem, index: number) => {
          Column() {
            AccessibleTabItem({
              label: item.label,
              symbol: item.symbol,
              iconText: item.iconText || '',
              isSelected: this.currentIndex === index,
              orientation: 'horizontal',
              iconSize: this.iconSize,
              onActivate: (): void => {
                if (this.onSelect) {
                  this.onSelect(index)
                }
              }
            })
          }
          .layoutWeight(1)
          .height('100%')
        }, (item: NavTabItem) => item.id)
      }
      .width('100%')
      .height(this.barHeight)
      .backgroundColor(this.barBgColor)
      .border({ width: { top: 0.5 }, color: $r('app.color.divider') })
    }
  }
}
