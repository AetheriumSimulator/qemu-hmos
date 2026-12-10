/**
 * Shared accessible selectable card/row component.
 *
 * Supports two layout variants:
 * - `'row'` (e.g. VMListPanel rows): 4vp left indicator bar, 2vp selection_border,
 *   selection_surface background, trailing checkmark, and `.accessibilitySelected(isSelected)`.
 * - `'tile'` (e.g. WelcomeView OS tiles): corner checkmark badge, 3vp vs 1vp border-width
 *   distinction, bold title text when selected, and `.accessibilitySelected(isSelected)`.
 *
 * Keyboard-operable (Tab, Enter, Space) with visible focus ring and >= 44vp touch target.
 * Compatible with HarmonyOS SDK 5.0.5(17) and 5.1.0(18).
 */

import { isActivationKeyUp } from './AccessibleControls'
import { STANDARD_TOUCH_TARGET, MinTouchTargetModifier } from '../common/TouchTarget'

@Component
export struct SelectableCardRow {
  @Prop label: ResourceStr = ''
  @Prop description: ResourceStr = ''
  @Prop isSelected: boolean = false
  @Prop isEnabled: boolean = true
  @Prop variant: 'row' | 'tile' = 'row'
  @Prop cardRadius: number = 12
  @Prop cardPadding: Padding | Length = 12
  @Prop minHeight: number = STANDARD_TOUCH_TARGET
  onActivate?: () => void = undefined

  @State private isFocused: boolean = false

  @Builder
  private defaultContent(): void {}

  @BuilderParam content: () => void = this.defaultContent

  private triggerActivate(): void {
    if (this.isEnabled && this.onActivate) {
      this.onActivate()
    }
  }

  build() {
    if (this.variant === 'tile') {
      Stack({ alignContent: Alignment.TopEnd }) {
        Column() {
          this.content()
        }
        .width('100%')
        .padding(this.cardPadding)
        .alignItems(HorizontalAlign.Center)

        if (this.isSelected) {
          Row() {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(11)
              .fontColor([Color.White])
              .accessibilityLevel('no')
          }
          .width(20)
          .height(20)
          .borderRadius(10)
          .backgroundColor($r('app.color.selection_border'))
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .margin({ top: 6, right: 6 })
          .accessibilityLevel('no')
        }
      }
      .backgroundColor(this.isSelected ? $r('app.color.selection_surface') : $r('app.color.card_background'))
      .borderRadius(this.cardRadius)
      .border({
        width: this.isFocused ? 3 : (this.isSelected ? 3 : 1),
        color: this.isFocused
          ? $r('app.color.focus_ring')
          : (this.isSelected ? $r('app.color.selection_border') : $r('app.color.divider'))
      })
      .attributeModifier(new MinTouchTargetModifier(STANDARD_TOUCH_TARGET, this.minHeight))
      .enabled(this.isEnabled)
      .focusable(this.isEnabled)
      .focusOnTouch(true)
      .accessibilityGroup(true)
      .accessibilityText(this.label)
      .accessibilityDescription(this.description)
      .accessibilitySelected(this.isSelected)
      .hoverEffect(HoverEffect.Highlight)
      .onFocus((): void => {
        this.isFocused = true
      })
      .onBlur((): void => {
        this.isFocused = false
      })
      .onClick((): void => {
        this.triggerActivate()
      })
      .onKeyEvent((event: KeyEvent): boolean => {
        if (isActivationKeyUp(event)) {
          this.triggerActivate()
          return true
        }
        return false
      })
    } else {
      Row() {
        // 4vp left indicator bar when selected
        Row()
          .width(this.isSelected ? 4 : 0)
          .height(28)
          .backgroundColor($r('app.color.selection_border'))
          .borderRadius(2)
          .margin({ right: this.isSelected ? 8 : 0 })
          .accessibilityLevel('no')

        Row() {
          this.content()
        }
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)

        if (this.isSelected) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(15)
            .fontColor([$r('app.color.selection_border')])
            .margin({ left: 8 })
            .accessibilityLevel('no')
        }
      }
      .width('100%')
      .padding(this.cardPadding)
      .backgroundColor(this.isSelected ? $r('app.color.selection_surface') : $r('app.color.card_background'))
      .borderRadius(this.cardRadius)
      .border({
        width: this.isFocused ? 2 : (this.isSelected ? 2 : 1),
        color: this.isFocused
          ? $r('app.color.focus_ring')
          : (this.isSelected ? $r('app.color.selection_border') : $r('app.color.divider'))
      })
      .attributeModifier(new MinTouchTargetModifier(STANDARD_TOUCH_TARGET, this.minHeight))
      .enabled(this.isEnabled)
      .focusable(this.isEnabled)
      .focusOnTouch(true)
      .accessibilityGroup(true)
      .accessibilityText(this.label)
      .accessibilityDescription(this.description)
      .accessibilitySelected(this.isSelected)
      .hoverEffect(HoverEffect.Highlight)
      .onFocus((): void => {
        this.isFocused = true
      })
      .onBlur((): void => {
        this.isFocused = false
      })
      .onClick((): void => {
        this.triggerActivate()
      })
      .onKeyEvent((event: KeyEvent): boolean => {
        if (isActivationKeyUp(event)) {
          this.triggerActivate()
          return true
        }
        return false
      })
    }
  }
}
