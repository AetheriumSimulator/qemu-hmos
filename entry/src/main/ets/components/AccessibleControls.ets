/**
 * Shared accessible interactive wrapper components.
 *
 * Provides:
 * - AccessibleActionContainer: Semantic, keyboard-operable wrapper for cards,
 *   wizard option rows, navigation rows, and list items.
 * - AccessibleTabItem: Keyboard-operable tab item with non-color active cues
 *   (indicator bar, highlight pill, bold active label) and `.accessibilitySelected`.
 * - Re-exports AccessibleIconButton for unified imports.
 *
 * Compatible with HarmonyOS SDK 5.0.5(17) and 5.1.0(18).
 */

import { KeyCode } from '@kit.InputKit'
import {
  STANDARD_TOUCH_TARGET,
  MinTouchTargetModifier,
  AccessibleAttributeModifier
} from '../common/TouchTarget'
export { AccessibleIconButton } from './AccessibleIconButton'

/**
 * Returns true if the given KeyEvent should activate a non-Button fallback container
 * (Enter or Space on KeyType.Up to prevent duplicate activation on key repeat).
 */
export function isActivationKeyUp(event: KeyEvent): boolean {
  return event.type === KeyType.Up &&
    (event.keyCode === KeyCode.KEYCODE_ENTER || event.keyCode === KeyCode.KEYCODE_SPACE)
}

@Component
export struct AccessibleActionContainer {
  // Accessible name announced by ScreenReader
  @Prop label: ResourceStr = ''
  // Optional secondary hint
  @Prop description: ResourceStr = ''
  // Optional selected state (used for selectable option rows / cards)
  @Prop isSelected: boolean = false
  @Prop isEnabled: boolean = true
  // Styling
  @Prop containerBgColor: ResourceColor = Color.Transparent
  @Prop containerRadius: number = 12
  @Prop containerPadding: Padding | Length = 0
  @Prop containerBorderColor: ResourceColor = Color.Transparent
  @Prop containerBorderWidth: number = 0
  @Prop minHeight: number = STANDARD_TOUCH_TARGET
  // Use a focusable Column fallback instead of Button when nested inside ListItem
  // or when complex child layouts require non-Button container semantics.
  @Prop useContainerFallback: boolean = false
  // Optional stable component ID for focusControl.requestFocus(...)
  @Prop controlId: string = ''
  // Activation callback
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
    if (this.useContainerFallback) {
      Column() {
        this.content()
      }
      .width('100%')
      .padding(this.containerPadding)
      .backgroundColor(this.containerBgColor)
      .borderRadius(this.containerRadius)
      .border({
        width: this.isFocused ? 2 : this.containerBorderWidth,
        color: this.isFocused ? $r('app.color.focus_ring') : this.containerBorderColor
      })
      .attributeModifier(
        new AccessibleAttributeModifier(
          this.label,
          this.description,
          new MinTouchTargetModifier(STANDARD_TOUCH_TARGET, this.minHeight)
        )
      )
      .id(this.controlId.length > 0 ? this.controlId : undefined)
      .enabled(this.isEnabled)
      .focusable(this.isEnabled)
      .focusOnTouch(true)
      .accessibilityGroup(true)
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
      // Native Button provides built-in keyboard Enter/Space activation; do not attach
      // a duplicate onKeyEvent activation handler to prevent double activation.
      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Column() {
          this.content()
        }
        .width('100%')
      }
      .width('100%')
      .padding(this.containerPadding)
      .backgroundColor(this.containerBgColor)
      .borderRadius(this.containerRadius)
      .border({
        width: this.isFocused ? 2 : this.containerBorderWidth,
        color: this.isFocused ? $r('app.color.focus_ring') : this.containerBorderColor
      })
      .attributeModifier(
        new AccessibleAttributeModifier(
          this.label,
          this.description,
          new MinTouchTargetModifier(STANDARD_TOUCH_TARGET, this.minHeight)
        )
      )
      .id(this.controlId.length > 0 ? this.controlId : undefined)
      .enabled(this.isEnabled)
      .focusable(this.isEnabled)
      .focusOnTouch(true)
      .accessibilityGroup(true)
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
    }
  }
}

@Component
export struct AccessibleTabItem {
  @Prop label: ResourceStr = ''
  @Prop symbol?: Resource = undefined
  @Prop iconText: string = ''
  @Prop isSelected: boolean = false
  @Prop orientation: 'vertical' | 'horizontal' = 'vertical'
  @Prop iconSize: number = 22
  onActivate?: () => void = undefined

  @State private isFocused: boolean = false

  private triggerActivate(): void {
    if (this.onActivate) {
      this.onActivate()
    }
  }

  @Builder
  private renderTabIcon() {
    if (this.symbol !== undefined) {
      SymbolGlyph(this.symbol)
        .fontSize(this.iconSize)
        .fontColor([this.isSelected ? $r('app.color.accent') : $r('app.color.text_secondary')])
        .accessibilityLevel('no')
    } else if (this.iconText.length > 0) {
      Text(this.iconText)
        .fontSize(this.iconSize)
        .fontColor(this.isSelected ? $r('app.color.accent') : $r('app.color.text_secondary'))
        .accessibilityLevel('no')
    }
  }

  build() {
    if (this.orientation === 'vertical') {
      Row() {
        // 3vp left active indicator bar (non-color active cue)
        Row()
          .width(3)
          .height(this.isSelected ? 28 : 0)
          .backgroundColor($r('app.color.selection_border'))
          .borderRadius(2)
          .margin({ right: 3 })
          .accessibilityLevel('no')

        Column() {
          this.renderTabIcon()
          Text(this.label)
            .fontSize(10)
            .fontColor(this.isSelected ? $r('app.color.accent') : $r('app.color.text_secondary'))
            .fontWeight(this.isSelected ? FontWeight.Bold : FontWeight.Normal)
            .margin({ top: 4 })
            .maxLines(1)
        }
        .layoutWeight(1)
        .height(52)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(this.isSelected ? $r('app.color.selection_surface') : Color.Transparent)
        .borderRadius(10)
        .border({
          width: this.isFocused ? 2 : (this.isSelected ? 1 : 0),
          color: this.isFocused ? $r('app.color.focus_ring') : $r('app.color.selection_border')
        })
      }
      .width('100%')
      .height(60)
      .padding({ left: 2, right: 6 })
      .alignItems(VerticalAlign.Center)
      .attributeModifier(
        new AccessibleAttributeModifier(
          this.label,
          '',
          new MinTouchTargetModifier(STANDARD_TOUCH_TARGET, STANDARD_TOUCH_TARGET)
        )
      )
      .focusable(true)
      .focusOnTouch(true)
      .accessibilityGroup(true)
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
      Column() {
        // 3vp top active indicator bar (non-color active cue)
        Row()
          .width(this.isSelected ? 28 : 0)
          .height(3)
          .backgroundColor($r('app.color.selection_border'))
          .borderRadius(2)
          .margin({ bottom: 2 })
          .accessibilityLevel('no')

        Column() {
          this.renderTabIcon()
          Text(this.label)
            .fontSize(10)
            .fontColor(this.isSelected ? $r('app.color.accent') : $r('app.color.text_secondary'))
            .fontWeight(this.isSelected ? FontWeight.Bold : FontWeight.Normal)
            .margin({ top: 2 })
            .maxLines(1)
        }
        .padding({ left: 12, right: 12, top: 2, bottom: 2 })
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(this.isSelected ? $r('app.color.selection_surface') : Color.Transparent)
        .borderRadius(10)
        .border({
          width: this.isFocused ? 2 : (this.isSelected ? 1 : 0),
          color: this.isFocused ? $r('app.color.focus_ring') : $r('app.color.selection_border')
        })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .attributeModifier(
        new AccessibleAttributeModifier(
          this.label,
          '',
          new MinTouchTargetModifier(STANDARD_TOUCH_TARGET, STANDARD_TOUCH_TARGET)
        )
      )
      .focusable(true)
      .focusOnTouch(true)
      .accessibilityGroup(true)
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
